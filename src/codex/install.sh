#!/usr/bin/env bash

# --- common (identical in every install.sh, enforced by scripts/lint.sh) ---
set -Eeuo pipefail
trap 'echo "ERROR: install.sh line ${LINENO}: ${BASH_COMMAND}" >&2' ERR
export DEBIAN_FRONTEND=noninteractive

[ "$(id -u)" -eq 0 ] || { echo "Must run as root." >&2; exit 1; }
command -v apt-get >/dev/null || { echo "Only Debian and Ubuntu based images are supported." >&2; exit 1; }

FEATURE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ensure_pkgs() {
    local p missing=()
    for p in "$@"; do dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p"); done
    [ "${#missing[@]}" -eq 0 ] && return 0
    apt-get update -y
    apt-get install -y --no-install-recommends "${missing[@]}"
    rm -rf /var/lib/apt/lists/*
}

# HTTPS only (also across redirects), TLS 1.2 or newer.
CURL=(curl -fsS --proto '=https' --proto-redir '=https' --tlsv1.2 --retry 3)

download() { "${CURL[@]}" -L -o "$2" "$1"; }

# Newest release tag, from the redirect of a ".../releases/latest" URL (no API quota).
latest_tag() {
    "${CURL[@]}" -I "$1" | tr -d '\r' | sed -n 's#^[Ll]ocation: .*/\(v[0-9][^/]*\)$#\1#p' | tail -n 1
}

# Accepts 1.2.3 or v1.2.3 and prints v1.2.3; rejects anything else.
normalize_tag() {
    [[ "$1" =~ ^v?[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Invalid version: $1" >&2; exit 1; }
    echo "v${1#v}"
}

# resolve_tag VERSION LATEST_URL: "latest" -> newest release tag, else a normalized tag.
resolve_tag() {
    local t
    if [ "$1" != latest ]; then normalize_tag "$1"; return; fi
    t="$(latest_tag "$2")"
    [ -n "$t" ] || { echo "Could not resolve the latest version." >&2; exit 1; }
    echo "$t"
}

# Hash for NAME in a "<sha256>  <name>" checksums file.
checksum_of() { awk -v n="$2" '$2 == n || $2 == "*" n { print $1; exit }' "$1"; }

# verify_sha256 FILE EXPECTED: abort the install on mismatch or empty EXPECTED.
verify_sha256() {
    local actual
    [[ "$2" =~ ^[0-9a-f]{64}$ ]] || { echo "No sha256 found for $(basename "$1")." >&2; exit 1; }
    actual="$(sha256sum "$1" | cut -d' ' -f1)"
    [ "$actual" = "$2" ] || { echo "sha256 mismatch for $(basename "$1"): expected $2, got $actual" >&2; exit 1; }
    echo "sha256 ok: $(basename "$1")"
}

# Features without upstream checksums ship "<version> <asset> <sha256>" lines in checksums.txt.
listed_versions() { awk '$1 !~ /^#/ && NF { print $1 }' "$FEATURE_DIR/checksums.txt" | sort -uV; }

# shipped_sha256 VERSION ASSET: the shipped hash, or abort naming the listed versions.
shipped_sha256() {
    local h
    h="$(awk -v v="$1" -v a="$2" '$1 == v && $2 == a { print $3; exit }' "$FEATURE_DIR/checksums.txt")"
    [ -n "$h" ] || { echo "No checksum shipped for $2 (version $1). Listed versions: $(listed_versions | tr '\n' ' ')" >&2; exit 1; }
    echo "$h"
}
# --- end common ---

VERSION="${VERSION:-latest}"
case "$(uname -m)" in
    x86_64|amd64) ARCH=x86_64 ;;
    aarch64|arm64) ARCH=aarch64 ;;
    *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

# "latest" is the newest version listed in checksums.txt, not the newest upstream release.
if [ "$VERSION" = latest ]; then VERSION="$(listed_versions | tail -n 1)"; fi
VERSION="$(normalize_tag "$VERSION")"
VERSION="${VERSION#v}"
TARGET="${ARCH}-unknown-linux-musl"
ASSET="codex-${TARGET}.tar.gz"
# Codex runs commands through this helper, which it looks for beside its own binary.
HOST="codex-code-mode-host-${TARGET}"
HOST_ASSET="${HOST}.tar.gz"

# git: marketplaces are cloned with it when the container is created.
ensure_pkgs curl ca-certificates tar git
EXPECTED="$(shipped_sha256 "$VERSION" "$ASSET")"
EXPECTED_HOST="$(shipped_sha256 "$VERSION" "$HOST_ASSET")"

echo "Installing Codex CLI ${VERSION} (${ARCH}) and its Code Mode host"
BASE_URL="https://github.com/openai/codex/releases/download/rust-v${VERSION}"
download "${BASE_URL}/${ASSET}" "${TMP_DIR}/${ASSET}"
verify_sha256 "${TMP_DIR}/${ASSET}" "$EXPECTED"
download "${BASE_URL}/${HOST_ASSET}" "${TMP_DIR}/${HOST_ASSET}"
verify_sha256 "${TMP_DIR}/${HOST_ASSET}" "$EXPECTED_HOST"

tar -xzf "${TMP_DIR}/${ASSET}" -C "$TMP_DIR" "codex-${TARGET}"
tar -xzf "${TMP_DIR}/${HOST_ASSET}" -C "$TMP_DIR" "$HOST"
install -m 0755 -o root -g root "${TMP_DIR}/codex-${TARGET}" /usr/local/bin/codex
install -m 0755 -o root -g root "${TMP_DIR}/${HOST}" /usr/local/bin/codex-code-mode-host
codex --version

bash "$FEATURE_DIR/configure.sh" install
