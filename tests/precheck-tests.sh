#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PRECHECK="$SCRIPT_DIR/../lib/precheck-native.js"

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

# --- syntax check ------------------------------------------------------------
if ! command -v node >/dev/null 2>&1; then
    printf 'SKIP: node not available\n'
    exit 0
fi
node --check "$PRECHECK" || fail "precheck-native.js syntax"
printf 'PASS: precheck-native.js syntax\n'

# --- locate a glibc node (for platform=linux behaviour) ----------------------
GLIBC_NODE=""
for candidate in \
    "$HOME/.laravel/node-glibc/bin/node" \
    "$HOME/.local/share/core-termux-data/node-glibc/bin/node" \
    "${PREFIX:-}/bin/node-glibc"; do
    if [ -x "$candidate" ] &&
        [ "$(env -u LD_PRELOAD -u LD_LIBRARY_PATH "$candidate" -p 'process.platform' 2>/dev/null)" = "linux" ]; then
        GLIBC_NODE="$candidate"
        break
    fi
done
[ -n "$GLIBC_NODE" ] || {
    printf 'SKIP: no glibc node found; skipping platform tests\n'
    printf '\nAll precheck tests passed (partial).\n'
    exit 0
}

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

# Stub package manager: records its arguments, always succeeds.
stub_bin="$tmp_dir/bin"
mkdir -p "$stub_bin"
export PM_LOG="$tmp_dir/pm.log"
cat >"$stub_bin/npm" <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
printf '%s\n' "$*" >>"$PM_LOG"
exit 0
EOF
chmod +x "$stub_bin/npm"

# --- bionic node (platform=android) must be a no-op --------------------------
# Only applicable where the stock node reports "android" (Termux).
if [ "$(node -p 'process.platform' 2>/dev/null)" = "android" ]; then
    proj="$tmp_dir/proj-bionic"
    mkdir -p "$proj/node_modules/vite-plus" "$proj/node_modules/@voidzero-dev/vite-plus-android-arm64"
    printf '{"name":"vite-plus","version":"1.8.0"}\n' >"$proj/node_modules/vite-plus/package.json"
    printf '{"name":"@voidzero-dev/vite-plus-android-arm64","version":"1.8.0"}\n' \
        >"$proj/node_modules/@voidzero-dev/vite-plus-android-arm64/package.json"
    : >"$PM_LOG"
    (cd "$proj" && PATH="$stub_bin:$PATH" node "$PRECHECK") >/dev/null 2>&1 \
        || fail "bionic run exited non-zero"
    [ ! -s "$PM_LOG" ] || fail "bionic node should not install linux bindings"
    printf 'PASS: bionic node is a no-op\n'
    proj="$tmp_dir/proj-bionic"
else
    printf 'SKIP: bionic node unavailable on this platform\n'
    proj="$tmp_dir/proj"
fi

# --- glibc node installs missing linux variants in one invocation ------------
# (sequential --no-save installs would prune each other)
mkdir -p "$proj/node_modules/lightningcss" "$proj/node_modules/lightningcss-android-arm64"
printf '{"name":"lightningcss","version":"1.33.0"}\n' >"$proj/node_modules/lightningcss/package.json"
printf '{"name":"lightningcss-android-arm64","version":"1.33.0"}\n' \
    >"$proj/node_modules/lightningcss-android-arm64/package.json"
: >"$PM_LOG"
(cd "$proj" && PATH="$stub_bin:$PATH" "$GLIBC_NODE" "$PRECHECK") >/dev/null 2>&1 \
    || fail "glibc run exited non-zero"
grep -Fq "@voidzero-dev/vite-plus-linux-arm64-gnu@1.8.0" "$PM_LOG" \
    || fail "expected vite-plus linux-arm64-gnu@1.8.0, got: $(cat "$PM_LOG")"
grep -Fq "lightningcss-linux-arm64-gnu@1.33.0" "$PM_LOG" \
    || fail "expected lightningcss linux-arm64-gnu@1.33.0, got: $(cat "$PM_LOG")"
[ "$(wc -l <"$PM_LOG")" -eq 1 ] \
    || fail "expected a single package-manager invocation, got: $(cat "$PM_LOG")"
printf 'PASS: glibc node installs missing linux bindings in one invocation\n'

# --- glibc node skips when linux variants already present ---------------------
mkdir -p "$proj/node_modules/@voidzero-dev/vite-plus-linux-arm64-gnu"
printf '{"name":"@voidzero-dev/vite-plus-linux-arm64-gnu","version":"1.8.0"}\n' \
    >"$proj/node_modules/@voidzero-dev/vite-plus-linux-arm64-gnu/package.json"
mkdir -p "$proj/node_modules/lightningcss-linux-arm64-gnu"
printf '{"name":"lightningcss-linux-arm64-gnu","version":"1.33.0"}\n' \
    >"$proj/node_modules/lightningcss-linux-arm64-gnu/package.json"
: >"$PM_LOG"
(cd "$proj" && PATH="$stub_bin:$PATH" "$GLIBC_NODE" "$PRECHECK") >/dev/null 2>&1 \
    || fail "glibc run (already present) exited non-zero"
[ ! -s "$PM_LOG" ] || fail "should not reinstall present linux variant"
printf 'PASS: present linux variant is skipped\n'

# --- empty project is a no-op -------------------------------------------------
empty="$tmp_dir/proj-empty"
mkdir -p "$empty"
: >"$PM_LOG"
(cd "$empty" && PATH="$stub_bin:$PATH" "$GLIBC_NODE" "$PRECHECK") >/dev/null 2>&1 \
    || fail "empty project run exited non-zero"
[ ! -s "$PM_LOG" ] || fail "empty project should not invoke package manager"
printf 'PASS: empty project is a no-op\n'

printf '\nAll precheck tests passed.\n'
