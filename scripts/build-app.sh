#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
source "$project_dir/scripts/build-environment.sh"
configuration="${1:-release}"
if [[ "$configuration" != "debug" && "$configuration" != "release" ]]; then
  echo "Usage: ./scripts/build-app.sh [debug|release]" >&2
  exit 2
fi

receipt="$("$project_dir/scripts/build-receipt.sh" "$configuration")"
binary_dir="$(xcrun swift build -c "$configuration" --show-bin-path "${swift_paths[@]}")"
app_dir="$build_scratch/BetterDisplayBro.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources" "$app_dir/Contents/Helpers"
xcrun swift build -c "$configuration" --product BetterDisplayBroScaling "${swift_paths[@]}"
xcrun swift build -c "$configuration" --product BetterDisplayBroLauncher "${swift_paths[@]}"
launcher="$app_dir/Contents/Helpers/BetterDisplayBroLauncher"
cp "$binary_dir/BetterDisplayBroLauncher" "$launcher"
codesign --force --sign - "$launcher"
helper="$app_dir/Contents/Helpers/BetterDisplayBroScaling"
cp "$binary_dir/BetterDisplayBroScaling" "$helper"
codesign --force --sign - "$helper"
/usr/bin/openssl dgst -sha256 -binary "$helper" > "$build_scratch/helper.sha256"
xcrun swift build -c "$configuration" --product BetterDisplayBro "${swift_paths[@]}" \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __bdb_helper -Xlinker "$build_scratch/helper.sha256"
cp "$binary_dir/BetterDisplayBro" "$app_dir/Contents/MacOS/BetterDisplayBro"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/LICENSE" "$app_dir/Contents/Resources/LICENSE"
if [[ -f "$project_dir/Resources/BetterDisplayBro.icns" ]]; then
  cp "$project_dir/Resources/BetterDisplayBro.icns" "$app_dir/Contents/Resources/BetterDisplayBro.icns"
fi
if [[ "$receipt" != "$("$project_dir/scripts/build-receipt.sh" "$configuration")" ]]; then
  echo "Build inputs changed during compilation. Run the build again." >&2
  exit 1
fi
printf '%s\n' "$receipt" > "$app_dir/Contents/Resources/BuildReceipt.sha256"
codesign --force --sign - "$app_dir"
codesign --verify --deep --strict "$app_dir"
output_dir="${BETTERDISPLAYBRO_OUTPUT_DIR:-$project_dir/build}"
mkdir -p "$output_dir"
# Stage on the destination volume. Readers always see one complete version.
publish_dir="$(mktemp -d "$output_dir/.BetterDisplayBro.XXXXXXXX")"
trap 'rm -rf -- "$build_scratch" "$publish_dir"' EXIT
staged_app="$publish_dir/BetterDisplayBro.app"
/usr/bin/ditto "$app_dir" "$staged_app"
codesign --verify --deep --strict "$staged_app"
xcrun swift - "$staged_app" "$output_dir/BetterDisplayBro.app" <<'SWIFT'
import Darwin
let source = CommandLine.arguments[1], destination = CommandLine.arguments[2]
if renamex_np(source, destination, UInt32(RENAME_EXCL)) != 0 {
    guard errno == EEXIST, renamex_np(source, destination, UInt32(RENAME_SWAP)) == 0 else {
        perror("Publish BetterDisplayBro.app")
        exit(1)
    }
}
SWIFT
echo "Built: $output_dir/BetterDisplayBro.app"
