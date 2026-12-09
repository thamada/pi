#!/usr/bin/env bash
# Install build deps via apt when cmake / ngrok are missing.
# Shows a spinner until apt reaches unpack/configure output.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT_DIR}/scripts/lib.sh"

PKGS=(cmake build-essential nodejs npm pkg-config)

spinner_pid=""
use_spinner=0
[[ -t 1 ]] && use_spinner=1

stop_spinner() {
  if [[ -n "${spinner_pid}" ]]; then
    kill "${spinner_pid}" 2>/dev/null || true
    wait "${spinner_pid}" 2>/dev/null || true
    spinner_pid=""
  fi
  if [[ "${use_spinner}" -eq 1 ]]; then
    printf '\r\033[K' >&2
  fi
}

start_spinner() {
  local msg="$1"
  stop_spinner
  if [[ "${use_spinner}" -eq 0 ]]; then
    printf '%s\n' "${msg}" >&2
    return 0
  fi
  (
    local frames=('|' '/' '-' '\\')
    local i=0
    while true; do
      printf '\r[%s] %s' "${frames[i]}" "${msg}" >&2
      i=$(( (i + 1) % ${#frames[@]} ))
      sleep 0.1
    done
  ) &
  spinner_pid=$!
}

trap stop_spinner EXIT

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

command -v node >/dev/null 2>&1 || die "node missing"
command -v npm >/dev/null 2>&1 || die "npm missing"
command -v hipconfig >/dev/null 2>&1 || die "hipconfig missing (install ROCm)"
command -v amd-smi >/dev/null 2>&1 || die "amd-smi missing"
command -v ngrok >/dev/null 2>&1 || die "ngrok missing"
log "deps OK"
