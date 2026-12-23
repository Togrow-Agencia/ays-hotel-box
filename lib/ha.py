#!/usr/bin/env python3
"""Configuración inicial de Home Assistant por API (solo librería estándar, sin dependencias).

Subcomandos (todos imprimen JSON en stdout; los errores salen por stderr con código != 0):
  wait     espera a que HA responda
  onboard  crea el usuario administrador y cierra el asistente de bienvenida (idempotente)
  token    crea un token de larga duración para el backend
  mqtt     agrega la integración MQTT apuntando al broker local (idempotente)
  check    comprueba que un token funciona (GET /api/)

Los secretos se reciben por variables de entorno (HA_PASSWORD, HA_TOKEN), nunca por argumentos,
para que no aparezcan en `ps`.
"""
import argparse
import base64
import json
import os
import socket
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

CLIENT_ID = "http://ays-hotel-box/"
REDIRECT_URI = CLIENT_ID + "?auth_callback=1"


def die(msg, code=1):
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(code)


def http(method, url, body=None, token=None, form=False, timeout=30):
    headers = {}
    data = None
    if body is not None:
        if form:
            data = urllib.parse.urlencode(body).encode()
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        else:
            data = json.dumps(body).encode()
            headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read().decode() or "null"
            return r.status, json.loads(raw)
    except urllib.error.HTTPError as e:
        raw = e.read().decode() or "null"
        try:
            return e.code, json.loads(raw)
        except ValueError:
            return e.code, {"raw": raw[:300]}


def wait_ready(base, seconds):
    deadline = time.time() + seconds
    last = "sin respuesta"
    while time.time() < deadline:
        try:
            status, _ = http("GET", f"{base}/api/onboarding", timeout=5)
            if status in (200, 404):  # 404: onboarding ya terminado en algunas versiones
                return
            last = f"HTTP {status}"
        except Exception as e:  # noqa: BLE001 - reintentamos ante cualquier error de red
            last = str(e)
        time.sleep(3)
    die(f"Home Assistant no respondió en {seconds}s ({last})")


def exchange_code(base, code):
    status, tok = http("POST", f"{base}/auth/token",
                       {"grant_type": "authorization_code", "code": code, "client_id": CLIENT_ID}, form=True)
    if status != 200:
        die(f"no se pudo canjear el código de autorización (HTTP {status}): {tok}")
    return tok["access_token"]


def login(base, username, password):
    status, flow = http("POST", f"{base}/auth/login_flow",
                        {"client_id": CLIENT_ID, "handler": ["homeassistant", None], "redirect_uri": REDIRECT_URI})
    if status != 200:
        die(f"login_flow falló (HTTP {status}): {flow}")
    status, res = http("POST", f"{base}/auth/login_flow/{flow['flow_id']}",
                       {"client_id": CLIENT_ID, "username": username, "password": password})
    if status != 200 or res.get("type") != "create_entry":
        die("usuario o contraseña de Home Assistant incorrectos (¿se cambió la contraseña a mano?)")
    return exchange_code(base, res["result"])


# --- WebSocket mínimo (RFC 6455) para pedir el token de larga duración ---------------------------------------------
def ws_call(base, access_token, payload, timeout=20):
    u = urllib.parse.urlparse(base)
    host, port = u.hostname, u.port or (443 if u.scheme == "https" else 80)
    if u.scheme == "https":
        import ssl
        sock = ssl.create_default_context().wrap_socket(socket.create_connection((host, port), timeout), server_hostname=host)
    else:
        sock = socket.create_connection((host, port), timeout)
    key = base64.b64encode(os.urandom(16)).decode()
    sock.sendall((f"GET /api/websocket HTTP/1.1\r\nHost: {host}:{port}\r\nUpgrade: websocket\r\n"
                  f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
    resp = b""
    while b"\r\n\r\n" not in resp:
        chunk = sock.recv(4096)
        if not chunk:
            die("el websocket de Home Assistant cerró la conexión")
        resp += chunk
    if b" 101 " not in resp.split(b"\r\n", 1)[0]:
        die(f"handshake websocket rechazado: {resp.split(b'\\r\\n', 1)[0].decode(errors='replace')}")
    buf = resp.split(b"\r\n\r\n", 1)[1]

    def send(obj):
        data = json.dumps(obj).encode()
        mask = os.urandom(4)
        n = len(data)
        head = bytes([0x81])
        if n < 126:
            head += bytes([0x80 | n])
        elif n < 65536:
            head += bytes([0x80 | 126]) + struct.pack(">H", n)
        else:
            head += bytes([0x80 | 127]) + struct.pack(">Q", n)
        sock.sendall(head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def recv_exact(n):
        nonlocal buf
        while len(buf) < n:
            chunk = sock.recv(4096)
            if not chunk:
                die("websocket cerrado inesperadamente")
            buf += chunk
        out, buf = buf[:n], buf[n:]
        return out

    def recv():
        while True:
            b1, b2 = recv_exact(2)
            opcode, n = b1 & 0x0F, b2 & 0x7F
            if n == 126:
                n = struct.unpack(">H", recv_exact(2))[0]
            elif n == 127:
                n = struct.unpack(">Q", recv_exact(8))[0]
            data = recv_exact(n)  # el servidor no enmascara
            if opcode == 0x8:
                die("websocket cerrado por Home Assistant")
            if opcode in (0x1, 0x2):
                return json.loads(data.decode())
            # ping/pong: se ignora

    try:
        msg = recv()
        if msg.get("type") != "auth_required":
            die(f"respuesta inesperada del websocket: {msg}")
        send({"type": "auth", "access_token": access_token})
        msg = recv()
        if msg.get("type") != "auth_ok":
            die(f"el websocket rechazó el token: {msg}")
        payload = dict(payload, id=1)
        send(payload)
        while True:
            msg = recv()
            if msg.get("id") == 1:
                return msg
    finally:
        sock.close()


# --- Subcomandos -------------------------------------------------------------------------------------------------
def cmd_wait(a):
    wait_ready(a.url, a.seconds)
    print(json.dumps({"ready": True}))


def cmd_onboard(a):
    password = os.environ.get("HA_PASSWORD") or die("falta HA_PASSWORD")
    wait_ready(a.url, 180)
    status, steps = http("GET", f"{a.url}/api/onboarding")
    pending = {s["step"] for s in steps if not s.get("done")} if status == 200 and isinstance(steps, list) else set()
    if "user" not in pending and status == 200:
        print(json.dumps({"onboarded": True, "created": False}))
        return
    status, res = http("POST", f"{a.url}/api/onboarding/users",
                       {"client_id": CLIENT_ID, "name": a.name, "username": a.username,
                        "password": password, "language": a.language})
    if status != 200:
        die(f"no se pudo crear el usuario administrador (HTTP {status}): {res}")
    access = exchange_code(a.url, res["auth_code"])
    # Cerrar el resto del asistente de bienvenida.
    http("POST", f"{a.url}/api/onboarding/core_config", {}, token=access)
    http("POST", f"{a.url}/api/onboarding/analytics", {}, token=access)
    http("POST", f"{a.url}/api/onboarding/integration",
         {"client_id": CLIENT_ID, "redirect_uri": REDIRECT_URI}, token=access)
    print(json.dumps({"onboarded": True, "created": True}))


def cmd_token(a):
    password = os.environ.get("HA_PASSWORD") or die("falta HA_PASSWORD")
    access = login(a.url, a.username, password)
    msg = ws_call(a.url, access, {"type": "auth/long_lived_access_token",
                                  "client_name": a.name, "lifespan": a.days})
    if not msg.get("success"):
        die(f"no se pudo crear el token de larga duración: {msg}")
    print(json.dumps({"token": msg["result"]}))


def cmd_mqtt(a):
    token = os.environ.get("HA_TOKEN") or die("falta HA_TOKEN")
    status, entries = http("GET", f"{a.url}/api/config/config_entries/entry?domain=mqtt", token=token)
    if status == 200 and entries:
        print(json.dumps({"mqtt": "ya configurado"}))
        return
    status, flow = http("POST", f"{a.url}/api/config/config_entries/flow",
                        {"handler": "mqtt", "show_advanced_options": False}, token=token)
    if status != 200:
        die(f"no se pudo iniciar la integración MQTT (HTTP {status}): {flow}")
    # Algunas versiones piden primero elegir entre 'broker' y 'hassio'; en instalación Docker solo hay 'broker'.
    if flow.get("type") == "menu":
        status, flow = http("POST", f"{a.url}/api/config/config_entries/flow/{flow['flow_id']}",
                            {"next_step_id": "broker"}, token=token)
    status, res = http("POST", f"{a.url}/api/config/config_entries/flow/{flow['flow_id']}",
                       {"broker": a.broker, "port": a.port, "protocol": "5",
                        "other_settings": {"set_client_cert": False, "set_ca_cert": "off", "transport": "tcp"}},
                       token=token)
    if status != 200 or res.get("type") != "create_entry":
        die(f"HA no pudo conectar con el broker MQTT {a.broker}:{a.port}: {res}")
    print(json.dumps({"mqtt": "configurado"}))


def cmd_check(a):
    token = os.environ.get("HA_TOKEN") or die("falta HA_TOKEN")
    status, res = http("GET", f"{a.url}/api/", token=token, timeout=20)
    if status != 200:
        die(f"{a.url}/api/ respondió HTTP {status}")
    print(json.dumps({"ok": True, "message": res.get("message")}))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    w = sub.add_parser("wait"); w.add_argument("--url", required=True); w.add_argument("--seconds", type=int, default=180); w.set_defaults(fn=cmd_wait)
    o = sub.add_parser("onboard"); o.add_argument("--url", required=True); o.add_argument("--name", default="AYS Admin")
    o.add_argument("--username", default="ays"); o.add_argument("--language", default="es"); o.set_defaults(fn=cmd_onboard)
    t = sub.add_parser("token"); t.add_argument("--url", required=True); t.add_argument("--username", default="ays")
    t.add_argument("--name", default="ays-backend"); t.add_argument("--days", type=int, default=3650); t.set_defaults(fn=cmd_token)
    m = sub.add_parser("mqtt"); m.add_argument("--url", required=True); m.add_argument("--broker", default="127.0.0.1")
    m.add_argument("--port", type=int, default=1883); m.set_defaults(fn=cmd_mqtt)
    c = sub.add_parser("check"); c.add_argument("--url", required=True); c.set_defaults(fn=cmd_check)
    a = p.parse_args()
    a.url = a.url.rstrip("/")
    a.fn(a)


if __name__ == "__main__":
    main()
