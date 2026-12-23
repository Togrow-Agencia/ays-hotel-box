# shellcheck shell=bash
# Genera las configuraciones (compose, Mosquitto, Zigbee2MQTT por piso, HA) desde las plantillas.
# Requiere: PREFIX, ROOT_DIR (repo), TIMEZONE, y versions.env ya cargado.

DATA_DIR() { echo "${PREFIX}/data"; }

# fill_template <plantilla> <destino> VAR=valor ...   (reemplaza @VAR@)
fill_template() {
  local src="$1" dst="$2"; shift 2
  python3 -I - "$src" "$dst" "$@" <<'PY'
import sys
src, dst, *pairs = sys.argv[1:]
s = open(src).read()
for p in pairs:
    k, _, v = p.partition("=")
    s = s.replace(f"@{k}@", v)
open(dst, "w").write(s)
PY
}

floor_frontend_port() { # p1 -> 8099, p2 -> 8100 ...
  echo $((8098 + ${1#p}))
}

# floors.list: una línea por piso:  p1 192.168.1.71 15
floors_file() { echo "${PREFIX}/floors.list"; }

render_floor_config() { # id ip channel
  local id="$1" ip="$2" ch="$3" dir; dir="$(DATA_DIR)/zigbee2mqtt/$id"
  mkdir -p "$dir"
  if [ -f "$dir/configuration.yaml" ]; then
    # Nunca pisar la configuración de un piso ya emparejado: contiene la clave de la red Zigbee.
    warn "piso $id: ya tiene configuración; se conserva (no se toca la clave de red)"
    return
  fi
  fill_template "$ROOT_DIR/templates/z2m-configuration.yaml.tpl" "$dir/configuration.yaml" \
    "FLOOR=$id" "DONGLE_IP=$ip" "CHANNEL=$ch" "FRONTEND_PORT=$(floor_frontend_port "$id")"
}

render_compose() {
  local z2m="" id ip ch
  while read -r id ip ch; do
    [ -n "$id" ] || continue
    z2m+="$(fill_template "$ROOT_DIR/templates/z2m-service.yml.tpl" /dev/stdout \
      "FLOOR=$id" "Z2M_IMAGE=$Z2M_IMAGE" "DATA_DIR=$(DATA_DIR)" "TIMEZONE=$TIMEZONE")"
  done < "$(floors_file)"
  fill_template "$ROOT_DIR/templates/docker-compose.yml.tpl" "$PREFIX/docker-compose.yml" \
    "HA_IMAGE=$HA_IMAGE" "MOSQUITTO_IMAGE=$MOSQUITTO_IMAGE" "CLOUDFLARED_IMAGE=$CLOUDFLARED_IMAGE" \
    "DATA_DIR=$(DATA_DIR)" "TIMEZONE=$TIMEZONE" "Z2M_SERVICES=$z2m"
}

render_static() {
  local d; d="$(DATA_DIR)"
  mkdir -p "$d/homeassistant/packages" "$d/homeassistant/.storage" "$d/mosquitto/config" "$d/mosquitto/data"
  cp "$ROOT_DIR/templates/mosquitto.conf" "$d/mosquitto/config/mosquitto.conf"
  cp "$ROOT_DIR/templates/ays_ir.yaml" "$d/homeassistant/packages/ays_ir.yaml"
  [ -f "$d/homeassistant/configuration.yaml" ] || cp "$ROOT_DIR/templates/ha-configuration.yaml" "$d/homeassistant/configuration.yaml"
  # Proxy del túnel: se siembra SOLO antes del primer arranque de HA (después lo gestiona HA).
  if [ ! -f "$d/homeassistant/.storage/http" ]; then
    fill_template "$ROOT_DIR/templates/ha-http.json.tpl" "$d/homeassistant/.storage/http" "NOW=$(date -u +%Y-%m-%dT%H:%M:%S+00:00)"
  fi
}
