#!/usr/bin/env bash
# AYS Hotel Box — descargador. Es lo que ejecuta el técnico con una sola línea:
#
#   curl -fsSL https://github.com/Togrow-Agencia/ays-hotel-box/releases/latest/download/get.sh \
#     | sudo bash -s -- --code ABCD-EFGH
#
# Descarga la release, verifica su SHA-256 y ejecuta install.sh con los mismos argumentos.
# Todo está dentro de una función que se llama en la última línea: si la descarga de este
# script se corta a la mitad, bash no ejecuta nada incompleto.

main() {
  set -euo pipefail

  local repo="${AYS_BOX_REPO:-Togrow-Agencia/ays-hotel-box}"
  local base="https://github.com/${repo}/releases/latest/download"
  local tarball="ays-hotel-box.tar.gz"

  [ "$(id -u)" -eq 0 ] || { echo "ERROR: ejecute con sudo (… | sudo bash -s -- --code XXXX)" >&2; exit 1; }
  command -v curl >/dev/null || { echo "ERROR: falta curl (sudo apt-get install -y curl)" >&2; exit 1; }
  command -v sha256sum >/dev/null || { echo "ERROR: falta sha256sum" >&2; exit 1; }

  local work; work="$(mktemp -d /tmp/ays-box.XXXXXX)"
  # Comillas dobles: el valor se fija ahora. Con comillas simples el trap corre al salir del
  # script, cuando la variable local ya no existe, y 'set -u' lo convierte en un error.
  # shellcheck disable=SC2064
  trap "rm -rf '$work'" EXIT

  echo "==> Descargando el instalador"
  curl -fsSL --retry 3 --connect-timeout 15 -o "$work/$tarball" "$base/$tarball" \
    || { echo "ERROR: no se pudo descargar el instalador. Revise internet o pida un enlace nuevo a la agencia." >&2; exit 1; }
  curl -fsSL --retry 3 --connect-timeout 15 -o "$work/$tarball.sha256" "$base/$tarball.sha256" \
    || { echo "ERROR: no se pudo descargar la suma de verificación." >&2; exit 1; }

  echo "==> Verificando integridad (SHA-256)"
  ( cd "$work" && sha256sum -c "$tarball.sha256" >/dev/null ) \
    || { echo "ERROR: la verificación falló. No se ejecuta nada. Avise a la agencia." >&2; exit 1; }

  mkdir "$work/src"
  tar -xzf "$work/$tarball" -C "$work/src" --strip-components=1
  [ -f "$work/src/install.sh" ] || { echo "ERROR: el paquete no trae install.sh" >&2; exit 1; }

  echo "==> Ejecutando el instalador"
  # Sin 'exec' para que el trap limpie el directorio temporal; install.sh se copia a /opt/ays/box.
  bash "$work/src/install.sh" "$@"
}

main "$@"
