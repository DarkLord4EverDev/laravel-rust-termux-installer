# Laravel Rust Termux Installer

Install the official Laravel Rust CLI and prepare an ARM64 Termux environment on Android.

This repository is a clean, independent implementation based on scripts that have successfully installed the toolchain on a physical Termux device. It does not fork or modify the Laravel Rust framework.

## Status

The installation approach has been reported working on Termux. Full application workflow validation is tracked separately: scaffolding a Rust application, running migrations, building the frontend, and starting the development workflow must each be tested before being advertised as supported.

## Requirements

- Android device running Termux
- ARM64 / aarch64
- Network access
- Sufficient storage for Rust, Node.js, and build dependencies

## Installation

The installer scripts are being added and reviewed. Do not run a remote install command until a tagged release and its checksum verification are published.

The intended local workflow is:

```sh
git clone https://github.com/DarkLord4EverDev/laravel-rust-termux-installer.git
cd laravel-rust-termux-installer
bash install.sh
```

## Scripts

- `install.sh` — install Termux packages, the glibc runtime, Node.js for glibc, and the official Laravel CLI.
- `upgrade.sh` — update Termux packages and check/update the managed runtimes.
- `lib/laravel-cli.sh` — shared installation, runtime, and Laravel wrapper logic.
- `compile.sh` — optional native Bionic build path for the Laravel Rust application.

## Runtime model

The official Laravel CLI and the Linux ARM64 Node.js runtime require glibc. Termux itself uses Android's Bionic libc. This project keeps those runtimes separate and uses the Termux-provided glibc compatibility environment; it must not replace or symlink system libraries inside `$PREFIX/glibc/lib`.

## Coexistence with core-termux

This installer is designed to run alongside [core-termux](https://github.com/DevCoreXOfficial/core-termux) without modifying any of its files:

- All installer-owned state lives under `~/.laravel/` (private glibc Node in `~/.laravel/node-glibc/`, wrapper and precheck script in `~/.laravel/bin/` and `~/.laravel/lib/`).
- Runtime detection prefers this installer's private glibc Node, then core-termux's runtime at `~/.local/share/core-termux-data/node-glibc/bin/node`, then the shared `$PREFIX/bin/node-glibc` wrapper. Existing runtimes are only executed to verify they report `process.platform === "linux"`; they are never patched, replaced, or downloaded over.
- `$PREFIX/bin/node-glibc` is created only when absent or already managed by this installer (detected by the embedded private-runtime path). A foreign wrapper — for example core-termux's — is left exactly as-is.
- After `laravel new --rust`, the wrapper runs the bundled `lib/precheck-native.js` (installed to `~/.laravel/lib/precheck-native.js`) under the selected glibc Node. It installs any missing `linux-arm64-gnu` native bindings (Vite+, Lightning CSS, Tailwind CSS Oxide, unrs resolver) matching the versions of the android-arm64 variants already present. The script is standalone and does not depend on core-termux.

## Validation policy

Installation success does not by itself prove that every generated application's frontend works. In particular, `npm run build`, Vite+ native bindings, and the complete development workflow are only marked supported after physical-device testing.

## License

MIT. See [LICENSE](LICENSE).
