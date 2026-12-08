#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
usage() {
  cat <<'USAGE'
Usage: ./scripts/betterdisplaybro.sh [list|summary|help|betterdisplaybro://COMMAND?...]

  list     Print read-only display/mode/scene JSON.
  summary  Print read-only display/scene JSON without modes.
  URL      Deliver one command to the packaged app (starting it if necessary).

Examples (quote the complete URL):
  ./scripts/betterdisplaybro.sh 'betterdisplaybro://brightness?display=main&value=0.7'
  ./scripts/betterdisplaybro.sh 'betterdisplaybro://warmth?display=main&value=0.3'
  ./scripts/betterdisplaybro.sh 'betterdisplaybro://reset'
  ./scripts/betterdisplaybro.sh 'betterdisplaybro://revert'

Delivery does not confirm success. The app reports operation errors and preview
confirmation. See docs/AUTOMATION.md for targets, commands, and recovery.
USAGE
}
if [[ $# -ne 1 ]]; then usage >&2; exit 2; fi
case "$1" in
  help|--help|-h) usage; exit 0 ;;
  list) arguments=(--diagnose) ;;
  summary) arguments=(--diagnose-summary) ;;
  betterdisplaybro://*|displaycraft://*) arguments=("$1") ;;
  *) usage >&2; exit 2 ;;
esac
app_dir="$("$project_dir/scripts/verified-app.sh")"
case "$1" in
  list|summary) exec "$app_dir/Contents/MacOS/BetterDisplayBro" "${arguments[@]}" ;;
  *) exec "$app_dir/Contents/Helpers/BetterDisplayBroLauncher" "${arguments[@]}" ;;
esac
