#!/bin/bash
set -euo pipefail
scripts_dir="$(cd "$(dirname "$0")" && pwd)"
app="$("$scripts_dir/verified-app.sh")"
exec "$app/Contents/Helpers/BetterDisplayBroLauncher"
