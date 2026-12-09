#!/usr/bin/env bash
# Sci-fi neon banner shown when `make setup` finishes.
# Respects NO_COLOR and non-TTY (plain text fallback).
set -euo pipefail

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

# Inner width is 54 columns (matches the ═ run in the frame).
printf '\n'
printf '%s╔══════════════════════════════════════════════════════╗%s\n' "${C_CYAN}" "${C_RESET}"
printf '%s║%s  %s* SETUP COMPLETE *%s                                  %s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_MAGENTA}" "${C_RESET}" "${C_CYAN}" "${C_RESET}"
printf '%s║%s  %sAll systems online.%s                                 %s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_DIM}" "${C_RESET}" "${C_CYAN}" "${C_RESET}"
printf '%s║%s                                                      %s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_CYAN}" "${C_RESET}"
printf '%s║%s  %sNext step%s                                           %s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_YELLOW}" "${C_RESET}" "${C_CYAN}" "${C_RESET}"
printf '%s║%s     %s>>>  make run  <<<%s                               %s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_GREEN}" "${C_RESET}" "${C_CYAN}" "${C_RESET}"
printf '%s╚══════════════════════════════════════════════════════╝%s\n' "${C_CYAN}" "${C_RESET}"
printf '\n'
