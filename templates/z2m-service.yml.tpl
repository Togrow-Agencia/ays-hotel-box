
  zigbee2mqtt-@FLOOR@:
    image: @Z2M_IMAGE@
    container_name: ays-z2m-@FLOOR@
    network_mode: host
    volumes:
      - @DATA_DIR@/zigbee2mqtt/@FLOOR@:/app/data
    environment:
      TZ: @TIMEZONE@
    depends_on: [mosquitto]
    restart: unless-stopped
