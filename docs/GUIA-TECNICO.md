# Guía de instalación del servidor del hotel (AYS Hotel Box)

**Para:** el técnico que instala el servidor de domótica en un hotel. No hace falta saber programar: se copian y
pegan comandos. Si algo sale distinto a esta guía, **pare y llame a la agencia** (no improvise).

Tiempo estimado: 40–60 minutos más el emparejado de dispositivos.

---

## 0. Qué va a quedar instalado

Un mini-PC en el hotel que controla luces, cortinas, sensores y controles IR (TV y aire) y que **la agencia
alcanza por internet sin abrir ningún puerto en el router**.

## 1. Antes de salir (lista de chequeo)

- [ ] **Código de instalación** de la agencia, con este formato: `ABCD-EFGH`. Sirve **una sola vez** y vence.
      Si ya lo usó o venció, pida otro.
- [ ] Mini-PC con **Ubuntu Server 24.04** instalado (o Debian 12), mínimo 2 GB de RAM y 20 GB de disco.
- [ ] Un **Sonoff Dongle Max por piso**.
- [ ] Cable de red para el mini-PC y para **cada Dongle** (todo por cable, nunca por Wi-Fi).
- [ ] Acceso al router para **reservar una IP fija** a cada Dongle (reserva DHCP). Anote la IP de cada piso.
- [ ] Un computador portátil para conectarse al mini-PC.

> **Por qué todo por cable:** en el laboratorio un equipo por Wi-Fi quedó en otra red sin que nadie lo notara
> y parecía "sin señal". Por cable no pasa.

## 2. Preparar la red del hotel

1. Conecte el mini-PC y cada Dongle por **cable** al switch/router.
2. En el router, **reserve una IP fija** para cada Dongle (busque "DHCP reservation" o "IP estática").
   Ejemplo: piso 1 → `192.168.1.71`, piso 2 → `192.168.1.72`.
3. Si el router lo permite, ponga estos equipos en una red aparte de la de los huéspedes (VLAN de domótica).
4. **No abra ningún puerto en el router.** Si alguien le pide abrir puertos, es un error: avise a la agencia.

## 3. Instalar

Conéctese al mini-PC (con teclado y pantalla, o por SSH) e inicie sesión. Luego:

Copie y pegue **una sola línea** (cambie `ABCD-EFGH` por el código que le dio la agencia):

```bash
curl -fsSL https://github.com/Togrow-Agencia/ays-hotel-box/releases/latest/download/get.sh | sudo bash -s -- --code ABCD-EFGH
```

Esa línea descarga el instalador, comprueba que no esté alterado y lo ejecuta.

El instalador hace preguntas **solo** si le falta un dato:

- *¿Cuántos pisos tienen dispositivos Zigbee?* → número de Dongles.
- *IP del Dongle del piso N* → la IP fija que reservó en el paso 2.

Verá una lista numerada de pasos con ✔ verde. **Al final debe decir `INSTALACIÓN TERMINADA`.**

**Si falla**, muestra un mensaje en rojo que dice qué pasó. Corrija eso (ver sección 6) y **vuelva a ejecutar el
mismo comando**: continúa donde se quedó y no daña lo ya instalado.

## 4. Comprobar que quedó bien

```bash
sudo ays-box status
```

Debe terminar en **`TODO BIEN`**. Si dice `HAY PROBLEMAS`, mire qué línea tiene `!` (sección 6).

## 5. Emparejar los dispositivos

El instalador deja todo listo, pero los dispositivos Zigbee (luces, cortinas, hub IR…) hay que emparejarlos.
La pantalla de emparejar de cada piso está **solo dentro del mini-PC** (por seguridad no tiene contraseña).
Para abrirla desde su portátil:

```bash
# En SU portátil (cambie 192.168.1.50 por la IP del mini-PC). Piso 1 usa el puerto 8099, piso 2 el 8100, etc.
ssh -L 8099:127.0.0.1:8099 usuario@192.168.1.50
```

y deje esa ventana abierta. En su navegador abra `http://localhost:8099` (esa es la pantalla del piso 1).

1. En esa pantalla pulse **Permit join (All)**.
2. Ponga el dispositivo en modo emparejamiento (normalmente mantener el botón 5 s hasta que parpadee).
3. Cuando aparezca, **póngale nombre** con esta regla, sin tildes ni espacios:

   `p<piso>_h<habitación>_<tipo>`   →   `p3_h301_ir`, `p3_h301_cortina`, `p3_h301_luz1`

   - El nombre debe ser **único en todo el hotel**.
   - Marque la casilla **"Update Home Assistant entity ID"** al renombrar.
4. Para el **hub IR (UFO-R4Z)**: use el tipo `ir`. Más adelante el control remoto se aprende **apuntándolo al hub**,
   a 3–5 cm, con un toque corto.
5. Cuando termine un piso, pulse **Disable join** (para que nadie más se empareje por accidente).

> **Importante:** no pulse "Reset" en el Dongle una vez emparejado: obliga a volver a emparejar todo el piso.

## 6. Si algo falla

| Lo que ve | Qué significa | Qué hacer |
|---|---|---|
| `el código … inválido, ya usado o vencido` | El código de un solo uso ya se consumió | Pida uno nuevo a la agencia |
| `no se pudo contactar a la agencia` | Sin internet o DNS | Revise cable e internet del mini-PC; pruebe `ping 1.1.1.1` |
| `sin salida a internet hacia ghcr.io` | El firewall del hotel bloquea | Pida a TI del hotel permitir salida al puerto 443 |
| `el Dongle 192.168.1.7X no responde` | Dongle apagado, sin cable o IP distinta | Revise cable y luz del Dongle; confirme la IP reservada |
| `Home Assistant no responde en https://…` | El túnel no conecta | Ejecute `sudo ays-box logs cloudflared`; si dice *unauthorized* o *not found*, llame a la agencia (el túnel ya viene creado por la agencia; usted no toca Cloudflare) |
| `ays-box status` marca un piso con `!` | Dongle caído | Revise cable/energía del Dongle de ese piso |
| `el puerto 8123 ya está ocupado` | Hay otro programa en el mini-PC | El equipo debe estar limpio; reinstale el sistema operativo |

**Para pedir ayuda**, tenga a mano: el resultado de `sudo ays-box status` y el archivo más reciente de
`/opt/ays/logs/` (se lo puede enviar con `sudo cat /opt/ays/logs/install-*.log`). **No envíe nunca** el contenido
de `/opt/ays/secrets/`.

## 7. Lo que NO debe hacer

- No cambie la contraseña del usuario `ays` de Home Assistant: la guarda el sistema y el backend la necesita.
- No borre `/opt/ays/` ni sus subcarpetas.
- No use el Dongle con otro programa a la vez (ZHA, otra copia de Zigbee2MQTT…): se pisan y fallan los dispositivos.
- No comparta capturas donde se vean claves, el código de instalación o el contenido de `/opt/ays/secrets/`.

## 8. Agregar un piso después

```bash
sudo ays-box add-floor p2 192.168.1.72
```

Crea la configuración y arranca su propio Zigbee2MQTT. Luego empareje los dispositivos de ese piso (sección 5).
