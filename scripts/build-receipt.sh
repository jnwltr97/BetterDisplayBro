#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
source "$project_dir/scripts/select-toolchain.sh"
export LC_ALL=C
configuration="${1:?Missing build configuration}"

{
  printf '%s\n' "$configuration" "${SDKROOT:-}" "${MACOSX_DEPLOYMENT_TARGET:-}" "${TOOLCHAINS:-}" "${SWIFT_EXEC:-}"
  /usr/bin/uname -m
  /usr/bin/sw_vers -buildVersion
  /usr/bin/xcrun --find swiftc
  /usr/bin/xcrun swiftc --version
  /usr/bin/xcrun --sdk macosx --show-sdk-build-version
  inputs=(Package.swift LICENSE Resources/Info.plist scripts/build-app.sh scripts/build-environment.sh scripts/build-receipt.sh scripts/select-toolchain.sh)
  for optional in Package.resolved Resources/BetterDisplayBro.icns; do
    if [[ -f "$optional" ]]; then inputs+=("$optional"); fi
  done
  /usr/bin/shasum -a 256 "${inputs[@]}"
  /usr/bin/find -L Sources -type f ! -name .DS_Store ! -name '._*' -print0 |
    /usr/bin/sort -z | /usr/bin/xargs -0 /usr/bin/shasum -a 256
} | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}'
