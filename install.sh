#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
[ -n "$SCRIPT_DIR" ] || { printf 'Error: could not locate installer directory.\n' >&2; exit 1; }

# shellcheck source=lib/laravel-cli.sh
source "$SCRIPT_DIR/lib/laravel-cli.sh"

verify_termux_env

info "[1/4] Installing Termux Rust toolchain, build tools, and glibc runtime..."
pkg update -y
pkg install -y glibc-repo
pkg update -y
pkg install -y rust nodejs git clang pkg-config openssl sqlite curl tar xz-utils glibc gcc-libs-glibc patchelf

RUST_VER="$(rustc --version | awk '{print $2}')"
printf '    Detected rustc %s\n' "$RUST_VER"

info "[2/4] Verifying stock glibc runtime..."
verify_glibc_runtime

info "[3/4] Installing Linux ARM64 Node.js runtime for Vite+..."
install_or_update_node_glibc "${FORCE_INSTALL:-0}"

info "[4/4] Installing and patching official Laravel CLI..."
install_or_update_laravel_cli "${FORCE_INSTALL:-0}"

printf '\n✔ Installation steps completed.\n'
printf '  Try the official Laravel Rust workflow:\n'
printf '    laravel new my-app --rust\n'
printf '    cd my-app\n'
printf '    laravel migrate\n'
printf '\nVite+ Termux compatibility is configured automatically when a generated project includes Vite+.\n'
printf '  The installer configures Linux ARM64 GNU bindings and validates the Vite+ launcher.\n'
