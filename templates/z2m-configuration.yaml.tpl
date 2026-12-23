homeassistant:
  enabled: true
mqtt:
  base_topic: zigbee2mqtt/@FLOOR@
  server: mqtt://127.0.0.1:1883
serial:
  port: tcp://@DONGLE_IP@:6638
  adapter: ember
advanced:
  channel: @CHANNEL@
  log_level: info
  # GENERATE: Z2M crea claves aleatorias en el primer arranque. NUNCA dejar la clave pública por defecto.
  network_key: GENERATE
  pan_id: GENERATE
  ext_pan_id: GENERATE
frontend:
  enabled: true
  port: @FRONTEND_PORT@
  host: 127.0.0.1
version: 5
