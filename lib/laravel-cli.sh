#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

FALLBACK_CLI_VERSION="0.5.2"
FALLBACK_NODE_VERSION="v22.14.0"
CLI_REPO="laravel/cli-releases"
TARGET_TRIPLE="aarch64-unknown-linux-gnu"

LARAVEL_HOME="$HOME/.laravel"
BIN_DIR="$LARAVEL_HOME/bin"
LIB_DIR="$LARAVEL_HOME/lib"
NODE_GLIBC_DIR="$LARAVEL_HOME/node-glibc"
# core-termux installs its glibc Node here; reused read-only when present.
CORE_NODE_GLIBC_BIN="$HOME/.local/share/core-termux-data/node-glibc/bin/node"
# Selected glibc Node binary (set by install_or_update_node_glibc).
NODE_GLIBC_BIN=""

fail() {
    printf '\n✘ Error: %s\n' "$*" >&2
    exit 1
}

info() {
    printf '==> %s\n' "$*"
}

verify_termux_env() {
    [ -n "${PREFIX:-}" ] || fail "Termux was not detected. Run this inside Termux on Android."
    case "$PREFIX" in
        /data/data/com.termux/files/usr|/data/user/0/com.termux/files/usr) ;;
        *) fail "Unexpected Termux prefix: $PREFIX" ;;
    esac

    command -v pkg >/dev/null 2>&1 || fail "Termux 'pkg' command is unavailable."

    local arch
    arch="$(uname -m)"
    case "$arch" in
        aarch64|arm64) ;;
        *) fail "Unsupported architecture '$arch'. Only aarch64 (ARM64) is supported." ;;
    esac
}

verify_glibc_runtime() {
    local glibc_lib="$PREFIX/glibc/lib"
    [ -f "$glibc_lib/ld-linux-aarch64.so.1" ] || fail "Dynamic linker $glibc_lib/ld-linux-aarch64.so.1 not found."
    [ -f "$glibc_lib/libc.so.6" ] || fail "Runtime library $glibc_lib/libc.so.6 not found."
}

# A candidate is usable when it runs and reports platform "linux" (glibc Node).
node_glibc_is_valid() {
    local candidate="$1"
    [ -x "$candidate" ] || return 1
    [ "$(env -u LD_PRELOAD -u LD_LIBRARY_PATH "$candidate" -p 'process.platform' 2>/dev/null)" = "linux" ]
}

# Print the first usable glibc Node, preferring this installer's private
# runtime, then core-termux's, then the shared $PREFIX/bin/node-glibc wrapper.
# Existing runtimes are only ever executed, never modified.
resolve_node_glibc_bin() {
    local candidate
    for candidate in "$NODE_GLIBC_DIR/bin/node" "$CORE_NODE_GLIBC_BIN" "$PREFIX/bin/node-glibc"; do
        if node_glibc_is_valid "$candidate"; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

# True when $PREFIX/bin/node-glibc is absent or already managed by this
# installer. A foreign wrapper (e.g. core-termux's) is left untouched.
node_glibc_wrapper_owned() {
    local wrapper_path="$PREFIX/bin/node-glibc"
    [ -e "$wrapper_path" ] || return 0
    grep -q "$NODE_GLIBC_DIR" "$wrapper_path" 2>/dev/null
}

verify_node_checksum() {
    local node_ver="$1"
    local node_archive="$2"
    local tmp_dir="$3"
    local manifest="$tmp_dir/SHASUMS256.txt"
    local expected actual

    info "Verifying Node.js archive checksum..."

    curl -fsSL \
        "https://nodejs.org/dist/${node_ver}/SHASUMS256.txt" \
        -o "$manifest" ||
        fail "Could not download Node.js checksum manifest for ${node_ver}."

    expected="$(awk -v file="$node_archive" '$2 == file { print $1; exit }' "$manifest")"
    [ -n "$expected" ] ||
        fail "Checksum entry for ${node_archive} was not found."

    actual="$(sha256sum "$tmp_dir/$node_archive" | awk '{print $1}')"
    [ "$expected" = "$actual" ] ||
        fail "Node.js archive checksum verification failed."

    info "Node.js archive checksum verified."
}

verify_laravel_cli_checksum() {
    local archive_file="$1"
    local checksum_file="$2"
    local archive_name="$3"
    local expected_sum actual_sum

    [ -f "$archive_file" ] || {
        printf 'Archive file is missing.\n' >&2
        return 1
    }

    [ -f "$checksum_file" ] || {
        printf 'Checksum file is missing.\n' >&2
        return 1
    }

    expected_sum="$(awk 'NF {print $1; exit}' "$checksum_file")"

    [[ "$expected_sum" =~ ^[[:xdigit:]]{64}$ ]] || {
        printf 'Checksum file is empty or invalid.\n' >&2
        return 1
    }

    expected_sum="${expected_sum,,}"
    actual_sum="$(sha256sum "$archive_file" | awk '{print $1}')" || return 1

    [ "$expected_sum" = "$actual_sum" ] || {
        printf 'SHA-256 checksum mismatch for %s.\n' "$archive_name" >&2
        return 1
    }

    return 0
}

resolve_latest_node_lts() {
    if [ -n "${NODE_GLIBC_VERSION:-}" ]; then
        printf 'v%s' "${NODE_GLIBC_VERSION#v}"
        return 0
    fi

    local node_host="https://nodejs.org"
    local index_path="dist/index.json"
    local latest_lts
    latest_lts="$(curl -fsSL "${node_host}/${index_path}" 2>/dev/null \
        | grep -oE '"version":"v[0-9]+\.[0-9]+\.[0-9]+"[^}]*"lts":"[^"]+"' \
        | head -n 1 \
        | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' || true)"

    if [ -n "$latest_lts" ]; then
        printf '%s' "$latest_lts"
    else
        printf '    Warning: Could not query Node.js LTS index; falling back to %s\n' "$FALLBACK_NODE_VERSION" >&2
        printf '%s' "$FALLBACK_NODE_VERSION"
    fi
}

install_or_update_node_glibc() {
    local force="${1:-0}"
    local node_ver
    node_ver="$(resolve_latest_node_lts)"
    local glibc_lib="$PREFIX/glibc/lib"
    local wrapper_path="$PREFIX/bin/node-glibc"

    verify_glibc_runtime

    # Reuse an existing valid glibc Node without modifying it. Our private
    # runtime is updated only when outdated; a foreign runtime (e.g.
    # core-termux's) is adopted as-is and nothing is downloaded or replaced.
    local selected_node=""
    selected_node="$(resolve_node_glibc_bin || true)"
    if [ "$force" != "1" ] && [ -n "$selected_node" ]; then
        if [ "$selected_node" = "$NODE_GLIBC_DIR/bin/node" ]; then
            local current_node
            current_node="$(env -u LD_PRELOAD -u LD_LIBRARY_PATH "$selected_node" -v 2>/dev/null || true)"
            if [ "$current_node" = "$node_ver" ]; then
                NODE_GLIBC_BIN="$selected_node"
                info "node-glibc (${node_ver}) is already installed and up to date."
                return 0
            fi
        else
            NODE_GLIBC_BIN="$selected_node"
            info "Using existing glibc Node.js runtime (leaving it untouched): $selected_node"
            return 0
        fi
    fi

    info "Downloading Linux ARM64 Node.js (${node_ver}) for Vite+..."
    mkdir -p "$LARAVEL_HOME" "$PREFIX/bin"
    local tmp_dir
    tmp_dir="$(mktemp -d "$LARAVEL_HOME/.node-glibc.XXXXXX")"
    trap 'rm -rf "$tmp_dir"' RETURN

    local node_host="https://nodejs.org"
    local node_archive="node-${node_ver}-linux-arm64.tar.xz"
    local node_url="${node_host}/dist/${node_ver}/${node_archive}"

    if ! curl -fsSL "$node_url" -o "$tmp_dir/$node_archive"; then
        if [ "$node_ver" != "$FALLBACK_NODE_VERSION" ]; then
            printf '    Download failed for %s; retrying fallback %s...\n' "$node_ver" "$FALLBACK_NODE_VERSION" >&2
            node_ver="$FALLBACK_NODE_VERSION"
            node_archive="node-${node_ver}-linux-arm64.tar.xz"
            node_url="${node_host}/dist/${node_ver}/${node_archive}"
            curl -fsSL "$node_url" -o "$tmp_dir/$node_archive" || fail "Failed to download $node_archive."
        else
            fail "Failed to download $node_archive."
        fi
    fi

    verify_node_checksum "$node_ver" "$node_archive" "$tmp_dir"

    mkdir -p "$tmp_dir/extracted"
    tar -xJf "$tmp_dir/$node_archive" --strip-components=1 -C "$tmp_dir/extracted"

    patchelf --set-interpreter "$glibc_lib/ld-linux-aarch64.so.1" \
             --set-rpath "$glibc_lib" \
             "$tmp_dir/extracted/bin/node"

    if ! env -u LD_PRELOAD "$tmp_dir/extracted/bin/node" -v >/dev/null 2>&1; then
        fail "Patched Linux Node.js binary failed validation check."
    fi

    local backup_dir=""
    local wrapper_tmp="$tmp_dir/node-glibc-wrapper"
    local had_previous=0

    cat << EOF > "$wrapper_tmp"
#!${PREFIX}/bin/sh
unset LD_PRELOAD
unset LD_LIBRARY_PATH
exec "${NODE_GLIBC_DIR}/bin/node" "\$@"
EOF
    chmod +x "$wrapper_tmp"

    if [ -e "$NODE_GLIBC_DIR" ]; then
        backup_dir="$(mktemp -d "$LARAVEL_HOME/node-glibc.backup.XXXXXX")"
        rmdir "$backup_dir" ||
            fail "Could not prepare a backup location."
        mv "$NODE_GLIBC_DIR" "$backup_dir" ||
            fail "Could not back up the existing Node.js runtime."
        had_previous=1
    fi

    if ! mv "$tmp_dir/extracted" "$NODE_GLIBC_DIR"; then
        if [ "$had_previous" -eq 1 ]; then
            mv "$backup_dir" "$NODE_GLIBC_DIR" ||
                fail "Runtime installation failed and backup restoration also failed. Backup: $backup_dir"
        fi
        fail "Could not install the new Node.js runtime."
    fi

    # Only install/replace the shared wrapper when it is absent or already
    # ours. A foreign wrapper (e.g. core-termux's) is kept exactly as-is;
    # the selected private runtime is used directly instead.
    local validate_bin="$NODE_GLIBC_DIR/bin/node"
    if node_glibc_wrapper_owned; then
        if ! mv "$wrapper_tmp" "$wrapper_path"; then
            rm -rf "$NODE_GLIBC_DIR"
            if [ "$had_previous" -eq 1 ]; then
                mv "$backup_dir" "$NODE_GLIBC_DIR" ||
                    fail "Wrapper installation failed and runtime restoration also failed. Backup: $backup_dir"
            fi
            fail "Could not install the Node.js wrapper."
        fi
        validate_bin="$wrapper_path"
    else
        printf '    Keeping existing %s (not managed by this installer).\n' "$wrapper_path"
    fi

    if ! env -u LD_PRELOAD -u LD_LIBRARY_PATH "$validate_bin" -v >/dev/null 2>&1; then
        rm -rf "$NODE_GLIBC_DIR"
        if [ "$had_previous" -eq 1 ]; then
            mv "$backup_dir" "$NODE_GLIBC_DIR" ||
                fail "Runtime validation failed and runtime restoration also failed. Backup: $backup_dir"
        fi
        fail "Installed Node.js runtime failed validation."
    fi

    if [ "$had_previous" -eq 1 ]; then
        rm -rf "$backup_dir"
    fi

    NODE_GLIBC_BIN="$NODE_GLIBC_DIR/bin/node"
    printf '✔ Installed node-glibc (%s)\n' "$(env -u LD_PRELOAD -u LD_LIBRARY_PATH "$NODE_GLIBC_BIN" -v)"
}

resolve_latest_cli_version() {
    if [ -n "${LARAVEL_CLI_VERSION:-}" ]; then
        printf '%s' "${LARAVEL_CLI_VERSION#v}"
        return 0
    fi

    local release_url
    local tag

    release_url="$(curl -fsSL -o /dev/null \
        -w '%{url_effective}' \
        "https://github.com/${CLI_REPO}/releases/latest" 2>/dev/null || true)"

    tag="${release_url##*/releases/tag/}"
    tag="${tag%%[/?]*}"

    if [ -n "$tag" ] && [ "$tag" != "$release_url" ]; then
        printf '%s' "${tag#v}"
    else
        printf '    Warning: Could not query GitHub latest release; falling back to v%s\n' "$FALLBACK_CLI_VERSION" >&2
        printf '%s' "$FALLBACK_CLI_VERSION"
    fi
}

write_laravel_wrapper() {
    local wrapper_path="$PREFIX/bin/laravel"
    mkdir -p "$BIN_DIR" "$LIB_DIR" "$PREFIX/bin"

    # Ship the binding precheck with the installed wrapper so it keeps
    # working after the installer checkout is removed.
    if [ -n "${SCRIPT_DIR:-}" ] && [ -f "$SCRIPT_DIR/lib/precheck-native.js" ]; then
        cp "$SCRIPT_DIR/lib/precheck-native.js" "$LIB_DIR/precheck-native.js"
    fi

    cat << EOF > "$BIN_DIR/laravel"
#!${PREFIX}/bin/sh
unset LD_PRELOAD
unset LD_LIBRARY_PATH
export LARAVEL_CLI_DISABLE_UPDATE=1

"\$HOME/.laravel/bin/laravel.bin" "\$@"
EXIT_CODE=\$?

if [ "\$EXIT_CODE" -eq 0 ] && [ "\${1:-}" = "new" ]; then
    shift
    APP_DIR=""
    for arg in "\$@"; do
        case "\$arg" in
            -*) ;;
            *) APP_DIR="\$arg"; break ;;
        esac
    done

    if [ -n "\$APP_DIR" ] && [ -d "\$APP_DIR" ] && [ -f "\$APP_DIR/Cargo.toml" ] && [ -f "\$APP_DIR/.env" ]; then
        if [ "\${LARAVEL_TERMUX_KEEP_POSTGRES:-0}" != "1" ] && grep -qE 'database-(postgres|sqlite)' "\$APP_DIR/Cargo.toml"; then
            printf '==> Configuring SQLite for Termux in %s...\n' "\$APP_DIR"
            sed -i 's/database-postgres/database-sqlite/g' "\$APP_DIR/Cargo.toml"
            sed -i 's/^DB_CONNECTION=.*/DB_CONNECTION=sqlite/' "\$APP_DIR/.env"
            sed -i 's|^DATABASE_URL=.*|DATABASE_URL=sqlite://storage/app/database.sqlite?mode=rwc|' "\$APP_DIR/.env"
            mkdir -p "\$APP_DIR/storage/app"
        fi

        if [ -d "\$APP_DIR/node_modules/.bin" ]; then
            APP_NODE_MODULES="\$(realpath "\$APP_DIR/node_modules" 2>/dev/null || true)"
            for link in "\$APP_DIR"/node_modules/.bin/*; do
                [ -e "\$link" ] || continue
                target="\$(realpath "\$link" 2>/dev/null || true)"
                if [ -n "\$target" ] && [ -f "\$target" ] && [ -n "\$APP_NODE_MODULES" ]; then
                    case "\$target" in
                        "\$APP_NODE_MODULES"/*)
                            if head -c 2 "\$target" 2>/dev/null | grep -q '#!'; then
                                termux-fix-shebang "\$target" 2>/dev/null || true
                            fi
                            ;;
                    esac
                fi
            done
        fi

        if [ -d "\$APP_DIR/node_modules/vite-plus" ]; then
            # Pick a usable glibc Node without modifying any existing
            # runtime: ours first, then core-termux's, then the shared
            # wrapper. The chosen binary is used directly for vp.
            NODE_GLIBC_BIN=""
            for candidate in \
                "\$HOME/.laravel/node-glibc/bin/node" \
                "\$HOME/.local/share/core-termux-data/node-glibc/bin/node" \
                "\${PREFIX}/bin/node-glibc"; do
                if [ -x "\$candidate" ] && [ "\$(env -u LD_PRELOAD -u LD_LIBRARY_PATH "\$candidate" -p 'process.platform' 2>/dev/null)" = "linux" ]; then
                    NODE_GLIBC_BIN="\$candidate"
                    break
                fi
            done

            if [ -n "\$NODE_GLIBC_BIN" ]; then
                printf '==> Configuring Vite+ Linux ARM64 native bindings in %s...\n' "\$APP_DIR"
                (
                    cd "\$APP_DIR" || exit 0
                    if [ -f "\$HOME/.laravel/lib/precheck-native.js" ]; then
                        env -u LD_PRELOAD -u LD_LIBRARY_PATH "\$NODE_GLIBC_BIN" "\$HOME/.laravel/lib/precheck-native.js" || true
                    fi
                    find node_modules -name "*.linux-arm64-gnu.node" -exec patchelf --set-rpath "\${PREFIX}/glibc/lib" {} + 2>/dev/null || true
                    if [ -f "node_modules/vite-plus/binding/index.cjs" ]; then
                        sed -i 's/android-arm64/linux-arm64-gnu/g' node_modules/vite-plus/binding/index.cjs
                    fi
                    if [ -f "node_modules/vite-plus/bin/vp" ]; then
                        sed -i "1s|.*|#!\${NODE_GLIBC_BIN}|" node_modules/vite-plus/bin/vp
                        chmod +x node_modules/vite-plus/bin/vp
                    fi
                )
            fi
        fi
    fi
fi

exit "\$EXIT_CODE"
EOF

    chmod +x "$BIN_DIR/laravel"
    ln -sf "$BIN_DIR/laravel" "$wrapper_path"
}

install_or_update_laravel_cli() {
    local force="${1:-0}"
    local version
    local glibc_lib="$PREFIX/glibc/lib"
    local wrapper_path="$PREFIX/bin/laravel"
    local tmp_dir=""

    verify_glibc_runtime

    for cmd in curl tar grep awk sha256sum patchelf; do
        command -v "$cmd" >/dev/null 2>&1 ||
            fail "Required command not found: $cmd"
    done

    version="$(resolve_latest_cli_version)"

    if [ "$force" != "1" ] && [ -x "$BIN_DIR/laravel.bin" ]; then
        local current_ver
        current_ver="$(env -u LD_PRELOAD "$BIN_DIR/laravel.bin" --version 2>/dev/null | awk '{print $NF}' || true)"

        if [ "$current_ver" = "$version" ]; then
            write_laravel_wrapper
            info "Laravel CLI v${version} is already installed and up to date."
            return 0
        fi
    fi

    info "Downloading official Laravel CLI v${version} (${TARGET_TRIPLE})..."

    tmp_dir="$(mktemp -d)" || fail "Unable to create temporary directory."
    trap 'if [ -n "${tmp_dir:-}" ]; then rm -rf "$tmp_dir"; fi' RETURN

    local archive_name="laravel-cli-${TARGET_TRIPLE}.tar.xz"
    local download_url="https://github.com/${CLI_REPO}/releases/download/v${version}/${archive_name}"
    local archive_file="$tmp_dir/$archive_name"

    if ! curl -fsSL "$download_url" -o "$archive_file"; then
        rm -f "$archive_file"

        if [ "$version" != "$FALLBACK_CLI_VERSION" ]; then
            printf '    Download failed for v%s; retrying fallback v%s...\n' "$version" "$FALLBACK_CLI_VERSION" >&2
            version="$FALLBACK_CLI_VERSION"
            download_url="https://github.com/${CLI_REPO}/releases/download/v${version}/${archive_name}"

            curl -fsSL "$download_url" -o "$archive_file" ||
                fail "Failed to download Laravel CLI v${version}."
        else
            fail "Failed to download Laravel CLI v${version}."
        fi
    fi

    curl -fsSL "${download_url}.sha256" -o "${archive_file}.sha256" ||
        fail "Could not download Laravel CLI checksum for v${version}."

    verify_laravel_cli_checksum "$archive_file" "${archive_file}.sha256" "$archive_name" ||
        fail "Laravel CLI checksum verification failed."

    printf '    SHA-256 verified.\n'

    local tar_entry
    tar_entry="$(tar -tJf "$archive_file" | grep -E '(^|/)laravel$' | head -n 1 || true)"
    [ -n "$tar_entry" ] ||
        fail "Archive $archive_name does not contain a 'laravel' binary."

    tar -xJf "$archive_file" -C "$tmp_dir" ||
        fail "Failed to extract $archive_name."

    local extracted_bin="$tmp_dir/$tar_entry"
    [ -f "$extracted_bin" ] ||
        fail "Expected binary was not extracted from $archive_name."

    local staged_bin="$tmp_dir/laravel.staged"
    cp "$extracted_bin" "$staged_bin" ||
        fail "Failed to stage Laravel CLI binary."

    chmod +x "$staged_bin" ||
        fail "Unable to make Laravel CLI executable."

    info "Patching ELF interpreter and RPATH with patchelf..."

    patchelf \
        --set-interpreter "$glibc_lib/ld-linux-aarch64.so.1" \
        --set-rpath "$glibc_lib" \
        "$staged_bin" ||
        fail "Failed to patch Laravel CLI ELF metadata."

    if ! env -u LD_PRELOAD "$staged_bin" --version >/dev/null 2>&1; then
        fail "Patched binary failed validation; preserving previous installation."
    fi

    mkdir -p "$BIN_DIR" ||
        fail "Unable to create Laravel CLI installation directory."

    if [ -f "$BIN_DIR/laravel.bin" ]; then
        cp -p "$BIN_DIR/laravel.bin" "$BIN_DIR/laravel.bin.bak" ||
            fail "Unable to back up existing Laravel CLI binary."
    fi

    mv -f "$staged_bin" "$BIN_DIR/laravel.bin" ||
        fail "Unable to install validated Laravel CLI binary."

    write_laravel_wrapper

    printf '✔ Installed %s\n' "$("$wrapper_path" --version)"
}
