# Documentación interna de la agencia

Este documento es para quien prepara y mantiene el instalador (agencia). La empresa de domótica que instala en los
hoteles **no necesita leerlo**: le basta el [README](../README.md).

## Preparar un hotel nuevo

1. **Túnel con nombre en Cloudflare** (uno por hotel), siguiendo la sección "Túnel de Cloudflare de un hotel" de este documento.
   De ahí salen el token del túnel y `haBaseUrl`.
2. Una **llave SSH de soporte** de la agencia (`ssh-ed25519 …`).
3. Crear el **bundle** del hotel (formato abajo) y generar el **código de instalación** de un solo uso.
4. Entregar al técnico solo el código. **Nunca** el token del túnel.

## Formato del bundle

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

`floors` es opcional: si falta, el instalador pregunta los pisos al técnico. `hotelCode` solo admite `a-z`, `0-9` y `-`.

Para instalar sin código se usa `install.sh --bundle archivo.json`. En ese caso no se avisa al backend y las
credenciales de Home Assistant se registran a mano.

## Contrato con el backend

**`POST /api/v1/installations/redeem`** — público, limitado por IP.
Body `{"code":"ABCDEFGH"}` → `200` con el bundle. `404`/`410` si el código no existe, ya se usó o venció.
El código debe ser de un solo uso, de vida corta y con límite de intentos fallidos.

**`POST /api/v1/installations/complete`** — `Authorization: Bearer <completeToken>`.
Body `{"hotelCode","haBaseUrl","haToken","floors":["p1",…]}` → `200/201/204`.
El backend registra las credenciales del hotel (`providerType=HOME_ASSISTANT`, `baseUrl=haBaseUrl`,
`accessId=home-assistant`, `accessSecret=haToken`), lo que además valida la conexión contra HA.

## Antes de entregar el instalador a un técnico

1. **El backend debe tener desplegados los endpoints `redeem` y `complete`** (sección anterior). El instalador los
   usa para que el técnico nunca vea el token del túnel y para que las credenciales de Home Assistant queden
   registradas en el hotel sin copiarlas a mano. La dirección sale de la variable `AYS_BACKEND_URL`; si no se
   define, el instalador usa la del backend de producción. Para otro entorno:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/Togrow-Agencia/ays-hotel-box/fedora/get.sh | sudo AYS_BACKEND_URL=https://<backend> bash -s -- --code ABCD-EFGH
   ```

2. **Publicar la release de Fedora**, con `git tag fedora-v1.0.0 && git push origin fedora-v1.0.0`. Mientras no
   exista, la línea de instalación responde "no hay una versión para Fedora publicada".
3. Crear la instalación del hotel en el panel (`POST installations`) y entregar al técnico solo el código.

## Cómo se distribuye

El repositorio es público y no contiene secretos. El técnico ejecuta una línea:

```bash
curl -fsSL https://raw.githubusercontent.com/Togrow-Agencia/ays-hotel-box/fedora/get.sh | sudo bash -s -- --code ABCD-EFGH
```

`get.sh` busca la última release de Fedora (etiqueta `fedora-v…`), descarga `ays-hotel-box.tar.gz`, verifica su
SHA-256 y ejecuta `install.sh`. Las releases de Fedora llevan su propia etiqueta y no se marcan como "latest", para
no tapar a las de Ubuntu (etiquetas `v…`, rama `main`).

Publicar una versión: `git tag fedora-v1.0.0 && git push origin fedora-v1.0.0`. El workflow `.github/workflows/release.yml`
pasa `shellcheck`, empaqueta y crea la release con `get.sh`, el tarball y el hash. El hash viene del mismo origen
que el tarball: protege contra descargas corruptas, no contra una cuenta de GitHub comprometida. Por eso la
organización debe tener 2FA obligatorio.

## Actualizar versiones

Las imágenes están fijadas por digest en `versions.env`. Para actualizar: probar primero en un entorno de pruebas,
cambiar los digests, publicar una versión nueva del instalador y aplicarla en cada hotel por SSH
(`docker compose pull && docker compose up -d` en `/opt/ays`). Nada se actualiza solo.

## Seguridad: decisiones a tener presentes

- El token del túnel vive en `/opt/ays/.env` (permisos 600), nunca en el compose ni en los registros.
- `aysadmin` tiene sudo sin contraseña y pertenece al grupo `docker` (equivale a root). Es una decisión para poder
  dar soporte remoto; la protección real es la llave SSH más Cloudflare Access.
- El broker MQTT y la interfaz de Zigbee2MQTT escuchan solo en `127.0.0.1` y sin autenticación, por eso el
  mini-PC no debe exponer esos puertos.
- Los respaldos contienen las claves de la red Zigbee. Quedan en `/opt/ays/backups` (14 días); si se quiere
  recuperar de un fallo de disco, hay que copiarlos fuera del hotel.

---

# Túnel de Cloudflare de un hotel

Esta parte es **aparte del instalador**. El instalador (`install.sh`) solo instala el servidor del hotel y
**recibe el túnel ya creado**. Todo lo que se hace en el panel de Cloudflare está aquí, y lo puede hacer la
agencia o el cliente: los pasos son los mismos.

Resultado de estos pasos: un **token de túnel** y dos nombres de host (`ha-…` y `ssh-…`) que se ponen en el
bundle del hotel (ver "Formato del bundle" arriba).

## Túnel, paso 0. Una sola vez por cuenta (no por hotel)

1. Dominio activo en Cloudflare (ya comprado y con los DNS de Cloudflare). En estos pasos se llama `<dominio>`.
2. Zero Trust activado en la cuenta: menú **Zero Trust**. El plan gratuito alcanza. Pide registrar una tarjeta.
3. Decidir el nombre del hotel en minúsculas, sin espacios ni tildes (`a-z`, `0-9`, `-`). Ejemplo: `tequendama`.
   Este nombre es el `hotelCode` del bundle.

## Túnel, paso 1. Crear el túnel del hotel

1. Zero Trust → **Networks** → **Tunnels** → **Create a tunnel**.
2. Tipo **Cloudflared**. Nombre: `hotel-<hotelCode>` (ejemplo `hotel-tequendama`).
3. En la pantalla de instalación, **no ejecute nada**: solo copie el **token**. Es la cadena larga que sigue a
   `cloudflared service install` (empieza por `eyJ`). Guárdelo en un gestor de contraseñas.
   - Es un secreto: quien lo tenga puede conectarse como ese túnel. No va en correos ni chats abiertos.
   - Si se pierde o se filtra: en el mismo túnel, **Refresh token**, y se actualiza el bundle.
4. Siguiente. El estado dirá *Inactive* hasta que se instale el servidor del hotel. Es normal.

## Túnel, paso 2. Public hostnames del túnel

En el túnel → pestaña **Public Hostname** → **Add a public hostname**. Cree dos:

| Subdominio | Dominio | Servicio |
|---|---|---|
| `ha-<hotelCode>` | `<dominio>` | **HTTP** → `localhost:8123` |
| `ssh-<hotelCode>` | `<dominio>` | **SSH** → `localhost:22` |

`localhost` es correcto: el instalador corre el túnel con la red del propio servidor, así que `localhost` apunta a Home Assistant.

La URL de Home Assistant que va en el bundle (`haBaseUrl`) es `https://ha-<hotelCode>.<dominio>`.

## Túnel, paso 3. Proteger el acceso SSH (obligatorio)

El host `ssh-…` **no debe quedar abierto a internet**. Se protege con Cloudflare Access:

1. Zero Trust → **Access** → **Applications** → **Add an application** → **Self-hosted**.
2. Nombre: `ssh-<hotelCode>`. Hostname: `ssh-<hotelCode>.<dominio>`.
3. Política **Allow**, regla **Emails** con los correos de las personas de la agencia que darán soporte.
4. Guardar.

El host `ha-…` no lleva Access: el backend de AyS lo llama con el token de Home Assistant y Access le bloquearía
las llamadas. Su protección es el token de HA (ver "Seguridad" arriba).

## Túnel, paso 4. Qué se entrega al instalador

Se ponen en el bundle del hotel:

- `tunnelToken` → el token del paso 1.
- `haBaseUrl` → `https://ha-<hotelCode>.<dominio>`.
- `hotelCode` → el nombre del hotel.

El técnico del hotel **nunca ve el token**: recibe solo el código de instalación, que el backend canjea por el
bundle. Si se instala con el archivo `bundle.json` en lugar del código, la agencia se lo entrega por un canal seguro.

## Túnel, paso 5. Comprobar que quedó bien

Con el servidor del hotel ya instalado:

1. Zero Trust → Networks → Tunnels: el túnel `hotel-<hotelCode>` debe decir **Healthy**.
2. Desde cualquier computador: abrir `https://ha-<hotelCode>.<dominio>` → debe cargar la pantalla de acceso de
   Home Assistant.
3. Desde un equipo de la agencia: abrir `https://ssh-<hotelCode>.<dominio>` en el navegador → debe pedir
   iniciar sesión con el correo (Access). Si carga sin pedir nada, la política del paso 3 no está aplicada.

## Túnel, paso 6. Problemas comunes

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| El túnel sigue *Inactive* tras instalar | Token mal copiado, o el servidor no tiene internet | Revisar el token; en el servidor: `sudo ays-box logs cloudflared` |
| `ha-…` da error 502 o 1033 | Home Assistant aún no arrancó, o el servicio apunta a otro puerto | Esperar 2 minutos; verificar que el servicio sea HTTP `localhost:8123` |
| `ha-…` da 400 *Bad Request* | Home Assistant no confía en el proxy | El instalador lo configura solo (`templates/ha-http.json.tpl`). Si se reinstaló HA a mano, volver a ejecutar el instalador |
| El nombre no resuelve | Falta el DNS del hostname | Revisar que los dos *Public hostnames* existan en el túnel |
| Se filtró el token | — | Túnel → **Refresh token**, actualizar el bundle y ejecutar de nuevo el instalador en el hotel |

