# AYS Hotel Box — generado por install.sh. No editar a mano: se regenera en cada instalación/actualización.
# Todos los servicios usan red host (como en el mini-PC del hotel). NO se abre ningún puerto de entrada en el router:
# el backend llega a Home Assistant solo por el túnel de salida de Cloudflare.
# Versiones FIJADAS (probadas en el laboratorio). Se cambian solo desde la agencia, a propósito.

services:
  homeassistant:
    image: @HA_IMAGE@
    container_name: ays-homeassistant
    network_mode: host
    volumes:
      - @DATA_DIR@/homeassistant:/config
      - /etc/localtime:/etc/localtime:ro
    environment:
      TZ: @TIMEZONE@
    restart: unless-stopped

  mosquitto:
    image: @MOSQUITTO_IMAGE@
    container_name: ays-mosquitto
    network_mode: host
    volumes:
      - @DATA_DIR@/mosquitto/config:/mosquitto/config
      - @DATA_DIR@/mosquitto/data:/mosquitto/data
    restart: unless-stopped

  cloudflared:
    image: @CLOUDFLARED_IMAGE@
    container_name: ays-cloudflared
    network_mode: host
    # El token viene del archivo .env (permisos 600), no queda en este compose.
    command: tunnel --no-autoupdate run
    environment:
      TUNNEL_TOKEN: ${TUNNEL_TOKEN}
    depends_on: [homeassistant]
    restart: unless-stopped
@Z2M_SERVICES@
