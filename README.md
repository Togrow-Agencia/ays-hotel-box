# AYS Hotel Box

Instalador del **servidor de domótica del hotel**. Convierte un mini-PC en el equipo que conecta los dispositivos
Zigbee del hotel (luces, cortinas, sensores, controles IR de TV y aire acondicionado) con la plataforma AyS, sin
abrir puertos en el router y sin pagar la nube de Tuya.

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

## Lo que necesita antes de empezar

- [ ] **Código de instalación** que le da la agencia (formato `ABCD-EFGH`). Sirve una sola vez y vence.
- [ ] Un **mini-PC** con mínimo 2 GB de RAM y 20 GB de disco, con cable de red.
- [ ] Un **Sonoff Dongle Max por piso**, cada uno con cable de red.
- [ ] Un **USB de 8 GB o más**, teclado y pantalla para el mini-PC.
- [ ] Acceso al router del hotel para reservar una IP fija a cada Dongle.
- [ ] Un **portátil** conectado a la misma red.

Todo va por **cable**, nunca por Wi-Fi: así el mini-PC y los Dongles siempre están en la misma red y con la misma IP.

## Paso 1. Preparar la red

1. Conecte el mini-PC y cada Dongle por cable al router o switch.
2. En el router, **reserve una IP fija** para cada Dongle (se llama "DHCP reservation" o "IP estática").
   Ejemplo: piso 1 → `192.168.1.71`, piso 2 → `192.168.1.72`. Anote la IP de cada piso.
3. **No abra ningún puerto en el router.** El túnel no los necesita. Si alguien se lo pide, avise a la agencia.

## Paso 2. Instalar Ubuntu Server en el mini-PC

Si el mini-PC ya tiene Ubuntu Server 24.04 con el servidor SSH activado, pase al paso 3.

1. En su portátil descargue **Ubuntu Server 24.04 LTS** de `https://ubuntu.com/download/server` (archivo `.iso`).
2. Descargue **balenaEtcher** (`https://etcher.balena.io`) o **Rufus** (solo Windows). Elija el `.iso`, elija el USB
   y pulse *Flash* o *Empezar*. Esto **borra** el USB.
3. Conecte al mini-PC el USB, el teclado, la pantalla y el cable de red, y enciéndalo. Mientras arranca, pulse
   repetidamente la tecla del menú de arranque (casi siempre **F12**, **F11**, **F10**, **F2**, **Esc** o **Supr**,
   según la marca) y elija el USB.
4. Siga el instalador con las flechas y **Enter**:
   - Idioma y teclado: los suyos.
   - Tipo de instalación: **Ubuntu Server** (no la "minimized").
   - Red: debe mostrar una IP en el cable.
   - Disco: **"Use an entire disk"** (borra todo el disco del mini-PC).
   - Perfil: su nombre, un nombre para el servidor (por ejemplo `hotel-box`), un **usuario** y una **contraseña**.
     Guárdelos.
   - **Marque "Install OpenSSH server"** con la barra espaciadora. Sin esto no podrá conectarse desde su portátil.
   - Programas adicionales ("featured snaps"): ninguno.
5. Al terminar elija **Reboot Now** y retire el USB cuando se lo indique.
6. Cuando vea `hotel-box login:`, escriba su usuario, Enter, su contraseña, Enter. **Al escribir la contraseña no
   se ve nada en pantalla**, ni asteriscos. Es normal.
7. Escriba este comando y pulse Enter para ver la IP del mini-PC. Anote la primera cifra (por ejemplo `192.168.1.50`):

   ```bash
   hostname -I
   ```

## Paso 3. Conectarse al mini-PC desde el portátil

La **terminal** es la ventana donde se escriben comandos en vez de usar el mouse. El servidor Ubuntu no tiene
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
curl -fsSL https://github.com/Togrow-Agencia/ays-hotel-box/releases/latest/download/get.sh | sudo bash -s -- --code ABCD-EFGH
```

Esa línea descarga el instalador, comprueba que no esté alterado y lo ejecuta. `sudo` pide la contraseña del
usuario del mini-PC (tampoco se ve al escribirla).

El instalador pregunta **solo** lo que le falta:

- *¿Cuántos pisos tienen dispositivos Zigbee?* → el número de Dongles.
- *IP del Dongle del piso N* → la IP fija que reservó en el paso 1.

Verá una lista de pasos con ✔ verde. **Al final debe decir `INSTALACIÓN TERMINADA`.** Mientras corre hace esto:

1. Revisa el equipo: sistema, disco, memoria, internet y puertos libres.
2. Instala Docker (el programa que ejecuta las piezas) si falta.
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

El instalador deja todo listo, pero los dispositivos Zigbee (luces, cortinas, hub IR…) hay que emparejarlos. La
pantalla de emparejar de cada piso está solo dentro del mini-PC, y no tiene contraseña por seguridad. Para abrirla
desde su portátil, escriba en una terminal **nueva** del portátil (no en la que ya está conectada):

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

## Si algo falla

| Lo que ve | Qué significa | Qué hacer |
|---|---|---|
| `el código … inválido, ya usado o vencido` | El código de un solo uso ya se consumió | Pida uno nuevo a la agencia |
| `no se pudo contactar a la agencia` | Sin internet o DNS | Revise el cable y el internet del mini-PC; pruebe `ping 1.1.1.1` |
| `sin salida a internet hacia ghcr.io` | El firewall del hotel bloquea | Pida a TI del hotel permitir la salida por el puerto 443 |
| `el Dongle 192.168.1.7X no responde` | Dongle apagado, sin cable o con otra IP | Revise cable y luz del Dongle; confirme la IP reservada |
| `Home Assistant no responde en https://…` | El túnel no conecta | Ejecute `sudo ays-box logs cloudflared`; si dice *unauthorized* o *not found*, llame a la agencia |
| `ays-box status` marca un piso con `!` | Dongle caído | Revise cable y energía del Dongle de ese piso |
| `el puerto 8123 ya está ocupado` | Hay otro programa en el mini-PC | El equipo debe estar limpio; reinstale Ubuntu |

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
- Los respaldos se guardan en el mismo mini-PC (`/opt/ays/backups`, los últimos 14). Para protegerse de un daño del
  disco, copie esa carpeta a otro lugar de vez en cuando.

## Pedir ayuda

Escriba a la agencia con el resultado de `sudo ays-box status` y el archivo más reciente de `/opt/ays/logs/`
(se ve con `sudo cat /opt/ays/logs/install-*.log`).

---

Documentación interna de la agencia (túnel de Cloudflare, formato del archivo del hotel, backend, versiones):
[docs/AGENCIA.md](docs/AGENCIA.md).
