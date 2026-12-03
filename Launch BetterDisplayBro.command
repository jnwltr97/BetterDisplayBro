#!/bin/zsh
set -euo pipefail
betterdisplaybro_project="$(cd "$(dirname "$0")" && pwd)"
exec "$betterdisplaybro_project/scripts/launch-app.sh"
