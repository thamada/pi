#!/usr/bin/env bash
# Sci-fi neon "next step" banner.
# Usage: next-step-banner.sh <TITLE> <STATUS> <NEXT_CMD>
# Respects NO_COLOR and non-TTY (plain text fallback).
set -euo pipefail

TITLE="${1:-COMPLETE}"
STATUS="${2:-Ready.}"
NEXT_CMD="${3:-make run}"

use_color=0
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  use_color=1
fi

if [[ "${use_color}" -eq 1 ]]; then
  C_CYAN=$'\033[1;96m'
  C_MAGENTA=$'\033[1;95m'
  C_GREEN=$'\033[1;92m'
  C_YELLOW=$'\033[1;93m'
  C_DIM=$'\033[2;36m'
  C_RESET=$'\033[0m'
else
  C_CYAN="" C_MAGENTA="" C_GREEN="" C_YELLOW="" C_DIM="" C_RESET=""
fi

# Visible (color-stripped) row bodies; pad to a shared inner width.
title_plain="  * ${TITLE} *"
status_plain="  ${STATUS}"
label_plain="  Next step"
cmd_plain="     >>>  ${NEXT_CMD}  <<<"

inner=54
for line in "${title_plain}" "${status_plain}" "${label_plain}" "${cmd_plain}"; do
  if ((${#line} > inner)); then
    inner=${#line}
  fi
done

pad() {
  local plain="$1"
  local padn=$((inner - ${#plain}))
  ((padn < 0)) && padn=0
  printf '%*s' "${padn}" ""
}

border=""
for ((i = 0; i < inner; i++)); do
  border+="═"
done

printf '\n'
printf '%s╔%s╗%s\n' "${C_CYAN}" "${border}" "${C_RESET}"

printf '%s║%s  %s* %s *%s%s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_MAGENTA}" "${TITLE}" "${C_RESET}" \
  "$(pad "${title_plain}")" "${C_CYAN}" "${C_RESET}"

printf '%s║%s  %s%s%s%s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_DIM}" "${STATUS}" "${C_RESET}" \
  "$(pad "${status_plain}")" "${C_CYAN}" "${C_RESET}"

printf '%s║%s%*s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${inner}" "" "${C_CYAN}" "${C_RESET}"

printf '%s║%s  %sNext step%s%s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_YELLOW}" "${C_RESET}" \
  "$(pad "${label_plain}")" "${C_CYAN}" "${C_RESET}"

printf '%s║%s     %s>>>  %s  <<<%s%s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_GREEN}" "${NEXT_CMD}" "${C_RESET}" \
  "$(pad "${cmd_plain}")" "${C_CYAN}" "${C_RESET}"

printf '%s╚%s╝%s\n' "${C_CYAN}" "${border}" "${C_RESET}"
printf '\n'
