# AYS Hotel Box

Instalador del **servidor del hotel**: Home Assistant + Mosquitto + Zigbee2MQTT (uno por piso) + túnel de Cloudflare,
en un mini-PC con Docker. Automatiza lo que se armó a mano en el laboratorio (`ays-ha-lab`).

- **Para el técnico en el hotel:** [docs/GUIA-TECNICO.md](docs/GUIA-TECNICO.md)
- **Para la agencia** (este archivo): cómo preparar un hotel, el contrato con el backend y qué está probado.

## Qué hace `install.sh`

1. Revisa el equipo (SO, disco, memoria, internet, puertos) y falla con un mensaje claro si algo no sirve.
2. Instala Docker si falta.
3. Canjea el **código de instalación de un solo uso** por el "bundle" del hotel (túnel, URL, llaves de soporte).
4. Pide (o recibe) los pisos y comprueba que cada Dongle responde en su puerto 6638.
5. Genera las configuraciones desde `templates/`: compose, Mosquitto, un Zigbee2MQTT por piso (claves de red
   `GENERATE`, interfaz solo en 127.0.0.1) y el proxy del túnel de HA sembrado en `.storage/http`.
6. Arranca los servicios (imágenes **fijadas por digest**, ver `versions.env`).
7. **Configura HA por API** (`lib/ha.py`): usuario administrador, integración MQTT y token de larga duración.
8. Verifica que HA responde **desde internet** por el túnel.
9. Crea el usuario `aysadmin` (solo llave SSH) para soporte remoto, respaldo diario y el comando `ays-box`.
10. Avisa al backend (`complete`) para que registre las credenciales del hotel.

Es **idempotente**: se puede re-ejecutar sin romper lo instalado. Nunca pisa la configuración de un piso ya
emparejado (contiene la clave de la red Zigbee).

## Preparar un hotel nuevo (lado agencia)

1. **Túnel con nombre en Cloudflare** (uno por hotel). El instalador no lo crea: se hace en el panel siguiendo
   [docs/MANUAL-CLOUDFLARE.md](docs/MANUAL-CLOUDFLARE.md) (lo puede hacer la agencia o el cliente). De ahí salen el
   **token del túnel** y `haBaseUrl`, que van en el bundle.
2. Una **llave SSH de soporte** de la agencia (`ssh-ed25519 …`).
3. Cree el **bundle** del hotel (formato abajo) y genere el **código de instalación** de un solo uso.
4. Entregue al técnico: el código (la guía ya trae el comando de descarga). **Nunca** el token del túnel.

### Cómo se distribuye

El repo es **público** y no contiene secretos. El técnico ejecuta una línea:

```bash
curl -fsSL https://github.com/Togrow-Agencia/ays-hotel-box/releases/latest/download/get.sh | sudo bash -s -- --code ABCD-EFGH
```

`get.sh` descarga `ays-hotel-box.tar.gz` de la última release, verifica su SHA-256 (`.sha256` publicado junto a
él) y ejecuta `install.sh`. Publicar una versión: `git tag v1.0.0 && git push origin v1.0.0`; el workflow
`.github/workflows/release.yml` pasa `shellcheck`, empaqueta y crea la release con `get.sh`, el tarball y el hash.
El hash viene del mismo origen que el tarball: protege contra descargas corruptas, no contra una cuenta de GitHub
comprometida, por eso la organización debe tener 2FA obligatorio.

### Formato del bundle

```json
{
  "hotelCode": "tequendama",
  "timezone": "America/Bogota",
  "tunnelToken": "<token del túnel de Cloudflare>",
  "haBaseUrl": "https://ha-tequendama.<dominio>",
  "completeUrl": "https://<backend>/api/v1/installations/complete",
  "completeToken": "<token de un solo uso para 'complete'>",
  "supportSshKeys": ["ssh-ed25519 AAAA… agencia"],
  "floors": [{ "id": "p1", "dongleIp": "192.168.1.71", "channel": 15 }]
}
```

`floors` es opcional: si falta, el instalador pregunta al técnico. `hotelCode` solo admite `a-z`, `0-9` y `-`.

## Contrato con el backend (⚠️ pendiente de construir)

El instalador **ya llama** a estos dos endpoints, pero **no existen todavía en el backend** AyS. Mientras no existan,
funciona con `--bundle archivo.json` y el aviso final sale como advertencia (el hotel queda instalado igual).

**`POST /api/v1/installations/redeem`** — público, limitado por IP.
Body `{"code":"ABCDEFGH"}` → `200` con el bundle. `404`/`410` si el código no existe, ya se usó o venció.
El código debe ser de un solo uso, de vida corta y con límite de intentos fallidos.

**`POST /api/v1/installations/complete`** — `Authorization: Bearer <completeToken>`.
Body `{"hotelCode","haBaseUrl","haToken","floors":["p1",…]}` → `200/201/204`.
El backend debe registrar las credenciales del hotel (`providerType=HOME_ASSISTANT`, `baseUrl=haBaseUrl`,
`accessId=home-assistant`, `accessSecret=haToken`), lo que además **valida la conexión** contra HA.

## Comandos en el hotel

`sudo ays-box status | logs [servicio] | add-floor p2 <ip> | backup | version`

## Actualizar versiones (solo agencia)

Las imágenes están fijadas en `versions.env`. Para actualizar: probar primero en el laboratorio, cambiar los
digests, publicar el instalador y aplicar en cada hotel por SSH (`docker compose pull && docker compose up -d` en
`/opt/ays`). Nada se actualiza solo.

## Seguridad: decisiones a tener presentes

- El token del túnel vive en `/opt/ays/.env` (600), nunca en el compose ni en los registros.
- `aysadmin` tiene **sudo sin contraseña** y pertenece al grupo `docker` (equivale a root). Es una decisión
  consciente para poder dar soporte remoto; la protección real es la llave SSH + Cloudflare Access.
- El broker MQTT escucha solo en `127.0.0.1` y sin autenticación; la interfaz de Zigbee2MQTT también.
  Por eso el mini-PC no debe exponer esos puertos.
- Los respaldos contienen las **claves de la red Zigbee**: guardar fuera del hotel si se quiere recuperar de un
  fallo de disco. Hoy quedan solo en `/opt/ays/backups` (14 días).

## Qué está probado y qué no

**Probado en el laboratorio (2026-12-22):** el onboarding automático completo contra un Home Assistant nuevo
(usuario, token de larga duración, MQTT, idempotencia), la siembra del proxy del túnel, la generación de
configuraciones y el `docker compose config`, el respaldo, y `shellcheck` sin advertencias.

**NO probado todavía** (requiere un mini-PC limpio y/o infraestructura): instalación de Docker y creación del usuario
SSH en un Ubuntu real, `docker compose up` con red host completa, el túnel con un token real de Cloudflare, el
emparejado de dispositivos reales con el flujo nuevo, y los endpoints `redeem`/`complete` (no existen aún).
**Hacer una instalación de prueba en un mini-PC limpio antes del primer hotel.**
