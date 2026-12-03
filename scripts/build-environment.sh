# Sourced by the build and verification entry points under bash.
# Every invocation owns its scratch directory. Only requested products survive.
build_scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/BetterDisplayBro.XXXXXXXX")"
trap 'rm -rf -- "$build_scratch"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
export TMPDIR="$build_scratch/tmp/"
mkdir -p "$TMPDIR"
export CLANG_MODULE_CACHE_PATH="$build_scratch/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
swift_paths=(--scratch-path "$build_scratch/swiftpm" --cache-path "$build_scratch/cache"
             --config-path "$build_scratch/config" --security-path "$build_scratch/security"
             --disable-sandbox)

source "$project_dir/scripts/select-toolchain.sh"
