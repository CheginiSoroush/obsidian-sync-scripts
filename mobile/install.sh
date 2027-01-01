#!/usr/bin/env bash
#
# ─────────────────────────────────────────────────────────────────────────────
#   ob-sync — mobile installer (Termux / Android)
#
#   Installs bin/ob-sync into $PREFIX/bin, verifies dependencies and
#   points at the next setup steps. Prefers a local checkout of this
#   repository; falls back to the PINNED GitHub release, verifying the
#   downloaded core script against the release's published SHA-256
#   (audit 2026-12-27: never install an unverified download, never pull
#   the moving 'main' branch).
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

# Pinned release tag — both the core script and its .sha256 sidecar are
# attached to this exact tag. Bump on each release.
RELEASE_TAG="v9.6.4"
RELEASE_BASE="https://github.com/CheginiSoroush/obsidian-sync-scripts/releases/download/$RELEASE_TAG"

ok()   { printf '\033[92m[ OK ]\033[0m %s\n' "$1"; }
say()  { printf '\033[96m[INFO]\033[0m %s\n' "$1"; }
fail() { printf '\033[91m[FAIL]\033[0m %s\n' "$1" >&2; exit 1; }
warn() { printf '\033[93m[WARN]\033[0m %s\n' "$1" >&2; }

# This installer is Termux-only — desktop users have their own.
[[ -n "${TERMUX_VERSION:-}" && -n "${PREFIX:-}" ]] || {
    fail "Not running under Termux — for Linux/macOS use desktop/install.sh"
}

DEST="$PREFIX/bin"
mkdir -p "$DEST"

# Prefer a local checkout, fall back to a verified release download.
# NOTE: under `curl … | bash` the script runs from stdin, where
# BASH_SOURCE[0] is unset — referencing it under `set -u` aborts the
# whole installer on Termux, so only resolve it when it exists.
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
fi
if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/../bin/ob-sync" ]]; then
    say "Installing from local checkout"
    cp -- "$SCRIPT_DIR/../bin/ob-sync" "$DEST/ob-sync"
else
    command -v curl >/dev/null 2>&1 || fail "curl is required — run: pkg install curl"
    # The checksum verification needs coreutils BEFORE anything is
    # installed — Termux's busybox tar has no sha256sum applet.
    if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then
        say "Installing coreutils (provides sha256sum)"
        pkg install -y coreutils || fail "Could not install coreutils — the download cannot be verified"
    fi

    say "Downloading ob-sync ($RELEASE_TAG) from GitHub"
    tmp_core="$(mktemp)" || fail "Cannot create a temp file"
    tmp_sum="$(mktemp)" || { rm -f "$tmp_core"; fail "Cannot create a temp file"; }
    trap 'rm -f "$tmp_core" "$tmp_sum"' EXIT

    curl -fsSL "$RELEASE_BASE/ob-sync" -o "$tmp_core" \
        || fail "Download failed — check your network connection"
    curl -fsSL "$RELEASE_BASE/ob-sync.sha256" -o "$tmp_sum" \
        || fail "Checksum file download failed — check your network connection"

    say "Verifying SHA-256 against the published checksum"
    expected="$(head -n 1 "$tmp_sum" | awk '{print $1}')"
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$tmp_core" | awk '{print $1}')"
    else
        actual="$(shasum -a 256 "$tmp_core" | awk '{print $1}')"
    fi
    if [[ -z "$expected" || "$expected" != "$actual" ]]; then
        fail "SHA-256 mismatch — the download does not match the checksum published with $RELEASE_TAG; nothing was installed"
    fi

    mv -f -- "$tmp_core" "$DEST/ob-sync"
    trap - EXIT
    rm -f "$tmp_sum"
    ok "Checksum verified (SHA-256)"
fi

chmod 0755 "$DEST/ob-sync"
[[ -x "$DEST/ob-sync" ]] || fail "Installation incomplete — check $DEST"
ok "Installed: $DEST/ob-sync"

# Dependencies.
if ! command -v git >/dev/null 2>&1; then
    say "Installing git"
    pkg install -y git || fail "Failed to install git"
fi
ok "git is available"

# tar backs every backup; coreutils provides sha256sum for the checksums.
command -v tar >/dev/null 2>&1 \
    || warn "tar not found — run: pkg install tar (required for backups)"
if command -v sha256sum >/dev/null 2>&1 || command -v shasum >/dev/null 2>&1; then
    ok "SHA-256 hashing is available"
else
    warn "coreutils missing — backups will lack checksums (pkg install coreutils)"
fi

# Storage permission (user action may be required).
if [[ -d "$HOME/storage/shared" ]]; then
    ok "Shared storage is accessible"
else
    say "Storage permission missing — run: termux-setup-storage"
fi

printf '\n'
ok "Setup complete. Next steps:"
printf '   1)  ob-sync doctor\n'
printf '   2)  ob-sync init\n'
printf '   3)  ob-sync\n'

