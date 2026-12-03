#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
source "$project_dir/scripts/build-environment.sh"
for script in scripts/*.sh; do bash -n "$script"; done
/bin/zsh -n 'Launch BetterDisplayBro.command'
/usr/bin/plutil -lint Resources/Info.plist
"$project_dir/Tests/launcher-regression.sh"
xcrun swift test "${swift_paths[@]}"
binary_dir="$(xcrun swift build --show-bin-path "${swift_paths[@]}")"
"$binary_dir/BetterDisplayBro" --self-test
