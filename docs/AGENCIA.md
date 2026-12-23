# Documentación interna de la agencia

Este documento es para quien prepara y mantiene el instalador (agencia). La empresa de domótica que instala en los
hoteles **no necesita leerlo**: le basta el [README](../README.md) y la [guía de instalación](GUIA-TECNICO.md).

## Preparar un hotel nuevo

1. **Túnel con nombre en Cloudflare** (uno por hotel), siguiendo [MANUAL-CLOUDFLARE.md](MANUAL-CLOUDFLARE.md).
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

## Cómo se distribuye

El repositorio es público y no contiene secretos. El técnico ejecuta una línea:

```bash
curl -fsSL https://github.com/Togrow-Agencia/ays-hotel-box/releases/latest/download/get.sh | sudo bash -s -- --code ABCD-EFGH
```

`get.sh` descarga `ays-hotel-box.tar.gz` de la última release, verifica su SHA-256 y ejecuta `install.sh`.

Publicar una versión: `git tag v1.0.0 && git push origin v1.0.0`. El workflow `.github/workflows/release.yml`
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
