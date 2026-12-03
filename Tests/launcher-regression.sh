#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
fixture="$(mktemp -d "${TMPDIR:-/private/tmp}/BDB-launch-tests.XXXXXXXX")"
trap 'rm -rf -- "$fixture"' EXIT
scripts="$fixture/project with spaces/scripts"
mkdir -p "$scripts"
cp "$project_dir/scripts/"{launch-app,betterdisplaybro,verified-app}.sh "$scripts/"
export BETTERDISPLAYBRO_OUTPUT_DIR="$fixture/products with spaces"
template="$fixture/pristine/BetterDisplayBro.app"
mkdir -p "$template/Contents/"{Helpers,MacOS,Resources}
cp "$project_dir/Resources/Info.plist" "$template/Contents/"
cat > "$fixture/probe.c" <<'PROBE'
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    const char *slash = strrchr(argv[0], '/');
    printf("%s", slash ? slash + 1 : argv[0]);
    for (int i = 1; i < argc; i++) printf(" [%s]", argv[i]);
    puts("");
    return 0;
}
PROBE
/usr/bin/xcrun clang "$fixture/probe.c" -o "$template/Contents/MacOS/BetterDisplayBro"
cp "$template/Contents/MacOS/BetterDisplayBro" "$template/Contents/Helpers/BetterDisplayBroLauncher"
printf 'expected\n' > "$template/Contents/Resources/BuildReceipt.sha256"
/usr/bin/codesign --force --sign - "$template/Contents/Helpers/BetterDisplayBroLauncher" >/dev/null 2>&1
/usr/bin/codesign --force --sign - "$template" >/dev/null 2>&1
export BDB_TEST_TEMPLATE="$template" BDB_TEST_BUILDS="$fixture/builds"
cat > "$scripts/build-receipt.sh" <<'SCRIPT'
#!/bin/bash
[[ "$1" == release ]] && echo expected
SCRIPT
cat > "$scripts/build-app.sh" <<'SCRIPT'
#!/bin/bash
set -eu
[[ "$1" == release ]]
echo build >> "$BDB_TEST_BUILDS"
echo "Compiler output must stay out of CLI stdout."
[[ "${BDB_TEST_FAIL:-0}" == 0 ]] || exit 1
mkdir -p "$BETTERDISPLAYBRO_OUTPUT_DIR"
app="$BETTERDISPLAYBRO_OUTPUT_DIR/BetterDisplayBro.app"
rm -rf -- "$app"
/usr/bin/ditto "$BDB_TEST_TEMPLATE" "$app"
if [[ "${BDB_TEST_DAMAGE:-0}" == 1 ]]; then echo invalid > "$app/Contents/Resources/BuildReceipt.sha256"; fi
SCRIPT
chmod +x "$scripts/"*.sh
cli="$scripts/betterdisplaybro.sh"
launcher="$scripts/launch-app.sh"
app="$BETTERDISPLAYBRO_OUTPUT_DIR/BetterDisplayBro.app"
"$cli" --help >/dev/null
if "$cli" invalid >/dev/null 2>&1 || [[ -e "$BDB_TEST_BUILDS" ]]; then exit 1; fi
[[ "$("$cli" summary)" == 'BetterDisplayBro [--diagnose-summary]' ]]
[[ "$("$cli" list)" == 'BetterDisplayBro [--diagnose]' ]]
[[ "$("$launcher")" == BetterDisplayBroLauncher ]]
for command in 'displaycraft://refresh' 'betterdisplaybro://mode?display=main&id=100'; do
  [[ "$("$cli" "$command")" == "BetterDisplayBroLauncher [$command]" ]]
done
[[ "$(wc -l < "$BDB_TEST_BUILDS")" -eq 1 ]]
# Validly signed, but built from different inputs.
echo old > "$app/Contents/Resources/BuildReceipt.sha256"
/usr/bin/codesign --force --sign - "$app" >/dev/null 2>&1
[[ "$("$launcher")" == BetterDisplayBroLauncher ]]
[[ "$(wc -l < "$BDB_TEST_BUILDS")" -eq 2 ]]
# The receipt matches, but a sealed resource has changed.
echo damage >> "$app/Contents/Resources/BuildReceipt.sha256"
printf 'expected\n\n' > "$app/Contents/Resources/BuildReceipt.sha256"
[[ "$("$cli" summary)" == 'BetterDisplayBro [--diagnose-summary]' ]]
[[ "$(wc -l < "$BDB_TEST_BUILDS")" -eq 3 ]]
echo stale > "$app/Contents/Resources/BuildReceipt.sha256"
if BDB_TEST_FAIL=1 "$cli" 'betterdisplaybro://refresh' > "$fixture/out" 2>/dev/null || [[ -s "$fixture/out" ]]; then exit 1; fi
if BDB_TEST_DAMAGE=1 "$launcher" > "$fixture/out" 2>/dev/null || [[ -s "$fixture/out" ]]; then exit 1; fi
echo "Verified launcher and CLI regression checks passed."
