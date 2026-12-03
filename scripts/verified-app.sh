#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$project_dir"
output_dir="${BETTERDISPLAYBRO_OUTPUT_DIR:-$project_dir/build}"
app="$output_dir/BetterDisplayBro.app"

verified_release() {
  local expected receipt="$app/Contents/Resources/BuildReceipt.sha256"
  [[ -x "$app/Contents/MacOS/BetterDisplayBro" && -x "$app/Contents/Helpers/BetterDisplayBroLauncher" &&
      -f "$receipt" && ! -L "$receipt" ]] || return 1
  expected="$("$project_dir/scripts/build-receipt.sh" release)" || return 1
  [[ -n "$expected" && "$(< "$receipt")" == "$expected" ]] || return 1
  /usr/bin/codesign --verify --deep --strict -R='identifier "local.jordan.BetterDisplayBro"' "$app"
}

if ! verified_release; then
  "$project_dir/scripts/build-app.sh" release >&2
  if ! verified_release; then
    echo "The rebuilt app failed source receipt or signature verification." >&2
    exit 1
  fi
fi
(cd "$app" && pwd -P)
