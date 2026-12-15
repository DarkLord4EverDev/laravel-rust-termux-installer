#!/usr/bin/env node
// Precheck: install linux-arm64-gnu native bindings that are missing after a
// Bionic (Termux) package-manager install. Under glibc Node, napi-rs packages
// look for linux-arm64-gnu variants instead of the android-arm64 ones that
// npm/pnpm installed.
//
// This script never modifies package.json for npm projects (--no-save). For
// other package managers it falls back to their normal `add` behaviour.
// Standalone: does not depend on core-termux or any other toolchain.

const { execFileSync } = require("child_process");
const path = require("path");
const fs = require("fs");

const PROJECT = process.cwd();

// Known napi-rs packages that ship platform-specific binaries (parent -> variants)
const BINDINGS = {
  "vite-plus": { android: "@voidzero-dev/vite-plus-android-arm64", linux: "@voidzero-dev/vite-plus-linux-arm64-gnu" },
  "lightningcss": { android: "lightningcss-android-arm64", linux: "lightningcss-linux-arm64-gnu" },
  "@tailwindcss/oxide": { android: "@tailwindcss/oxide-android-arm64", linux: "@tailwindcss/oxide-linux-arm64-gnu" },
  "@unrs/resolver-binding": { android: "@unrs/resolver-binding-android-arm64", linux: "@unrs/resolver-binding-linux-arm64-gnu" },
};

function detectPM() {
  if (fs.existsSync(path.join(PROJECT, "pnpm-lock.yaml"))) return "pnpm";
  if (fs.existsSync(path.join(PROJECT, "yarn.lock"))) return "yarn";
  if (fs.existsSync(path.join(PROJECT, "bun.lockb"))) return "bun";
  return "npm";
}

// Under pnpm, platform packages live inside the parent's .pnpm node_modules.
// Find the parent's internal node_modules directory for a given package.
function findPnpmParentDir(pkg) {
  const pnpmDir = path.join(PROJECT, "node_modules", ".pnpm");
  if (!fs.existsSync(pnpmDir)) return null;
  try {
    const entries = fs.readdirSync(pnpmDir);
    const prefix = pkg.replace("/", "+") + "@";
    for (const e of entries) {
      if (e.startsWith(prefix)) {
        const inner = path.join(pnpmDir, e, "node_modules", pkg, "node_modules");
        return fs.existsSync(inner) ? inner : null;
      }
    }
  } catch {
    return null;
  }
  return null;
}

// Check if a platform variant package exists (hoisted, or under pnpm parent)
function variantExists(pkg, variant) {
  if (fs.existsSync(path.join(PROJECT, "node_modules", variant))) return true;
  const pnpmParent = findPnpmParentDir(pkg);
  if (pnpmParent && fs.existsSync(path.join(pnpmParent, variant))) return true;
  return false;
}

// Parent package is installed? (hoisted, or under pnpm)
function parentInstalled(pkg) {
  if (fs.existsSync(path.join(PROJECT, "node_modules", pkg))) return true;
  return findPnpmParentDir(pkg) !== null;
}

function readVersion(dir) {
  try {
    const pkgFile = path.join(dir, "package.json");
    if (fs.existsSync(pkgFile)) return JSON.parse(fs.readFileSync(pkgFile, "utf8")).version || null;
  } catch {
    return null;
  }
  return null;
}

// Version to install: prefer the android variant's version, fall back to parent.
function getInstallVersion(pkg) {
  const pnpmParent = findPnpmParentDir(pkg);
  if (pnpmParent) {
    const v = readVersion(path.join(pnpmParent, BINDINGS[pkg].android));
    if (v) return v;
  }
  const v = readVersion(path.join(PROJECT, "node_modules", BINDINGS[pkg].android));
  if (v) return v;
  if (pnpmParent) {
    const pv = readVersion(path.join(path.dirname(pnpmParent), "..", pkg));
    if (pv) return pv;
  }
  return readVersion(path.join(PROJECT, "node_modules", pkg));
}

// Install every missing spec in ONE invocation: sequential
// `npm install --no-save` calls prune packages added by previous calls.
function installSpecs(pm, specs) {
  const opts = { cwd: PROJECT, stdio: "pipe", timeout: 180000 };
  if (pm === "npm") {
    execFileSync("npm", ["install", "--no-save", "--force", ...specs], opts);
  } else if (pm === "pnpm") {
    execFileSync("pnpm", ["add", ...specs], opts);
  } else if (pm === "yarn") {
    execFileSync("yarn", ["add", ...specs], opts);
  } else if (pm === "bun") {
    execFileSync("bun", ["add", ...specs], opts);
  }
}

function main() {
  // Only relevant under glibc Node (reports "linux"). Bionic Node reports
  // "android" and already loads android-arm64 variants correctly.
  if (process.platform !== "linux") process.exit(0);

  const pm = detectPM();
  const missing = [];
  const allSpecs = [];

  for (const [parentPkg, pair] of Object.entries(BINDINGS)) {
    if (!parentInstalled(parentPkg)) continue; // parent not used in this project

    const ver = getInstallVersion(parentPkg);
    if (!ver) continue;

    const spec = `${pair.linux}@${ver}`;
    allSpecs.push(spec);
    if (!variantExists(parentPkg, pair.linux)) missing.push(spec);
  }

  if (missing.length === 0) return;

  // Install the full set in one invocation: a partial --no-save install
  // would prune binding packages installed by earlier runs.
  for (const spec of missing) process.stdout.write(`  Installing ${spec}... `);
  try {
    installSpecs(pm, allSpecs);
    process.stdout.write("✓\n");
  } catch (e) {
    const firstLine = String(e.message || e).split("\n")[0];
    process.stdout.write(`✗ (${firstLine})\n`);
  }
}

main();
