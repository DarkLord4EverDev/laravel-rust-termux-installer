#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REAL_HOME="$HOME"
REAL_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"

# shellcheck disable=SC2329 # fail is invoked throughout this script
fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

# Discover a real glibc node before overriding HOME (for resolution tests).
REAL_GLIBC_NODE=""
for candidate in \
    "$REAL_HOME/.laravel/node-glibc/bin/node" \
    "$REAL_HOME/.local/share/core-termux-data/node-glibc/bin/node" \
    "$REAL_PREFIX/bin/node-glibc"; do
    if [ -x "$candidate" ] &&
        [ "$(env -u LD_PRELOAD -u LD_LIBRARY_PATH "$candidate" -p 'process.platform' 2>/dev/null)" = "linux" ]; then
        REAL_GLIBC_NODE="$candidate"
        break
    fi
done

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

export HOME="$tmp_dir/home"
export PREFIX="$tmp_dir/usr"
export SCRIPT_DIR="$REPO_DIR"
mkdir -p "$HOME" "$PREFIX/bin"

# shellcheck disable=SC1091
source "$REPO_DIR/lib/laravel-cli.sh"

# --- wrapper generation -------------------------------------------------------
write_laravel_wrapper

generated="$HOME/.laravel/bin/laravel"
[ -x "$generated" ] || fail "generated laravel wrapper missing/not executable"
sh -n "$generated" || fail "generated wrapper fails sh syntax check"
bash -n "$generated" || fail "generated wrapper fails bash syntax check"
printf 'PASS: generated wrapper syntax\n'

[ -f "$HOME/.laravel/lib/precheck-native.js" ] ||
    fail "precheck-native.js was not copied into ~/.laravel/lib"
printf 'PASS: precheck script installed alongside wrapper\n'

grep -Fq 'core-termux-data/node-glibc/bin/node' "$generated" ||
    fail "generated wrapper lacks core-termux runtime candidate"
grep -Fq '.laravel/lib/precheck-native.js' "$generated" ||
    fail "generated wrapper does not invoke the precheck script"
# shellcheck disable=SC2016 # literal wrapper text is intentional
grep -Fq '#!${NODE_GLIBC_BIN}' "$generated" ||
    fail "generated wrapper does not set vp shebang from selected runtime"
printf 'PASS: generated wrapper runtime detection + precheck wiring\n'

# --- foreign wrapper ownership -------------------------------------------------
# Absent wrapper counts as owned (installer may create it).
[ ! -e "$PREFIX/bin/node-glibc" ] || fail "test setup: unexpected wrapper"
node_glibc_wrapper_owned || fail "absent wrapper should be treated as owned"
printf 'PASS: absent shared wrapper is owned\n'

# Foreign (core-termux-style) wrapper must NOT be treated as owned.
cat >"$PREFIX/bin/node-glibc" <<'EOF'
#!/data/data/com.termux/files/usr/bin/bash
exec "$HOME/.local/share/core-termux-data/node-glibc/bin/node" "$@"
EOF
chmod +x "$PREFIX/bin/node-glibc"
if node_glibc_wrapper_owned; then
    fail "foreign (core-termux) wrapper must not be treated as owned"
fi
printf 'PASS: foreign wrapper detected and left alone\n'

# Our wrapper (references the private runtime dir) counts as owned.
cat >"$PREFIX/bin/node-glibc" <<EOF
#!/data/data/com.termux/files/usr/bin/sh
exec "$NODE_GLIBC_DIR/bin/node" "\$@"
EOF
chmod +x "$PREFIX/bin/node-glibc"
node_glibc_wrapper_owned || fail "own wrapper should be treated as owned"
printf 'PASS: own wrapper detected\n'
rm -f "$PREFIX/bin/node-glibc"

# --- runtime resolution ---------------------------------------------------------
if resolve_node_glibc_bin >/dev/null 2>&1; then
    fail "resolution should fail when no runtime exists"
fi
printf 'PASS: resolution fails cleanly with no runtime\n'

if [ -n "$REAL_GLIBC_NODE" ]; then
    # core-termux style location is discovered when private runtime absent
    core_bin_dir="$HOME/.local/share/core-termux-data/node-glibc/bin"
    mkdir -p "$core_bin_dir"
    ln -s "$REAL_GLIBC_NODE" "$core_bin_dir/node"
    resolved="$(resolve_node_glibc_bin)"
    case "$resolved" in
        *core-termux-data*) ;;
        *) fail "expected core-termux runtime, got: $resolved" ;;
    esac
    printf 'PASS: core-termux runtime discovered read-only\n'

    # private runtime takes precedence over core-termux
    mkdir -p "$NODE_GLIBC_DIR/bin"
    ln -s "$REAL_GLIBC_NODE" "$NODE_GLIBC_DIR/bin/node"
    resolved="$(resolve_node_glibc_bin)"
    case "$resolved" in
        "$NODE_GLIBC_DIR"*) ;;
        *) fail "expected private runtime first, got: $resolved" ;;
    esac
    printf 'PASS: private runtime preferred over core-termux\n'
else
    printf 'SKIP: no real glibc node available for resolution tests\n'
fi

printf '\nAll wrapper tests passed.\n'
