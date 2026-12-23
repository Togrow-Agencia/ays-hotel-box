#!/usr/bin/env bash
# AYS Hotel Box — instalador del servidor del hotel (Home Assistant + Mosquitto + Zigbee2MQTT + túnel).
#
#   sudo ./install.sh --code ABCD-EFGH
#   sudo ./install.sh --bundle /ruta/bundle.json           (sin conexión con la agencia)
#
# Es idempotente: se puede volver a ejecutar sin romper lo ya instalado.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${AYS_PREFIX:-/opt/ays}"
BACKEND_URL="${AYS_BACKEND_URL:-https://ays-hotelays.idhj1j.easypanel.host}"
CODE=""; BUNDLE_ARG=""; ASSUME_YES=0; RENDER_ONLY=0; FLOORS_ARG=""

usage() {
  cat <<USAGE
Uso: sudo ./install.sh (--code CODIGO | --bundle ARCHIVO.json) [opciones]

  --code CODIGO     Código de instalación de un solo uso que le dio la agencia.
  --bundle ARCHIVO  Archivo de instalación (alternativa al código).
  --floors LISTA    Pisos sin preguntar: "p1=192.168.1.71,p2=192.168.1.72" (IP de cada Dongle).
  --prefix DIR      Carpeta de instalación (por defecto /opt/ays).
  --yes             No preguntar; usar valores por defecto.
  --render-only     Solo generar configuraciones (para pruebas; no instala ni arranca nada).
  -h, --help        Esta ayuda.
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --code) CODE="${2:?}"; shift 2 ;;
    --bundle) BUNDLE_ARG="${2:?}"; shift 2 ;;
    --floors) FLOORS_ARG="${2:?}"; shift 2 ;;
    --prefix) PREFIX="${2:?}"; shift 2 ;;
    --yes) ASSUME_YES=1; shift ;;
    --render-only) RENDER_ONLY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; usage; exit 2 ;;
  esac
done
[ -n "$CODE" ] || [ -n "$BUNDLE_ARG" ] || { usage; exit 2; }

mkdir -p "$PREFIX"/{state,secrets,backups,logs}
chmod 700 "$PREFIX/secrets" "$PREFIX/backups"
LOG_FILE="$PREFIX/logs/install-$(date +%Y%m%d-%H%M%S).log"
: > "$LOG_FILE"
# shellcheck source=lib/common.sh
. "$ROOT_DIR/lib/common.sh"
# shellcheck source=lib/render.sh
. "$ROOT_DIR/lib/render.sh"
# shellcheck source=versions.env
. "$ROOT_DIR/versions.env"
HA_PY="$ROOT_DIR/lib/ha.py"
HA_URL="http://127.0.0.1:8123"
trap 'die "falló el paso $STEP_N (línea $LINENO)"' ERR

log "${C_B}AYS Hotel Box — instalación${C_0}   ($(date '+%F %T'))"

# ------------------------------------------------------------------------------------------------------------------
step "Revisando que el equipo sirve"
if [ "$RENDER_ONLY" = 0 ]; then
  [ "$(id -u)" = 0 ] || die "ejecute con sudo:  sudo ./install.sh ..."
  # shellcheck disable=SC1091
  . /etc/os-release 2>/dev/null || die "no se pudo identificar el sistema operativo"
  case "${ID:-} ${ID_LIKE:-}" in *fedora*|*rhel*) ok "sistema: ${PRETTY_NAME:-$ID}" ;; *) die "esta versión es para Fedora (este es: ${PRETTY_NAME:-?}). Para Ubuntu/Debian use la rama main" ;; esac
  case "$(uname -m)" in x86_64|aarch64) ok "arquitectura: $(uname -m)" ;; *) die "arquitectura no soportada: $(uname -m)" ;; esac
  free_gb=$(df -BG --output=avail "$PREFIX" | tail -1 | tr -dc 0-9)
  [ "$free_gb" -ge 10 ] || die "poco espacio en disco: ${free_gb} GB libres (se necesitan 10)"
  ok "disco libre: ${free_gb} GB"
  mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
  [ "$mem_mb" -ge 1800 ] || die "poca memoria: ${mem_mb} MB (se necesitan 2 GB)"
  ok "memoria: ${mem_mb} MB"
  for host in ghcr.io registry-1.docker.io; do
    tcp_open "$host" 443 6 || die "sin salida a internet hacia $host:443 (revise cable, DNS o firewall)"
  done
  ok "salida a internet (443) correcta"
  ntp="$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)"
  if [ "$ntp" = yes ]; then ok "reloj sincronizado"
  else warn "el reloj no está sincronizado por NTP; los certificados del túnel pueden fallar"; fi
  ours="$(docker ps --format '{{.Names}}' 2>/dev/null || true)"
  for port in 8123 1883; do
    listening="$(ss -ltn "sport = :$port" 2>/dev/null || true)"
    if [[ "$listening" == *LISTEN* && "$ours" != *ays-* ]]; then
      die "el puerto $port ya está ocupado por otro programa"
    fi
  done
  ok "puertos 8123 y 1883 disponibles"
else
  warn "modo --render-only: se omiten las revisiones del equipo"
fi

# ------------------------------------------------------------------------------------------------------------------
step "Instalando Docker"
if [ "$RENDER_ONLY" = 1 ]; then warn "omitido (--render-only)"
elif command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then ok "Docker ya instalado: $(docker --version)"
else
  curl -fsSL https://get.docker.com | sh >>"$LOG_FILE" 2>&1 || die "no se pudo instalar Docker"
  systemctl enable --now docker >>"$LOG_FILE" 2>&1
  docker compose version >/dev/null 2>&1 || die "Docker quedó instalado sin el plugin 'compose'"
  ok "Docker instalado"
fi

# ------------------------------------------------------------------------------------------------------------------
step "Firewall del equipo"
if [ "$RENDER_ONLY" = 1 ]; then warn "omitido (--render-only)"
elif systemctl is-active --quiet firewalld 2>/dev/null; then
  # Home Assistant usa la red del equipo: sin esto no se puede abrir http://IP:8123 desde otro computador de la red.
  firewall-cmd --permanent --add-port=8123/tcp >>"$LOG_FILE" 2>&1 && firewall-cmd --reload >>"$LOG_FILE" 2>&1 \
    || die "no se pudo abrir el puerto 8123 en el firewall"
  ok "firewalld: puerto 8123 abierto en la red local (el túnel no necesita ningún puerto de entrada)"
else ok "firewalld no está activo: nada que abrir"; fi

step "Obteniendo los datos de este hotel"
BUNDLE_FILE="$PREFIX/secrets/bundle.json"
if step_done bundle && [ -f "$BUNDLE_FILE" ]; then ok "datos del hotel ya obtenidos"
else
  if [ -n "$BUNDLE_ARG" ]; then
    cp "$BUNDLE_ARG" "$BUNDLE_FILE"
  else
    code_clean="$(echo "$CODE" | tr -d ' -' | tr '[:lower:]' '[:upper:]')"
    [[ "$code_clean" =~ ^[A-Z0-9]{8}$ ]] || die "el código debe tener 8 letras/números (ej. ABCD-EFGH)"
    http=$(curl -sS -o "$BUNDLE_FILE" -w '%{http_code}' -m 30 -X POST "$BACKEND_URL/api/v1/installations/redeem" \
      -H 'Content-Type: application/json' -d "{\"code\":\"$code_clean\"}" || echo 000)
    case "$http" in
      200) ;;
      404)
        if grep -q 'INSTALLATION-CODE-404' "$BUNDLE_FILE" 2>/dev/null; then
          rm -f "$BUNDLE_FILE"; die "el código no existe en $BACKEND_URL (HTTP 404). Revise que esté bien escrito y que la agencia lo haya creado en ese mismo servidor."
        fi
        rm -f "$BUNDLE_FILE"; die "el servidor $BACKEND_URL no tiene esta función (HTTP 404). Avise a la agencia." ;;
      410) rm -f "$BUNDLE_FILE"; die "el código ya fue usado, venció o fue revocado (HTTP 410). Pida a la agencia que lo reemita." ;;
      429) rm -f "$BUNDLE_FILE"; die "demasiados intentos con códigos incorrectos (HTTP 429). Espere 15 minutos e intente de nuevo." ;;
      000) rm -f "$BUNDLE_FILE"; die "no se pudo contactar a la agencia ($BACKEND_URL). Revise internet." ;;
      *) rm -f "$BUNDLE_FILE"; die "la agencia respondió HTTP $http al validar el código" ;;
    esac
  fi
  chmod 600 "$BUNDLE_FILE"
  python3 -I -c "import json,sys;json.load(open(sys.argv[1]))" "$BUNDLE_FILE" 2>/dev/null || die "el archivo de datos del hotel no es un JSON válido"
  mark_done bundle
fi
HOTEL_CODE="$(jget .hotelCode)"; TIMEZONE="$(jget .timezone)"; TIMEZONE="${TIMEZONE:-America/Bogota}"
TUNNEL_TOKEN="$(jget .tunnelToken)"; HA_BASE_URL="$(jget .haBaseUrl)"
[[ "$HOTEL_CODE" =~ ^[a-z0-9][a-z0-9-]{1,40}$ ]] || die "el dato 'hotelCode' falta o es inválido"
[ -n "$TUNNEL_TOKEN" ] && [ -n "$HA_BASE_URL" ] || die "el archivo del hotel no trae el túnel (tunnelToken/haBaseUrl)"
ok "hotel: $HOTEL_CODE   zona horaria: $TIMEZONE   URL pública de HA: $HA_BASE_URL"

# ------------------------------------------------------------------------------------------------------------------
step "Pisos y Dongles Zigbee"
if [ ! -s "$(floors_file)" ]; then
  : > "$(floors_file)"
  if [ -n "$FLOORS_ARG" ]; then
    i=0; IFS=, read -ra pairs <<< "$FLOORS_ARG"
    for pair in "${pairs[@]}"; do
      id="${pair%%=*}"; ip="${pair#*=}"; i=$((i + 1))
      valid_floor_id "$id" || die "piso inválido '$id' (use p1, p2, ...)"; valid_ipv4 "$ip" || die "IP inválida para $id: '$ip'"
      echo "$id $ip $((10 + 5 * i))" >> "$(floors_file)"
    done
  elif [ -n "$(jget .floors)" ] && [ "$(jget .floors)" != "[]" ]; then
    python3 -I - "$BUNDLE_FILE" >> "$(floors_file)" <<'PY'
import json, sys
for i, f in enumerate(json.load(open(sys.argv[1]))["floors"], 1):
    print(f["id"], f["dongleIp"], f.get("channel", 10 + 5 * i))
PY
  else
    nfloors=""; ask nfloors "¿Cuántos pisos tienen dispositivos Zigbee?" 1
    [[ "$nfloors" =~ ^[0-9]+$ ]] && [ "$nfloors" -ge 1 ] && [ "$nfloors" -le 40 ] || die "número de pisos inválido"
    for i in $(seq 1 "$nfloors"); do
      ask ip "IP del Dongle del piso $i (ej. 192.168.1.7$i)" ""
      valid_ipv4 "$ip" || die "IP inválida: '$ip'"
      echo "p$i $ip $((10 + 5 * i))" >> "$(floors_file)"
    done
  fi
fi
while read -r id ip ch; do
  [ -n "$id" ] || continue
  valid_floor_id "$id" && valid_ipv4 "$ip" || die "línea inválida en floors.list: '$id $ip'"
  if [ "$RENDER_ONLY" = 1 ]; then warn "piso $id -> Dongle $ip (no se comprueba en --render-only)"
  elif tcp_open "$ip" 6638 5; then ok "piso $id: Dongle $ip responde en el puerto 6638"
  else die "piso $id: el Dongle $ip no responde en el puerto 6638. Revise que esté conectado por cable, encendido y con esa IP."; fi
done < "$(floors_file)"

# ------------------------------------------------------------------------------------------------------------------
step "Generando la configuración"
render_static
while read -r id ip ch; do [ -n "$id" ] && render_floor_config "$id" "$ip" "$ch"; done < "$(floors_file)"
render_compose
umask 077; printf 'TUNNEL_TOKEN=%s\n' "$TUNNEL_TOKEN" > "$PREFIX/.env"; chmod 600 "$PREFIX/.env"
ok "archivos generados en $PREFIX"
if [ "$RENDER_ONLY" = 1 ]; then log ""; log "${C_G}--render-only terminado.${C_0}"; exit 0; fi

# ------------------------------------------------------------------------------------------------------------------
step "Arrancando los servicios"
cd "$PREFIX"
docker compose pull >>"$LOG_FILE" 2>&1 || die "no se pudieron descargar las imágenes (¿internet?)"
docker compose up -d >>"$LOG_FILE" 2>&1 || die "no se pudieron arrancar los contenedores"
ok "contenedores arriba: $(docker compose ps --format '{{.Name}}' | tr '\n' ' ')"

# ------------------------------------------------------------------------------------------------------------------
step "Configurando Home Assistant (usuario, MQTT, token)"
PW_FILE="$PREFIX/secrets/ha-admin-password"; TOKEN_FILE="$PREFIX/secrets/ha-token"
[ -f "$PW_FILE" ] || { rand 18 > "$PW_FILE"; chmod 600 "$PW_FILE"; }
export HA_PASSWORD; HA_PASSWORD="$(cat "$PW_FILE")"
python3 -I "$HA_PY" onboard --url "$HA_URL" --username ays >>"$LOG_FILE" 2>&1 \
  || die "no se pudo completar la configuración inicial de Home Assistant (vea el registro)"
ok "usuario administrador listo"
if [ -s "$TOKEN_FILE" ] && HA_TOKEN="$(cat "$TOKEN_FILE")" python3 -I "$HA_PY" check --url "$HA_URL" >/dev/null 2>&1; then
  ok "token de larga duración existente y válido"
else
  python3 -I "$HA_PY" token --url "$HA_URL" --username ays --name "ays-backend-$HOTEL_CODE" 2>>"$LOG_FILE" \
    | python3 -I -c 'import sys,json;print(json.load(sys.stdin)["token"])' > "$TOKEN_FILE" || die "no se pudo crear el token de Home Assistant"
  chmod 600 "$TOKEN_FILE"; ok "token de larga duración creado"
fi
export HA_TOKEN; HA_TOKEN="$(cat "$TOKEN_FILE")"
python3 -I "$HA_PY" mqtt --url "$HA_URL" --broker 127.0.0.1 >>"$LOG_FILE" 2>&1 || die "no se pudo configurar la integración MQTT"
ok "integración MQTT configurada"

# ------------------------------------------------------------------------------------------------------------------
step "Verificando el túnel hacia la agencia"
for _ in $(seq 1 20); do
  HA_TOKEN="$HA_TOKEN" python3 -I "$HA_PY" check --url "$HA_BASE_URL" >/dev/null 2>&1 && { TUNNEL_OK=1; break; }; sleep 6
done
[ "${TUNNEL_OK:-0}" = 1 ] && ok "Home Assistant responde desde internet en $HA_BASE_URL" \
  || die "Home Assistant no responde en $HA_BASE_URL. Revise: docker logs ays-cloudflared  (túnel mal configurado o sin internet)"

# ------------------------------------------------------------------------------------------------------------------
step "Acceso de soporte de la agencia (SSH por llave)"
KEYS="$(python3 -I - "$BUNDLE_FILE" <<'PY'
import json, sys
print("\n".join(json.load(open(sys.argv[1])).get("supportSshKeys", [])))
PY
)"
if [ -z "$KEYS" ]; then warn "el archivo del hotel no trae llaves de soporte: no se crea acceso remoto"
else
  id -u aysadmin >/dev/null 2>&1 || useradd -m -s /bin/bash aysadmin
  install -d -m 700 -o aysadmin -g aysadmin /home/aysadmin/.ssh
  printf '%s\n' "$KEYS" > /home/aysadmin/.ssh/authorized_keys; chown aysadmin:aysadmin /home/aysadmin/.ssh/authorized_keys; chmod 600 /home/aysadmin/.ssh/authorized_keys
  usermod -aG docker aysadmin
  printf 'aysadmin ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/90-ays-support; chmod 440 /etc/sudoers.d/90-ays-support
  visudo -cf /etc/sudoers.d/90-ays-support >/dev/null || { rm -f /etc/sudoers.d/90-ays-support; die "configuración de sudo inválida"; }
  command -v sshd >/dev/null || { dnf install -y -q openssh-server >>"$LOG_FILE" 2>&1 || die "no se pudo instalar el servidor SSH"; }
  install -d /etc/ssh/sshd_config.d
  printf 'Match User aysadmin\n  PasswordAuthentication no\n  AuthenticationMethods publickey\n' > /etc/ssh/sshd_config.d/90-ays.conf
  # SELinux: sshd solo lee las llaves si el archivo tiene la etiqueta correcta.
  command -v restorecon >/dev/null && restorecon -R /home/aysadmin/.ssh /etc/ssh/sshd_config.d /etc/sudoers.d >>"$LOG_FILE" 2>&1 || true
  sshd -t || die "configuración de SSH inválida"; systemctl enable --now ssh >>"$LOG_FILE" 2>&1 || systemctl enable --now sshd >>"$LOG_FILE" 2>&1
  ok "usuario 'aysadmin' con acceso solo por llave (sin contraseña)"
fi

# ------------------------------------------------------------------------------------------------------------------
step "Respaldo diario"
# Copia del instalador en /opt/ays/box: ays-box la usa para regenerar configuración (p. ej. al agregar un piso).
rm -rf "$PREFIX/box"; mkdir -p "$PREFIX/box"; (cd "$ROOT_DIR" && tar --exclude=.git --exclude='*.json' -cf - .) | tar -xf - -C "$PREFIX/box"
install -m 755 "$ROOT_DIR/bin/ays-box" /usr/local/bin/ays-box
printf 'AYS_PREFIX=%s\n' "$PREFIX" > /etc/default/ays-box
command -v restorecon >/dev/null && restorecon /usr/local/bin/ays-box /etc/default/ays-box >>"$LOG_FILE" 2>&1 || true
cat > /etc/systemd/system/ays-backup.service <<'UNIT'
[Unit]
Description=AYS Hotel Box: respaldo de la configuración

[Service]
Type=oneshot
EnvironmentFile=/etc/default/ays-box
ExecStart=/usr/local/bin/ays-box backup
UNIT
cat > /etc/systemd/system/ays-backup.timer <<'UNIT'
[Unit]
Description=AYS Hotel Box: respaldo diario

[Timer]
OnCalendar=*-*-* 03:30:00
Persistent=true

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload >>"$LOG_FILE" 2>&1
systemctl enable --now ays-backup.timer >>"$LOG_FILE" 2>&1 || die "no se pudo activar el respaldo diario"
ok "respaldo diario a las 03:30 en $PREFIX/backups (se conservan 14)"

# ------------------------------------------------------------------------------------------------------------------
step "Avisando a la agencia que el hotel quedó instalado"
COMPLETE_URL="$(jget .completeUrl)"; COMPLETE_TOKEN="$(jget .completeToken)"
PAYLOAD="$PREFIX/secrets/complete-payload.json"
python3 -I - "$HOTEL_CODE" "$HA_BASE_URL" "$TOKEN_FILE" "$(floors_file)" > "$PAYLOAD" <<'PY'
import json, sys
code, base, tokf, floors = sys.argv[1:]
print(json.dumps({"hotelCode": code, "haBaseUrl": base, "haToken": open(tokf).read().strip(),
                  "floors": [l.split()[0] for l in open(floors) if l.strip()]}))
PY
chmod 600 "$PAYLOAD"
if [ -n "$COMPLETE_URL" ] && [ -n "$COMPLETE_TOKEN" ]; then
  http=$(curl -sS -o /dev/null -w '%{http_code}' -m 30 -X POST "$COMPLETE_URL" -H "Authorization: Bearer $COMPLETE_TOKEN" \
    -H 'Content-Type: application/json' --data @"$PAYLOAD" || echo 000)
  if [ "$http" = 200 ] || [ "$http" = 201 ] || [ "$http" = 204 ]; then ok "la agencia registró las credenciales de este hotel"; mark_done complete
  else warn "no se pudo avisar a la agencia (HTTP $http). Avísele por teléfono: el hotel quedó instalado y se le enviará el registro."; fi
else warn "el archivo del hotel no trae la dirección de la agencia; avise manualmente"; fi

# ------------------------------------------------------------------------------------------------------------------
log ""
log "${C_G}${C_B}══════════ INSTALACIÓN TERMINADA ══════════${C_0}"
log "  Hotel .............. $HOTEL_CODE"
log "  Home Assistant ..... $HA_BASE_URL   (local: http://$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1;i<NF;i++) if ($i=="src") {print $(i+1); exit}}'):8123)"
log "  Pisos .............. $(awk '{printf "%s ", $1}' "$(floors_file)")"
log ""
log "  Siguiente paso: emparejar los dispositivos de cada piso (ver el README, paso 6)."
log "  Para ver el estado en cualquier momento:   sudo ays-box status"
