#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)"
[ -n "$SCRIPT_DIR" ] || { printf 'Error: could not locate installer directory.\n' >&2; exit 1; }

# shellcheck source=lib/laravel-cli.sh
source "$SCRIPT_DIR/lib/laravel-cli.sh"

verify_termux_env

info "[1/4] Upgrading Termux packages..."
pkg update -y
pkg upgrade -y

info "[2/4] Verifying glibc runtime..."
verify_glibc_runtime

info "[3/4] Checking node-glibc runtime..."
install_or_update_node_glibc "${FORCE_INSTALL:-0}"

info "[4/4] Checking for Laravel CLI updates..."
install_or_update_laravel_cli "${FORCE_INSTALL:-0}"

printf '\n✔ Upgrade checks completed.\n'
command -v rustc >/dev/null 2>&1 && printf '  rustc:      %s\n' "$(rustc --version)"
command -v node-glibc >/dev/null 2>&1 && printf '  node-glibc: %s\n' "$(node-glibc -v)"
command -v laravel >/dev/null 2>&1 && printf '  laravel:    %s\n' "$(laravel --version)"
