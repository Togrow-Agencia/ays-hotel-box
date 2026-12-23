# AYS Hotel Box

Instalador del **servidor de domótica del hotel**. Convierte un mini-PC en el equipo que conecta los dispositivos
Zigbee del hotel (luces, cortinas, sensores, controles IR de TV y aire acondicionado) con la plataforma AyS, sin
abrir puertos en el router y sin pagar la nube de Tuya.

## Qué hace, en palabras simples

Usted conecta un mini-PC a la red del hotel, pega **una línea** de comando con su código de instalación y el
instalador se encarga del resto. No necesita programar ni configurar nada a mano.

El instalador deja funcionando estas piezas:

| Pieza | Para qué sirve |
|---|---|
| **Home Assistant** | Es el "cerebro" del hotel: conoce todos los dispositivos y recibe las órdenes de la plataforma AyS. |
| **Zigbee2MQTT** (uno por piso) | Es el "traductor" que habla con los dispositivos Zigbee a través del Dongle de ese piso. |
| **Mosquitto** | Es el "buzón" por donde Zigbee2MQTT y Home Assistant se pasan mensajes. |
| **Túnel de Cloudflare** | Es un canal seguro que la plataforma AyS usa para llegar al hotel. El router del hotel no necesita ningún cambio. |
| **Acceso de soporte** | Un usuario protegido con llave, para que la agencia pueda ayudarle a distancia si algo falla. |
| **Respaldo diario** | Una copia diaria de la configuración, para poder recuperarla si el equipo se daña. |

## Lo que necesita

- Un **mini-PC** con Ubuntu Server 24.04 (o Debian 12), mínimo 2 GB de RAM y 20 GB de disco, con cable de red.
- Un **Sonoff Dongle Max por piso**, también con cable de red.
- Una **IP fija** para cada Dongle, reservada en el router (la guía explica cómo).
- El **código de instalación** que le entrega la agencia (por ejemplo `ABCD-EFGH`). Sirve una sola vez.

## Cómo se instala

1. Prepare la red y reserve las IP de los Dongles. La guía lo explica paso a paso.
2. Conéctese al mini-PC y pegue esta línea, cambiando `ABCD-EFGH` por su código:

   ```bash
   curl -fsSL https://github.com/Togrow-Agencia/ays-hotel-box/releases/latest/download/get.sh | sudo bash -s -- --code ABCD-EFGH
   ```

3. Espere a que aparezca **`INSTALACIÓN TERMINADA`**. Si falla, el instalador dice en rojo qué pasó. Corrija eso y
   ejecute **la misma línea otra vez**: continúa donde se quedó y no daña lo que ya está instalado.
4. Empareje los dispositivos de cada piso.

**La guía completa, con la preparación de la red, el emparejado de dispositivos y la solución a los errores más
comunes, está en [docs/GUIA-TECNICO.md](docs/GUIA-TECNICO.md).** Léala antes de la primera instalación.

## Qué hace el instalador, paso a paso

Mientras corre, usted verá estos pasos en pantalla:

1. **Revisa el equipo:** sistema operativo, espacio en disco, memoria, internet y puertos libres.
2. **Instala Docker** (el programa que ejecuta las piezas) si no lo tiene.
3. **Recibe la configuración del hotel** usando su código de instalación.
4. **Comprueba los Dongles:** pregunta cuántos pisos hay y la IP de cada Dongle, y verifica que respondan.
5. **Crea las configuraciones** de cada pieza.
6. **Arranca los servicios.**
7. **Configura Home Assistant:** crea el usuario, conecta Mosquitto y genera la clave que usa la plataforma AyS.
8. **Comprueba el túnel:** verifica que Home Assistant responde desde internet.
9. **Activa el acceso de soporte** y el respaldo diario.
10. **Avisa a la plataforma AyS** para que el hotel quede registrado.

Se puede ejecutar de nuevo sin riesgo. Nunca borra la configuración de un piso que ya tiene dispositivos
emparejados.

## Después de instalar

Estos comandos se escriben en el mini-PC:

| Comando | Qué hace |
|---|---|
| `sudo ays-box status` | Muestra si todo funciona. Debe terminar en `TODO BIEN`. |
| `sudo ays-box logs` | Muestra los mensajes del sistema, útil para pedir ayuda. |
| `sudo ays-box add-floor p2 192.168.1.72` | Agrega un piso nuevo (con la IP de su Dongle). |
| `sudo ays-box backup` | Hace una copia de respaldo ahora mismo. |
| `sudo ays-box version` | Muestra las versiones instaladas. |

## Importante

- **No abra puertos en el router.** El túnel no los necesita.
- **No borre** la carpeta `/opt/ays`: ahí está toda la configuración del hotel.
- **No use un Dongle con otro programa a la vez.** Cada Dongle es de un solo Zigbee2MQTT.
- **No comparta** el código de instalación ni el contenido de `/opt/ays/secrets/`.
- Las copias de respaldo se guardan en el mismo mini-PC (`/opt/ays/backups`, las últimas 14). Si quiere protegerse
  de un daño del disco, copie esa carpeta a otro lugar de vez en cuando.

## Ayuda

Si algo no se resuelve con la sección de errores de la guía, escriba a la agencia con:

- El resultado de `sudo ays-box status`.
- El archivo más reciente de `/opt/ays/logs/`.

La documentación interna de la agencia (formato del archivo del hotel, conexión con el backend, publicación de
versiones) está en [docs/AGENCIA.md](docs/AGENCIA.md).
