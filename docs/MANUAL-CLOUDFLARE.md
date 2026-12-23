# Manual de Cloudflare — túnel de un hotel

Este manual es **aparte del instalador**. El instalador (`install.sh`) solo instala el servidor del hotel y
**recibe el túnel ya creado**. Todo lo que se hace en el panel de Cloudflare está aquí, y lo puede hacer la
agencia o el cliente: los pasos son los mismos.

Resultado de este manual: un **token de túnel** y dos nombres de host (`ha-…` y `ssh-…`) que se ponen en el
bundle del hotel (ver `README.md`, "Formato del bundle").

## 0. Una sola vez por cuenta (no por hotel)

1. Dominio activo en Cloudflare (ya comprado y con los DNS de Cloudflare). En estos pasos se llama `<dominio>`.
2. Zero Trust activado en la cuenta: menú **Zero Trust**. El plan gratuito alcanza. Pide registrar una tarjeta.
3. Decidir el nombre del hotel en minúsculas, sin espacios ni tildes (`a-z`, `0-9`, `-`). Ejemplo: `tequendama`.
   Este nombre es el `hotelCode` del bundle.

## 1. Crear el túnel del hotel

1. Zero Trust → **Networks** → **Tunnels** → **Create a tunnel**.
2. Tipo **Cloudflared**. Nombre: `hotel-<hotelCode>` (ejemplo `hotel-tequendama`).
3. En la pantalla de instalación, **no ejecute nada**: solo copie el **token**. Es la cadena larga que sigue a
   `cloudflared service install` (empieza por `eyJ`). Guárdelo en un gestor de contraseñas.
   - Es un secreto: quien lo tenga puede conectarse como ese túnel. No va en correos ni chats abiertos.
   - Si se pierde o se filtra: en el mismo túnel, **Refresh token**, y se actualiza el bundle.
4. Siguiente. El estado dirá *Inactive* hasta que se instale el servidor del hotel. Es normal.

## 2. Public hostnames del túnel

En el túnel → pestaña **Public Hostname** → **Add a public hostname**. Cree dos:

| Subdominio | Dominio | Servicio |
|---|---|---|
| `ha-<hotelCode>` | `<dominio>` | **HTTP** → `localhost:8123` |
| `ssh-<hotelCode>` | `<dominio>` | **SSH** → `localhost:22` |

`localhost` es correcto: el instalador corre el túnel con la red del servidor, igual que el laboratorio.

La URL de Home Assistant que va en el bundle (`haBaseUrl`) es `https://ha-<hotelCode>.<dominio>`.

## 3. Proteger el acceso SSH (obligatorio)

El host `ssh-…` **no debe quedar abierto a internet**. Se protege con Cloudflare Access:

1. Zero Trust → **Access** → **Applications** → **Add an application** → **Self-hosted**.
2. Nombre: `ssh-<hotelCode>`. Hostname: `ssh-<hotelCode>.<dominio>`.
3. Política **Allow**, regla **Emails** con los correos de las personas de la agencia que darán soporte.
4. Guardar.

El host `ha-…` no lleva Access: el backend de AyS lo llama con el token de Home Assistant y Access le bloquearía
las llamadas. Su protección es el token de HA (ver `GUIA-TECNICO.md` y `README.md`, "Seguridad").

## 4. Qué se entrega al instalador

Se ponen en el bundle del hotel:

- `tunnelToken` → el token del paso 1.
- `haBaseUrl` → `https://ha-<hotelCode>.<dominio>`.
- `hotelCode` → el nombre del hotel.

El técnico del hotel **nunca ve el token**: recibe solo el código de instalación, que el backend canjea por el
bundle (o la agencia le pasa el archivo `bundle.json` por un canal seguro mientras ese backend no exista).

## 5. Comprobar que quedó bien

Con el servidor del hotel ya instalado:

1. Zero Trust → Networks → Tunnels: el túnel `hotel-<hotelCode>` debe decir **Healthy**.
2. Desde cualquier computador: abrir `https://ha-<hotelCode>.<dominio>` → debe cargar la pantalla de acceso de
   Home Assistant.
3. Desde un equipo de la agencia: abrir `https://ssh-<hotelCode>.<dominio>` en el navegador → debe pedir
   iniciar sesión con el correo (Access). Si carga sin pedir nada, la política del paso 3 no está aplicada.

## 6. Problemas comunes

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| El túnel sigue *Inactive* tras instalar | Token mal copiado, o el servidor no tiene internet | Revisar el token; en el servidor: `sudo ays-box logs cloudflared` |
| `ha-…` da error 502 o 1033 | Home Assistant aún no arrancó, o el servicio apunta a otro puerto | Esperar 2 minutos; verificar que el servicio sea HTTP `localhost:8123` |
| `ha-…` da 400 *Bad Request* | Home Assistant no confía en el proxy | El instalador lo configura solo (`templates/ha-http.json.tpl`). Si se reinstaló HA a mano, volver a ejecutar el instalador |
| El nombre no resuelve | Falta el DNS del hostname | Revisar que los dos *Public hostnames* existan en el túnel |
| Se filtró el token | — | Túnel → **Refresh token**, actualizar el bundle y ejecutar de nuevo el instalador en el hotel |

## Cuando haya automatización

Más adelante, el backend podría crear el túnel solo (API de Cloudflare) al canjear el código. Eso exige un API
token de Cloudflare con permisos de túneles y DNS, y no está construido. Hasta entonces, este manual es el camino.
