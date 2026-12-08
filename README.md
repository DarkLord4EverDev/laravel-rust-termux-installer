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

## Validation policy

Installation success does not by itself prove that every generated application's frontend works. In particular, `npm run build`, Vite+ native bindings, and the complete development workflow are only marked supported after physical-device testing.

## License

MIT. See [LICENSE](LICENSE).
