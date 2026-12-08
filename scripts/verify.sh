#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
source "$project_dir/scripts/build-environment.sh"
for script in scripts/*.sh; do bash -n "$script"; done
/bin/zsh -n 'Launch BetterDisplayBro.command'
/usr/bin/plutil -lint Resources/Info.plist
plist_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
source_version="$(sed -n 's/.*public static let fallback = "\(.*\)"/\1/p' Sources/BetterDisplayBroCore/AppVersion.swift)"
if [[ -z "$source_version" || "$plist_version" != "$source_version" ]]; then
  echo "Resources/Info.plist version ($plist_version) does not match AppVersion.fallback ($source_version)." >&2
  exit 1
fi
"$project_dir/Tests/launcher-regression.sh"
xcrun swift test "${swift_paths[@]}"
binary_dir="$(xcrun swift build --show-bin-path "${swift_paths[@]}")"
"$binary_dir/BetterDisplayBro" --self-test
