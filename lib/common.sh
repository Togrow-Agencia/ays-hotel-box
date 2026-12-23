# shellcheck shell=bash
# Funciones comunes del instalador AYS Hotel Box. Se carga con `source`.

if [ -t 1 ]; then C_R=$'\033[31m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_B=$'\033[1m'; C_0=$'\033[0m'; else C_R=; C_G=; C_Y=; C_B=; C_0=; fi

STEP_N=0
log()  { printf '%s\n' "$*" | tee -a "${LOG_FILE:-/dev/null}"; }
step() { STEP_N=$((STEP_N + 1)); log ""; log "${C_B}[$STEP_N] $*${C_0}"; }
ok()   { log "    ${C_G}✔${C_0} $*"; }
warn() { log "    ${C_Y}!${C_0} $*"; }
die()  {
  log ""
  log "${C_R}✘ ERROR: $*${C_0}"
  log "  Registro completo: ${LOG_FILE:-(sin registro)}"
  log "  Puede volver a ejecutar el instalador: continúa donde se quedó."
  exit 1
}

require_cmd() { command -v "$1" >/dev/null 2>&1 || die "falta el comando '$1'"; }

# Marcas de paso completado para que install.sh sea re-ejecutable.
state_dir() { echo "${PREFIX}/state"; }
step_done()  { [ -f "$(state_dir)/$1.done" ]; }
mark_done()  { mkdir -p "$(state_dir)"; date -u +%FT%TZ > "$(state_dir)/$1.done"; }

# ask VAR "Pregunta" [defecto]  — respeta ASSUME_YES (usa el defecto sin preguntar).
ask() {
  local var="$1" prompt="$2" def="${3:-}" reply
  # Con `curl … | sudo bash` la entrada estándar es el pipe: se pregunta por /dev/tty si existe.
  local tty_ok=0
  { : < /dev/tty; } 2>/dev/null && tty_ok=1
  if [ "${ASSUME_YES:-0}" = 1 ] || { [ ! -t 0 ] && [ "$tty_ok" = 0 ]; }; then
    [ -n "$def" ] || die "falta el dato '$prompt' y no hay terminal interactiva"
    printf -v "$var" '%s' "$def"; return
  fi
  if [ -t 0 ]; then
    read -r -p "    $prompt${def:+ [$def]}: " reply
  else
    printf '    %s%s: ' "$prompt" "${def:+ [$def]}" > /dev/tty
    read -r reply < /dev/tty
  fi
  printf -v "$var" '%s' "${reply:-$def}"
}

valid_ipv4() {
  local ip="$1" o
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  IFS=. read -ra o <<< "$ip"
  for n in "${o[@]}"; do [ "$n" -le 255 ] || return 1; done
}

valid_floor_id() { [[ "$1" =~ ^p[0-9]{1,2}$ ]]; }

tcp_open() { # host port [timeout_s]
  timeout "${3:-4}" bash -c "exec 3<>/dev/tcp/$1/$2" 2>/dev/null
}

# Genera una cadena aleatoria URL-safe de n bytes.
rand() { python3 -I -c "import secrets,sys;print(secrets.token_urlsafe(int(sys.argv[1])))" "${1:-18}"; }

# Valor de un campo del bundle JSON (vacío si no existe). Uso: jget '.hotelCode'
jget() { python3 -I - "$BUNDLE_FILE" "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for part in [p for p in sys.argv[2].lstrip('.').split('.') if p]:
    d = d.get(part) if isinstance(d, dict) else None
    if d is None:
        break
print("" if d is None else (json.dumps(d) if isinstance(d, (dict, list)) else d))
PY
}
