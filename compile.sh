#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

TARGET_DIR="${1:-laravel-rust-native}"

fail() { printf '\n✘ Error: %s\n' "$*" >&2; exit 1; }
info() { printf '==> %s\n' "$*"; }

[ -n "${PREFIX:-}" ] || fail "Termux was not detected. Run this inside Termux on Android."
case "$PREFIX" in
    /data/data/com.termux/files/usr|/data/user/0/com.termux/files/usr) ;;
    *) fail "Unexpected Termux prefix: $PREFIX" ;;
esac

ARCH="$(uname -m)"
case "$ARCH" in
    aarch64|arm64) ;;
    *) printf 'Warning: %s is not the primary tested architecture (aarch64).\n' "$ARCH" >&2 ;;
esac

[ ! -e "$TARGET_DIR" ] || fail "Directory '$TARGET_DIR' already exists."

info "[1/5] Installing pure native Bionic toolchain (no glibc or patchelf)..."
pkg update -y
pkg install -y rust nodejs git clang make pkg-config openssl sqlite

info "[2/5] Cloning official Laravel Rust starter repository..."
GH_HOST="https://github.com"
GH_REPO="laravel/rust.git"
git clone --depth 1 "${GH_HOST}/${GH_REPO}" "$TARGET_DIR"
cd "$TARGET_DIR"
rm -rf .git

info "[3/5] Configuring SQLite and generating APP_KEY..."
[ -f "Cargo.toml" ] || fail "Cargo.toml not found in cloned repository."
sed -i 's/database-postgres/database-sqlite/g' Cargo.toml
grep -q 'database-sqlite' Cargo.toml || fail "Failed to enable 'database-sqlite' in Cargo.toml."

if [ -f ".env.example" ] && [ ! -f ".env" ]; then
    cp ".env.example" ".env"
fi
[ -f ".env" ] || fail ".env file not found."

sed -i 's/^DB_CONNECTION=.*/DB_CONNECTION=sqlite/' .env
sed -i 's|^DATABASE_URL=.*|DATABASE_URL=sqlite://storage/app/database.sqlite?mode=rwc|' .env

APP_KEY="base64:$(openssl rand -base64 32)"
if grep -q '^APP_KEY=' .env; then
    sed -i "s|^APP_KEY=.*|APP_KEY=${APP_KEY}|" .env
else
    printf '\nAPP_KEY=%s\n' "$APP_KEY" >> .env
fi
mkdir -p storage/app public/build

info "[4/5] Installing npm dependencies..."
npm install

info "[5/5] Compiling natively with Cargo and running migrations..."
cargo build
cargo run -- migrate

printf '\n✔ Pure native Bionic build complete!\n'
printf '  Start the backend server with:\n'
printf '    cd %s && npm run dev:server\n' "$TARGET_DIR"
