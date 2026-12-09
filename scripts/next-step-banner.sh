#!/usr/bin/env bash
# Sci-fi neon "next step" banner.
# Usage: next-step-banner.sh <TITLE> <STATUS> <NEXT_CMD>
# Locale: settings.local.json, then settings.json (same order as make help).
# Respects NO_COLOR and non-TTY (plain text fallback).
set -euo pipefail

TITLE="${1:-COMPLETE}"
STATUS="${2:-Ready.}"
NEXT_CMD="${3:-make run}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SETTINGS_LOCAL_JSON="${SETTINGS_LOCAL_JSON:-${ROOT_DIR}/config/settings.local.json}"
SETTINGS_JSON="${SETTINGS_JSON:-${ROOT_DIR}/config/settings.json}"

LOCALE="en"
for candidate in "${SETTINGS_LOCAL_JSON}" "${SETTINGS_JSON}"; do
  if [[ -f "${candidate}" ]]; then
    LOCALE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("locale","en"))' "${candidate}" 2>/dev/null || echo en)"
    break
  fi
done

# Callers pass English copy. Japanese display language rewrites known lines.
tr_text() {
  local key="$1"
  local id
  if [[ "${LOCALE}" != "ja" ]]; then
    printf '%s' "${key}"
    return
  fi
  if [[ "${key}" == "Weights not downloaded ("* ]]; then
    id="${key#Weights not downloaded (}"
    id="${id%).}"
    printf '重みは未ダウンロードです（%s）。' "${id}"
    return
  fi
  if [[ "${key}" == "Selected "* ]]; then
    id="${key#Selected }"
    id="${id%.}"
    printf '%s を選択しました。' "${id}"
    return
  fi
  case "${key}" in
    "SETUP COMPLETE") printf '%s' "セットアップ完了" ;;
    "All systems online.") printf '%s' "すべての準備が完了しました。" ;;
    "BUILD COMPLETE") printf '%s' "ビルド完了" ;;
    "llama-server binary ready.") printf '%s' "llama-server のバイナリを用意しました。" ;;
    "MODEL READY") printf '%s' "モデル準備完了" ;;
    "Server running — reload weights.") printf '%s' "サーバ稼働中です。重みを再読込してください。" ;;
    "Weights available locally.") printf '%s' "重みはローカルにあります。" ;;
    "MODEL SELECTED") printf '%s' "モデルを選択しました" ;;
    "SETTINGS SAVED") printf '%s' "設定を保存しました" ;;
    "Server running — restart to apply runtime changes.") printf '%s' "サーバ稼働中です。再起動して設定を反映してください。" ;;
    "Local overrides committed.") printf '%s' "ローカル設定を反映しました。" ;;
    "CLEAN COMPLETE") printf '%s' "クリーン完了" ;;
    "Build artifacts removed (models kept).") printf '%s' "ビルド成果物を削除しました（モデルは保持）。" ;;
    "DISTCLEAN COMPLETE") printf '%s' "完全クリーン完了" ;;
    "Full local reset finished.") printf '%s' "ローカル状態を完全にリセットしました。" ;;
    "Next step") printf '%s' "次の手順" ;;
    *) printf '%s' "${key}" ;;
  esac
}

TITLE="$(tr_text "${TITLE}")"
STATUS="$(tr_text "${STATUS}")"
NEXT_LABEL="$(tr_text "Next step")"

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

# Visible (color-stripped) row bodies; pad by terminal columns (CJK = 2).
title_plain="  * ${TITLE} *"
status_plain="  ${STATUS}"
label_plain="  ${NEXT_LABEL}"
cmd_plain="     >>>  ${NEXT_CMD}  <<<"

cols() {
  python3 -c 'import sys,unicodedata
s=sys.argv[1]
w=0
for ch in s:
    if unicodedata.east_asian_width(ch) in {"F","W"}: w+=2
    elif unicodedata.category(ch) in {"Mn","Me","Cf"}: continue
    else: w+=1
print(w)' "$1"
}

inner=54
for line in "${title_plain}" "${status_plain}" "${label_plain}" "${cmd_plain}"; do
  width="$(cols "${line}")"
  if ((width > inner)); then
    inner=${width}
  fi
done

pad() {
  local plain="$1"
  local padn=$((inner - $(cols "${plain}")))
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

printf '%s║%s  %s%s%s%s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_YELLOW}" "${NEXT_LABEL}" "${C_RESET}" \
  "$(pad "${label_plain}")" "${C_CYAN}" "${C_RESET}"

printf '%s║%s     %s>>>  %s  <<<%s%s%s║%s\n' \
  "${C_CYAN}" "${C_RESET}" "${C_GREEN}" "${NEXT_CMD}" "${C_RESET}" \
  "$(pad "${cmd_plain}")" "${C_CYAN}" "${C_RESET}"

printf '%s╚%s╝%s\n' "${C_CYAN}" "${border}" "${C_RESET}"
printf '\n'
