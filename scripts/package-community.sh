#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_dir"
./scripts/verify.sh
./scripts/build-app.sh release
output_dir="${BETTERDISPLAYBRO_OUTPUT_DIR:-$project_dir/build}"
app_dir="$output_dir/BetterDisplayBro.app"
/usr/bin/codesign --verify --deep --strict "$app_dir"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
architecture="$(uname -m)"
destination="$output_dir/community"
mkdir -p "$destination"
staging="$(mktemp -d "${TMPDIR:-/private/tmp}/BetterDisplayBro-community.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
mkdir "$staging/BetterDisplayBro"
for item in Package.swift LICENSE README.md CONTRIBUTING.md AUTOMATION.md HIDPI.md NATIVE_SCALING.md FEATURE_PARITY.md AUDIT.md 'Launch BetterDisplayBro.command' Sources Tests scripts .gitignore; do
  cp -R "$project_dir/$item" "$staging/BetterDisplayBro/$item"
done
mkdir "$staging/BetterDisplayBro/Resources"
cp "$project_dir/Resources/Info.plist" "$project_dir/Resources/BetterDisplayBro.icns" "$staging/BetterDisplayBro/Resources/"
# The source root is selected explicitly. No parent/reference application,
# compiled caches, signing identities, local scenes, hardware data, or local
# preview screenshots are copied. Only required app resources accompany source.
COPYFILE_DISABLE=1 /usr/bin/tar --exclude='.DS_Store' --exclude='._*' -czf "$destination/BetterDisplayBro-$version-source.tar.gz" -C "$staging" BetterDisplayBro
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$destination/BetterDisplayBro-$version-$architecture.zip"
cd "$destination"
/usr/bin/shasum -a 256 "BetterDisplayBro-$version-source.tar.gz" "BetterDisplayBro-$version-$architecture.zip" > SHA256SUMS
echo "Community archives: $destination"
cat SHA256SUMS
