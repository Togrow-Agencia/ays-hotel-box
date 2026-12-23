# AYS Hotel Box

Instalador del **servidor de domótica del hotel**. Convierte un mini-PC en el equipo que conecta los dispositivos
Zigbee del hotel (luces, cortinas, sensores, controles IR de TV y aire acondicionado) con la plataforma AyS, sin
abrir puertos en el router y sin pagar la nube de Tuya.

Esta versión es para **Fedora Server**. (La versión para Ubuntu Server está en la rama `main`.)

No hace falta saber programar: se copian y pegan comandos. Tiempo estimado: 40 a 60 minutos, más el emparejado de
los dispositivos.

## Qué queda instalado

| Pieza | Para qué sirve |
|---|---|
| **Home Assistant** | El "cerebro" del hotel: conoce los dispositivos y recibe las órdenes de la plataforma AyS. |
| **Zigbee2MQTT** (uno por piso) | El "traductor" que habla con los dispositivos Zigbee a través del Dongle de ese piso. |
| **Mosquitto** | El "buzón" por donde Zigbee2MQTT y Home Assistant se pasan mensajes. |
| **Túnel de Cloudflare** | Un canal seguro por el que la plataforma AyS llega al hotel. El router no necesita cambios. |
| **Acceso de soporte** | Un usuario protegido con llave para que la agencia pueda ayudar a distancia. |
| **Respaldo diario** | Una copia diaria de la configuración. |

## Cómo funciona todo

```
Dispositivo Zigbee ──► Dongle del piso ──► Zigbee2MQTT ──► Mosquitto ──► Home Assistant ──► Túnel ──► Plataforma AyS
(luz, cortina, IR)     (por cable, IP fija)  (uno por piso)   (buzón)       (cerebro)         (Cloudflare)
```

1. Los dispositivos de un piso se conectan por radio Zigbee al **Dongle** de ese piso. Cada Dongle está en la red
   por cable y tiene su IP fija.
2. Cada piso tiene su propio **Zigbee2MQTT**, que se conecta a su Dongle por esa IP, **descubre** los dispositivos
   y los publica en Mosquitto bajo el nombre `zigbee2mqtt/p1`, `zigbee2mqtt/p2`, etc.
3. **Mosquitto** es el buzón: solo guarda y reparte mensajes. No tiene pantalla ni contraseña, y solo es visible
   dentro del mini-PC.
4. **Home Assistant** lee ese buzón. Cuando Zigbee2MQTT anuncia un dispositivo nuevo, Home Assistant lo crea
   solo: no hay que configurarlo a mano.
5. La **plataforma AyS** habla con Home Assistant por el túnel. Ve la lista de dispositivos, el administrador del
   hotel asigna cada uno a su habitación, y desde ahí se controlan.

Los pasos 1 y 2 del flujo son los que usted hace al emparejar: encender el dispositivo para que el Dongle lo
descubra y ponerle un nombre que lo identifique.

## Lo que necesita antes de empezar

- [ ] **Código de instalación** que le da la agencia (formato `ABCD-EFGH`). Sirve una sola vez y vence.
- [ ] Un **mini-PC** con mínimo 2 GB de RAM y 20 GB de disco, con cable de red.
- [ ] Un **Sonoff Dongle Max por piso**, cada uno con cable de red.
- [ ] Un **USB de 8 GB o más**, teclado y pantalla para el mini-PC.
- [ ] Acceso al router del hotel para reservar una IP fija a cada Dongle.
- [ ] Un **portátil** conectado a la misma red.

Todo va por **cable**, nunca por Wi-Fi: así el mini-PC y los Dongles siempre están en la misma red y con la misma IP.

### ¿Quién crea el túnel de Cloudflare?

Normalmente la agencia: el túnel ya viene dentro del código de instalación y usted no tiene que hacer nada.
Si la agencia no puede crearlo, el túnel se puede crear en una cuenta de Cloudflare siguiendo:

- La guía oficial de Cloudflare: [crear un túnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/get-started/create-remote-tunnel/).
- La guía paso a paso de este repositorio, con los *public hostnames* y la protección del acceso SSH:
  [Túnel de Cloudflare de un hotel](docs/AGENCIA.md#túnel-de-cloudflare-de-un-hotel).

Al terminar se entregan a la agencia el **token del túnel** y la **dirección pública** de Home Assistant, y con ellos
la agencia genera el código de instalación. El token no se comparte por otro medio ni se pega en ningún otro sitio.

## Paso 1. Preparar la red

1. Conecte el mini-PC y cada Dongle por cable al router o switch.
2. En el router, **reserve una IP fija** para cada Dongle (se llama "DHCP reservation" o "IP estática").
   Ejemplo: piso 1 → `192.168.1.71`, piso 2 → `192.168.1.72`. Anote la IP de cada piso.
3. **No abra ningún puerto en el router.** El túnel no los necesita. Si alguien se lo pide, avise a la agencia.

## Paso 2. Instalar Fedora Server en el mini-PC

Si el mini-PC ya tiene Fedora Server con el servidor SSH activo, pase al paso 3.

1. En su portátil descargue **Fedora Server** (la edición *Server*, no *Workstation*) de
   `https://fedoraproject.org/server/download` (archivo `.iso`).
2. Descargue **balenaEtcher** (`https://etcher.balena.io`) o **Rufus** (solo Windows). Elija el `.iso`, elija el USB
   y pulse *Flash* o *Empezar*. Esto **borra** el USB.
3. Conecte al mini-PC el USB, el teclado, la pantalla y el cable de red, y enciéndalo. Mientras arranca, pulse
   repetidamente la tecla del menú de arranque (casi siempre **F12**, **F11**, **F10**, **F2**, **Esc** o **Supr**,
   según la marca) y elija el USB.
4. Elija **Install Fedora** y siga el instalador:
   - Idioma y teclado: los suyos.
   - Disco: instalación automática en **todo el disco** (borra todo el disco del mini-PC).
   - Red: debe mostrar una IP en el cable. Si el instalador permite ponerle nombre al servidor, use por ejemplo
     `hotel-box`.
   - Usuario: cree un **usuario** con **contraseña** y márquelo como **administrador**. Deje desactivada la cuenta
     `root`. Guarde el usuario y la contraseña.
5. Al terminar reinicie y retire el USB cuando se lo indique.
6. Cuando vea `hotel-box login:`, escriba su usuario, Enter, su contraseña, Enter. **Al escribir la contraseña no
   se ve nada en pantalla**, ni asteriscos. Es normal.
7. Escriba este comando y pulse Enter para ver la IP del mini-PC. Anote la primera cifra (por ejemplo `192.168.1.50`):

   ```bash
   hostname -I
   ```

8. Fedora Server trae el servidor SSH activo. Para confirmarlo escriba:

   ```bash
   systemctl is-active sshd
   ```

   Debe responder `active`. Si responde otra cosa, escriba `sudo systemctl enable --now sshd`.

## Paso 3. Conectarse al mini-PC desde el portátil

La **terminal** es la ventana donde se escriben comandos en vez de usar el mouse. El servidor no tiene
escritorio: la pantalla negra del mini-PC es una terminal, pero en ella **no se puede pegar texto**. Por eso los
comandos de esta guía se ejecutan desde la terminal del portátil, conectada al mini-PC:

1. **Windows:** pulse la tecla Windows, escriba `PowerShell` y ábralo. **Mac:** abra la aplicación **Terminal**.
2. Escriba lo siguiente (cambie el usuario y la IP por los suyos) y pulse Enter:

   ```bash
   ssh usuario@192.168.1.50
   ```

3. La primera vez pregunta `Are you sure you want to continue connecting?`. Escriba `yes` y Enter.
4. Escriba la contraseña del usuario (tampoco se ve) y Enter.

Cuando aparezca algo como `usuario@hotel-box:~$` ya está dentro del mini-PC: todo lo que escriba se ejecuta allá.
Para salir escriba `exit`.

**Para pegar un comando:** en PowerShell, clic derecho o `Ctrl + V`; en la Terminal de Mac, `Cmd + V`. Después pulse
**Enter**.

## Paso 4. Instalar

Pegue esta **única línea** y pulse Enter (cambie `ABCD-EFGH` por su código):

```bash
curl -fsSL https://raw.githubusercontent.com/Togrow-Agencia/ays-hotel-box/fedora/get.sh | sudo bash -s -- --code ABCD-EFGH
```

Esa línea descarga el instalador, comprueba que no esté alterado y lo ejecuta. `sudo` pide la contraseña del
usuario del mini-PC (tampoco se ve al escribirla).

El instalador pregunta **solo** lo que le falta:

- *¿Cuántos pisos tienen dispositivos Zigbee?* → el número de Dongles.
- *IP del Dongle del piso N* → la IP fija que reservó en el paso 1.

Verá una lista de pasos con ✔ verde. **Al final debe decir `INSTALACIÓN TERMINADA`.** Mientras corre hace esto:

1. Revisa el equipo: sistema, disco, memoria, internet y puertos libres.
2. Instala Docker (el programa que ejecuta las piezas) si falta y abre en el firewall el puerto 8123 para la red local.
3. Recibe la configuración del hotel con su código.
4. Comprueba que cada Dongle responde.
5. Crea las configuraciones y arranca los servicios.
6. Configura Home Assistant y genera la clave que usa la plataforma AyS.
7. Comprueba que Home Assistant responde desde internet por el túnel.
8. Activa el acceso de soporte y el respaldo diario.
9. Avisa a la plataforma AyS para que el hotel quede registrado.

**Si falla**, el instalador dice en rojo qué pasó. Corrija eso (ver "Si algo falla") y **ejecute la misma línea otra
vez**: continúa donde se quedó y no daña lo ya instalado. Nunca borra la configuración de un piso que ya tiene
dispositivos emparejados.

## Paso 5. Comprobar que quedó bien

```bash
sudo ays-box status
```

Debe terminar en **`TODO BIEN`**. Si dice `HAY PROBLEMAS`, mire qué línea tiene `!` y busque en "Si algo falla".

## Paso 6. Emparejar los dispositivos

El instalador deja todo listo, pero los dispositivos Zigbee (luces, cortinas, hub IR…) hay que emparejarlos.
Eso se hace en la pantalla web de **Zigbee2MQTT** (hay una por piso), donde se emparejan los dispositivos y se les
cambia el nombre. Esa pantalla está solo dentro del mini-PC y no tiene contraseña por seguridad. Para abrirla desde su portátil, escriba en una terminal **nueva** del
portátil (no en la que ya está conectada):

```bash
ssh -L 8099:127.0.0.1:8099 usuario@192.168.1.50
```

Deje esa ventana abierta y abra en el navegador `http://localhost:8099`. Es la pantalla del piso 1. El piso 2 usa
el puerto 8100, el piso 3 el 8101, y así.

1. En esa pantalla pulse **Permit join (All)**.
2. Ponga el dispositivo en modo emparejamiento (normalmente, mantener el botón 5 segundos hasta que parpadee).
3. Cuando aparezca, **póngale nombre** con esta regla, sin tildes ni espacios:

   `p<piso>_h<habitación>_<tipo>`, por ejemplo `p3_h301_ir`, `p3_h301_cortina`, `p3_h301_luz1`

   - El nombre debe ser **único en todo el hotel**.
   - Marque la casilla **"Update Home Assistant entity ID"** al renombrar.
4. Para el **hub IR (UFO-R4Z)** use el tipo `ir`. El control remoto se aprende apuntándolo al hub, a 3 o 5 cm, con
   un toque corto.
5. Al terminar un piso pulse **Disable join**, para que nadie más se empareje por accidente.

No pulse "Reset" en el Dongle una vez emparejado: obliga a emparejar de nuevo todo el piso.

## Paso 7. Comprobar que Home Assistant lo descubrió y asociarlo en AyS

Cuando Zigbee2MQTT empareja un dispositivo, Home Assistant lo descubre solo en unos segundos.

**Ver los dispositivos en Home Assistant:**

1. Desde un computador en la red del hotel, abra `http://IP-DEL-MINI-PC:8123` (la IP del paso 2, por ejemplo
   `http://192.168.1.50:8123`).
2. Usuario: `ays`. Contraseña: se ve en el mini-PC con este comando:

   ```bash
   sudo cat /opt/ays/secrets/ha-admin-password
   ```

3. Entre a **Configuración → Dispositivos y servicios → MQTT**. Allí aparece cada dispositivo emparejado, con el
   nombre que usted le puso (`p3_h301_cortina`, etc.). Si no aparece, espere un minuto y recargue.
4. Solo **mire**. No cambie integraciones, usuarios ni contraseñas.

**Asociarlo a la habitación en la plataforma AyS:**

El administrador del hotel entra a la plataforma AyS, ve la lista de dispositivos encontrados en Home Assistant y
asigna cada uno a su habitación y categoría (el nombre `p3_h301_…` le indica a qué piso y habitación
corresponde). Después de eso el dispositivo ya se puede controlar desde la plataforma y la app del huésped.

Para los controles IR (TV y aire), después de asociarlos hay que **aprender cada tecla** del control remoto desde
la plataforma: se apunta el control al hub, a 3 o 5 cm, y se pulsa la tecla una vez.

## Mosquitto: qué es y cómo ver los mensajes

Las pantallas web que se abren en el navegador son dos: **Zigbee2MQTT** (`localhost:8099`, para emparejar y
renombrar, paso 6) y **Home Assistant** (puerto 8123, paso 7). **Mosquitto no tiene pantalla web**: es el buzón que
corre en segundo plano y solo habla el protocolo MQTT. Lo que sí se puede hacer es **escuchar** los mensajes que
pasan por él, y eso sirve para saber si un dispositivo está hablando. Desde la terminal del mini-PC (conectada por
`ssh`):

```bash
sudo docker exec -it ays-mosquitto mosquitto_sub -h 127.0.0.1 -t 'zigbee2mqtt/#' -v
```

Se queda esperando y muestra una línea cada vez que algo pasa. Para salir pulse `Ctrl + C`.

| Qué hace | Qué ve en pantalla |
|---|---|
| Pulsa un botón o abre una puerta con un sensor | Una línea `zigbee2mqtt/p3/p3_h301_puerta {"contact":false,...}` |
| Enciende o apaga una luz desde AyS | Una línea con `"state":"ON"` o `"OFF"` en el nombre de esa luz |
| El Dongle de un piso está funcionando | Una línea `zigbee2mqtt/p3/bridge/state online` |

- Para ver **un solo piso**, cambie el filtro: `-t 'zigbee2mqtt/p3/#'`.
- Si al pulsar un botón o mover un sensor **no aparece ninguna línea**, el dispositivo no está llegando al Dongle:
  acérquelo, cámbiele la pila o revise el cable del Dongle.
- Si las líneas aparecen aquí pero el dispositivo **no aparece en Home Assistant**, ejecute
  `sudo ays-box logs homeassistant` y avise a la agencia.

Mosquitto no necesita ninguna configuración: el instalador ya lo dejó conectado a Zigbee2MQTT y a Home Assistant.

## Si algo falla

| Lo que ve | Qué significa | Qué hacer |
|---|---|---|
| `el código … inválido, ya usado o vencido` | El código de un solo uso ya se consumió | Pida uno nuevo a la agencia |
| `no se pudo contactar a la agencia` | Sin internet o DNS | Revise el cable y el internet del mini-PC; pruebe `ping 1.1.1.1` |
| `sin salida a internet hacia ghcr.io` | El firewall del hotel bloquea | Pida a TI del hotel permitir la salida por el puerto 443 |
| `el Dongle 192.168.1.7X no responde` | Dongle apagado, sin cable o con otra IP | Revise cable y luz del Dongle; confirme la IP reservada |
| `Home Assistant no responde en https://…` | El túnel no conecta | Ejecute `sudo ays-box logs cloudflared`; si dice *unauthorized* o *not found*, llame a la agencia |
| `ays-box status` marca un piso con `!` | Dongle caído | Revise cable y energía del Dongle de ese piso |
| `el puerto 8123 ya está ocupado` | Hay otro programa en el mini-PC | El equipo debe estar limpio; reinstale Fedora Server |

## Comandos del día a día

Se escriben en el mini-PC (conectado por `ssh`):

| Comando | Qué hace |
|---|---|
| `sudo ays-box status` | Muestra si todo funciona. |
| `sudo ays-box logs` | Muestra los mensajes del sistema, útil para pedir ayuda. |
| `sudo ays-box add-floor p2 192.168.1.72` | Agrega un piso nuevo con la IP de su Dongle. Luego empareje sus dispositivos (paso 6). |
| `sudo ays-box backup` | Hace una copia de respaldo ahora mismo. |
| `sudo ays-box version` | Muestra las versiones instaladas. |

## Importante

- No borre la carpeta `/opt/ays`: ahí está toda la configuración del hotel.
- No cambie la contraseña del usuario `ays` de Home Assistant: la guarda el sistema y la plataforma la necesita.
- No use un Dongle con otro programa a la vez (ZHA, otra copia de Zigbee2MQTT…): se pisan y fallan los dispositivos.
- No comparta el código de instalación ni el contenido de `/opt/ays/secrets/`, ni capturas donde se vean claves.
- Fedora trae **SELinux** y **firewalld** activos. Déjelos así: el instalador ya queda ajustado para funcionar con ellos.
- Los respaldos se guardan en el mismo mini-PC (`/opt/ays/backups`, los últimos 14). Para protegerse de un daño del
  disco, copie esa carpeta a otro lugar de vez en cuando.

## Pedir ayuda

Escriba a la agencia con el resultado de `sudo ays-box status` y el archivo más reciente de `/opt/ays/logs/`
(se ve con `sudo cat /opt/ays/logs/install-*.log`).

---

Documentación interna de la agencia (túnel de Cloudflare, formato del archivo del hotel, backend, versiones):
[docs/AGENCIA.md](docs/AGENCIA.md).
