#!/usr/bin/env bash
# Install build deps via apt when cmake / ngrok are missing, and cloudflared from GitHub releases.
# On a TTY, a bunny hops and spins until apt reaches unpack/configure output.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

PKGS=(cmake build-essential nodejs npm pkg-config)

# Each pose is 6 lines x 12 columns. Line index 3 anchors the status text.
BUNNY_LINES=6
BUNNY_MSG_ROW=3

spinner_pid=""
spinner_rows=0
spinner_colored=0
use_spinner=0
bunny_color=""
heart_color=""
star_color=""
shadow_color=""
if [[ -t 1 && "${TERM:-}" != "dumb" ]]; then
  use_spinner=1
fi

# Poses: sit, blush, kyun (<3), blink, ear wiggles, crouch, rise, air, drop, land,
# plus an in-place spin (turn, side, back with a cotton tail, dizzy).
bunny_fill() {
  local -n _rows="$1"
  local pose="$2"
  case "${pose}" in
    blush)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        " (>'.'<)    "
        ' (")_(")    '
        '    ..      '
      )
      ;;
    kyun)
      _rows=(
        '            '
        '    <3      '
        '  (\__/)    '
        " (>'.'<)    "
        ' (")_(")    '
        '    ..      '
      )
      ;;
    blink)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        " (='-'=)    "
        ' (")_(")    '
        '    ..      '
      )
      ;;
    wiggle_l)
      _rows=(
        '            '
        '            '
        ' (\__/)     '
        " (='.'=)    "
        ' (")_(")    '
        '    ..      '
      )
      ;;
    wiggle_r)
      _rows=(
        '            '
        '            '
        '   (\__/)   '
        " (='.'=)    "
        ' (")_(")    '
        '    ..      '
      )
      ;;
    crouch)
      _rows=(
        '            '
        '            '
        '  (___)     '
        " (='-'=)    "
        '(")___(")   '
        '   ....     '
      )
      ;;
    rise)
      _rows=(
        '            '
        '  (\__/)    '
        " (='^'=)    "
        '  (")(")    '
        '            '
        '    ..      '
      )
      ;;
    air)
      _rows=(
        '  (\__/)    '
        " (>'^'<)    "
        '  (")(")    '
        '            '
        '            '
        '    ..      '
      )
      ;;
    air_l)
      _rows=(
        '* (\__/)    '
        " (>'^'<)    "
        '  (")(")    '
        '            '
        '            '
        '    ..      '
      )
      ;;
    air_r)
      _rows=(
        '  (\__/) *  '
        " (>'^'<)    "
        '  (")(")    '
        '            '
        '            '
        '    ..      '
      )
      ;;
    drop)
      _rows=(
        '            '
        '  (\__/)    '
        " (='o'=)    "
        '  (")(")    '
        '            '
        '    ..      '
      )
      ;;
    land)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        " (>'^'<)    "
        '~(")(")~    '
        '  ~    ~    '
      )
      ;;
    turn_l)
      _rows=(
        '            '
        '            '
        ' (\__/)     '
        " (='.<)     "
        '  (")       '
        '    ..      '
      )
      ;;
    side_l)
      _rows=(
        '            '
        '            '
        '   (\       '
        '  (o<)      '
        '   (")      '
        '    ..      '
      )
      ;;
    back)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        ' (     )    '
        '  ( oo )    '
        '    ..      '
      )
      ;;
    back2)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        ' (     )    '
        ' (  oo  )   '
        '    ..      '
      )
      ;;
    side_r)
      _rows=(
        '            '
        '            '
        '       /)   '
        '      (o>)  '
        '      (")   '
        '    ..      '
      )
      ;;
    turn_r)
      _rows=(
        '            '
        '            '
        '   (\__/)   '
        "   (>'.=)   "
        '    (")     '
        '    ..      '
      )
      ;;
    dizzy)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        ' ( @.@ )    '
        ' (")_(")    '
        '    ..      '
      )
      ;;
    *)
      _rows=(
        '            '
        '            '
        '  (\__/)    '
        " (='.'=)    "
        ' (")_(")    '
        '    ..      '
      )
      ;;
  esac
}

draw_bunny_frame() {
  local pose="$1"
  local msg="$2"
  local -a rows=()
  local i row suffix
  bunny_fill rows "${pose}"
  for i in "${!rows[@]}"; do
    row="${rows[$i]}"
    if [[ "${i}" -eq "${BUNNY_MSG_ROW}" ]]; then
      suffix="  ${msg}"
    else
      suffix=""
    fi
    printf '\r\033[2K' >&2
    if [[ -z "${bunny_color}" ]]; then
      printf '%s' "${row}" >&2
    elif [[ "${row}" != *'('* && ( "${row}" == *'..'* || "${row}" == *'~'* ) ]]; then
      printf '%s%s' "${shadow_color}" "${row}" >&2
    elif [[ "${row}" == *'<3'* ]]; then
      printf '%s%s%s<3%s%s' \
        "${bunny_color}" "${row%%<3*}" "${heart_color}" "${bunny_color}" "${row#*<3}" >&2
    elif [[ "${row}" == *'*'* ]]; then
      printf '%s%s%s*%s%s' \
        "${bunny_color}" "${row%%\**}" "${star_color}" "${bunny_color}" "${row#*\*}" >&2
    else
      printf '%s%s' "${bunny_color}" "${row}" >&2
    fi
    if [[ -n "${bunny_color}" ]]; then
      printf '\033[0m' >&2
    fi
    printf '%s\n' "${suffix}" >&2
  done
  printf '\033[%dA' "${#rows[@]}" >&2
}

stop_spinner() {
  local pid="${spinner_pid}"
  spinner_pid=""
  if [[ -n "${pid}" ]]; then
    kill "${pid}" 2>/dev/null || true
    wait "${pid}" 2>/dev/null || true
  fi
  local rows="${spinner_rows}"
  spinner_rows=0
  if [[ "${rows}" -gt 0 ]]; then
    local i
    for ((i = 0; i < rows; i++)); do
      printf '\r\033[2K\n' >&2
    done
    printf '\033[%dA\033[?25h' "${rows}" >&2
    if [[ "${spinner_colored}" -eq 1 ]]; then
      printf '\033[0m' >&2
    fi
    spinner_colored=0
  fi
}

start_spinner() {
  local msg="$1"
  stop_spinner
  if [[ "${use_spinner}" -eq 0 ]]; then
    printf '%s\n' "${msg}" >&2
    return 0
  fi
  spinner_rows="${BUNNY_LINES}"
  if [[ -z "${NO_COLOR:-}" ]]; then
    spinner_colored=1
  fi
  (
    bunny_color=""
    heart_color=""
    star_color=""
    shadow_color=""
    if [[ -z "${NO_COLOR:-}" ]]; then
      bunny_color=$'\033[95m'
      heart_color=$'\033[91m'
      star_color=$'\033[93m'
      shadow_color=$'\033[2m'
      if command -v tput >/dev/null 2>&1; then
        color_count="$(tput colors 2>/dev/null || true)"
        if [[ "${color_count}" =~ ^[0-9]+$ && "${color_count}" -ge 256 ]]; then
          bunny_color=$'\033[38;5;218m'
          heart_color=$'\033[38;5;205m'
          star_color=$'\033[38;5;222m'
          shadow_color=$'\033[38;5;245m'
        fi
      fi
    fi
    printf '\033[?25l' >&2
    hop=(
      'sit:0.14'
      'crouch:0.10'
      'rise:0.08'
      'air:0.11'
      'air_l:0.13'
      'air_r:0.13'
      'air:0.11'
      'drop:0.08'
      'land:0.12'
      'sit:0.10'
      'turn_l:0.07'
      'side_l:0.09'
      'back:0.08'
      'back2:0.10'
      'side_r:0.09'
      'turn_r:0.07'
      'dizzy:0.18'
      'sit:0.12'
      'blush:0.10'
      'kyun:0.20'
      'blink:0.08'
      'wiggle_l:0.07'
      'wiggle_r:0.07'
      'sit:0.12'
    )
    i=0
    while true; do
      step="${hop[i]}"
      draw_bunny_frame "${step%%:*}" "${msg}"
      sleep "${step#*:}"
      i=$(( (i + 1) % ${#hop[@]} ))
    done
  ) &
  spinner_pid=$!
}

preview_bunny() {
  start_spinner "Downloading packages..."
  if [[ -n "${spinner_pid}" ]]; then
    wait "${spinner_pid}" || true
  fi
}

trap stop_spinner EXIT
trap 'stop_spinner; trap - INT; kill -s INT "$$"' INT
trap 'stop_spinner; trap - TERM; kill -s TERM "$$"' TERM

resolve_sudo() {
  if [[ "$(id -u)" -eq 0 ]]; then
    SUDO=()
  elif command -v sudo >/dev/null 2>&1; then
    SUDO=(sudo)
  else
    die "Need root or sudo to install: ${PKGS[*]}"
  fi
}

is_unpack_phase() {
  local line="$1"
  [[ "${line}" == *"Extracting templates"* ]] \
    || [[ "${line}" == *"Selecting previously"* ]] \
    || [[ "${line}" == *"Preparing to unpack"* ]] \
    || [[ "${line}" == *"Unpacking "* ]] \
    || [[ "${line}" == *"Setting up "* ]]
}

run_apt_update() {
  start_spinner "Updating apt index..."
  "${SUDO[@]}" apt-get update -qq
  stop_spinner
}

run_apt_install() {
  if [[ "${use_spinner}" -eq 0 ]]; then
    "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${PKGS[@]}"
    return
  fi

  local show_output=0 line ec_file ec
  local -a suppressed=()
  ec_file="$(mktemp)"
  start_spinner "Downloading packages..."

  while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ "${show_output}" -eq 0 ]]; then
      if is_unpack_phase "${line}"; then
        stop_spinner
        show_output=1
        printf '%s\n' "${line}"
      else
        suppressed+=("${line}")
      fi
    else
      printf '%s\n' "${line}"
    fi
  done < <(
    set +e
    "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${PKGS[@]}" 2>&1
    echo $? >"${ec_file}"
  )

  stop_spinner
  ec="$(cat "${ec_file}")"
  rm -f "${ec_file}"
  # If apt failed before unpack output, dump buffered lines so errors are visible.
  if [[ "${ec}" -ne 0 && "${show_output}" -eq 0 && ${#suppressed[@]} -gt 0 ]]; then
    printf '%s\n' "${suppressed[@]}"
  fi
  return "${ec}"
}

if [[ "${1:-}" == "preview" ]]; then
  preview_bunny
  exit 0
fi

if ! command -v cmake >/dev/null 2>&1; then
  log "Installing build deps..."
  resolve_sudo
  run_apt_update
  run_apt_install
fi

if ! command -v ngrok >/dev/null 2>&1; then
  log "Installing ngrok..."
  command -v curl >/dev/null 2>&1 || die "curl missing (needed to install ngrok)"
  PKGS=(ngrok)
  resolve_sudo
  curl -sSL https://ngrok-agent.s3.amazonaws.com/ngrok.asc \
    | "${SUDO[@]}" tee /etc/apt/trusted.gpg.d/ngrok.asc >/dev/null
  echo "deb https://ngrok-agent.s3.amazonaws.com bookworm main" \
    | "${SUDO[@]}" tee /etc/apt/sources.list.d/ngrok.list >/dev/null
  run_apt_update
  run_apt_install
fi

cloudflared_asset() {
  case "$(uname -m)" in
    x86_64|amd64) printf '%s\n' "cloudflared-linux-amd64" ;;
    aarch64|arm64) printf '%s\n' "cloudflared-linux-arm64" ;;
    armv7l|armhf) printf '%s\n' "cloudflared-linux-arm" ;;
    i386|i686) printf '%s\n' "cloudflared-linux-386" ;;
    *) die "unsupported architecture for cloudflared: $(uname -m)" ;;
  esac
}

if ! command -v cloudflared >/dev/null 2>&1; then
  log "Installing cloudflared..."
  command -v curl >/dev/null 2>&1 || die "curl missing (needed to install cloudflared)"
  resolve_sudo
  cloudflared_tmp="$(mktemp)"
  curl -fL -o "${cloudflared_tmp}" \
    "https://github.com/cloudflare/cloudflared/releases/latest/download/$(cloudflared_asset)"
  "${SUDO[@]}" install -m 0755 "${cloudflared_tmp}" /usr/local/bin/cloudflared
  rm -f "${cloudflared_tmp}"
  /usr/local/bin/cloudflared --version
fi

command -v node >/dev/null 2>&1 || die "node missing"
command -v npm >/dev/null 2>&1 || die "npm missing"
command -v hipconfig >/dev/null 2>&1 || die "hipconfig missing (install ROCm)"
command -v amd-smi >/dev/null 2>&1 || die "amd-smi missing"
command -v ngrok >/dev/null 2>&1 || die "ngrok missing"
command -v cloudflared >/dev/null 2>&1 || die "cloudflared missing"
log "deps OK"
