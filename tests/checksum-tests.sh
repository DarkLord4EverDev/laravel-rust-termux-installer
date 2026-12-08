#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/laravel-cli.sh
source "$SCRIPT_DIR/../lib/laravel-cli.sh"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

archive="$tmp_dir/sample.tar.xz"
checksum="$tmp_dir/sample.tar.xz.sha256"
output="$tmp_dir/output"

printf 'Laravel CLI checksum test payload\n' > "$archive"
actual="$(sha256sum "$archive" | awk '{print $1}')"

printf '%s  sample.tar.xz\n' "$actual" > "$checksum"
verify_laravel_cli_checksum "$archive" "$checksum" "sample.tar.xz"
printf 'PASS: valid checksum\n'

printf '%s  sample.tar.xz\n' "${actual^^}" > "$checksum"
verify_laravel_cli_checksum "$archive" "$checksum" "sample.tar.xz"
printf 'PASS: uppercase checksum\n'

assert_rejected() {
    local description="$1"
    local expected="$2"

    if verify_laravel_cli_checksum "$archive" "$checksum" "sample.tar.xz" >"$output" 2>&1; then
        printf 'FAIL: %s was accepted\n' "$description" >&2
        exit 1
    fi

    if ! grep -Fq "$expected" "$output"; then
        printf 'FAIL: unexpected rejection for %s\n' "$description" >&2
        cat "$output" >&2
        exit 1
    fi

    printf 'PASS: %s rejected\n' "$description"
}

rm -f "$checksum"
assert_rejected "missing checksum" "Checksum file is missing"

printf 'not-a-checksum\n' > "$checksum"
assert_rejected "malformed checksum" "Checksum file is empty or invalid"

printf '%064d  sample.tar.xz\n' 0 > "$checksum"
assert_rejected "mismatched checksum" "SHA-256 checksum mismatch"

printf '\nAll Laravel CLI checksum tests passed.\n'
