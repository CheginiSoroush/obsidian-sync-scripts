#!/usr/bin/env bash
#
# ─────────────────────────────────────────────────────────────────────────────
#   ob-sync — desktop installer (Linux & macOS)
#
#   Installs bin/ob-sync into ~/.local/bin, checks bash/git availability
#   and helps with PATH configuration. Prefers a local checkout of this
#   repository; falls back to the PINNED GitHub release, verifying the
#   downloaded core script against the release's published SHA-256
#   (audit 2026-12-27: never install an unverified download, never pull
#   the moving 'main' branch).
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

# Pinned release tag — both the core script and its .sha256 sidecar are
# attached to this exact tag. Bump on each release.
RELEASE_TAG="v9.6.5"
RELEASE_BASE="https://github.com/CheginiSoroush/obsidian-sync-scripts/releases/download/$RELEASE_TAG"

ok()   { printf '\033[92m[ OK ]\033[0m %s\n' "$1"; }
say()  { printf '\033[96m[INFO]\033[0m %s\n' "$1"; }
warn() { printf '\033[93m[WARN]\033[0m %s\n' "$1"; }
fail() { printf '\033[91m[FAIL]\033[0m %s\n' "$1" >&2; exit 1; }

# Download a URL to a destination file with whichever fetcher exists.
fetch() {  # fetch <url> <dest>
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$1" -o "$2"
    else
        wget -qO "$2" "$1"
    fi
}

# SHA-256 of a file via GNU coreutils or BSD/macOS shasum.
file_sha256() {  # file_sha256 <file>
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

DEST="$HOME/.local/bin"
mkdir -p "$DEST"

# Prefer a local checkout, fall back to a verified release download.
# NOTE: under `curl … | bash` the script runs from stdin, where
# BASH_SOURCE[0] is unset — referencing it under `set -u` aborts the
# whole installer (the exact bug fixed in the mobile installer), so
# only resolve it when it exists.
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" ]]; then
    SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
fi
if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/../bin/ob-sync" ]]; then
    say "Installing from local checkout"
    cp -- "$SCRIPT_DIR/../bin/ob-sync" "$DEST/ob-sync"
else
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 \
        || fail "Need curl or wget — install one and retry"
    command -v sha256sum >/dev/null 2>&1 || command -v shasum >/dev/null 2>&1 \
        || fail "Need sha256sum or shasum to verify the download (coreutils) — install one and retry"

    say "Downloading ob-sync ($RELEASE_TAG) from GitHub"
    tmp_core="$(mktemp)" || fail "Cannot create a temp file"
    tmp_sum="$(mktemp)" || { rm -f "$tmp_core"; fail "Cannot create a temp file"; }
    trap 'rm -f "$tmp_core" "$tmp_sum"' EXIT

    fetch "$RELEASE_BASE/ob-sync" "$tmp_core" \
        || fail "Download failed — check your network connection"
    fetch "$RELEASE_BASE/ob-sync.sha256" "$tmp_sum" \
        || fail "Checksum file download failed — check your network connection"

    say "Verifying SHA-256 against the published checksum"
    expected="$(head -n 1 "$tmp_sum" | awk '{print $1}')"
    actual="$(file_sha256 "$tmp_core")"
    if [[ -z "$expected" || "$expected" != "$actual" ]]; then
        fail "SHA-256 mismatch — the download does not match the checksum published with $RELEASE_TAG; nothing was installed"
    fi

    mv -f -- "$tmp_core" "$DEST/ob-sync"
    trap - EXIT
    rm -f "$tmp_sum"
    ok "Checksum verified (SHA-256)"
fi

chmod 0755 "$DEST/ob-sync"
ok "Installed: $DEST/ob-sync"

# bash 4+ is required by the core script.
if (( BASH_VERSINFO[0] < 4 )); then
    warn "System bash is ${BASH_VERSION} — the core script needs bash >= 4"
    if [[ "${OSTYPE:-}" == darwin* ]]; then
        say "Fix: brew install bash   (upgrade before running ob-sync)"
    else
        say "Install bash >= 4 with your package manager before running ob-sync"
    fi
fi

# git is required for everything except the read-only commands.
if command -v git >/dev/null 2>&1; then
    ok "git is available"
elif [[ "${OSTYPE:-}" == darwin* ]]; then
    warn "git not found — install with: xcode-select --install"
else
    warn "git not found — install it with your package manager"
fi

# tar backs every backup; a hashing tool records the checksums.
if command -v tar >/dev/null 2>&1; then
    ok "tar is available"
else
    warn "tar not found — required for backups (install it with your package manager)"
fi
if command -v sha256sum >/dev/null 2>&1 || command -v shasum >/dev/null 2>&1; then
    ok "SHA-256 hashing is available"
else
    warn "No sha256sum/shasum — install coreutils for checksummed backups"
fi

# ~/.local/bin is not on PATH by default everywhere.
if [[ ":$PATH:" != *":$DEST:"* ]]; then
    warn "$DEST is not on your PATH"
    if [[ "${SHELL:-}" == *zsh ]]; then
        say 'Add it:  echo '\''export PATH="$HOME/.local/bin:$PATH"'\'' >> ~/.zshrc'
    else
        say 'Add it:  echo '\''export PATH="$HOME/.local/bin:$PATH"'\'' >> ~/.bashrc'
    fi
else
    ok "$DEST is on your PATH"
fi

printf '\n'
ok "Setup complete. Next steps:"
printf '   1)  ob-sync doctor\n'
printf '   2)  ob-sync init\n'
printf '   3)  ob-sync sync\n'
