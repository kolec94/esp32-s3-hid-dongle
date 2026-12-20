#!/usr/bin/env bash
# Installs the pinned firmware toolchain from firmware/toolchain.env:
#   arduino-cli (checksum-verified, Linux x86_64) -> $BIN_DIR (default: <repo>/bin)
#   esp32:esp32 core + Adafruit libraries at exact versions.
# Used by CI; also works for local Linux builds. Set SKIP_CLI_INSTALL=1 to use an
# arduino-cli already on PATH (its version is still checked).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../firmware/toolchain.env
set -a; . "$ROOT/firmware/toolchain.env"; set +a
BIN_DIR="${BIN_DIR:-$ROOT/bin}"

if [ "${SKIP_CLI_INSTALL:-0}" != "1" ]; then
  mkdir -p "$BIN_DIR"
  tarball="arduino-cli_${ARDUINO_CLI_VERSION}_Linux_64bit.tar.gz"
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -o "$tmp/$tarball" \
    "https://github.com/arduino/arduino-cli/releases/download/v${ARDUINO_CLI_VERSION}/${tarball}"
  echo "${ARDUINO_CLI_SHA256_LINUX_64}  $tmp/$tarball" | sha256sum -c -
  tar -xzf "$tmp/$tarball" -C "$BIN_DIR" arduino-cli
  export PATH="$BIN_DIR:$PATH"
fi

have="$(arduino-cli version --json | tr -d ' \n' | sed -n 's/.*"VersionString":"\([^"]*\)".*/\1/p')"
if [ "$have" != "$ARDUINO_CLI_VERSION" ]; then
  echo "arduino-cli $have found, but toolchain.env pins $ARDUINO_CLI_VERSION" >&2
  exit 1
fi

# --additional-urls instead of editing the user's arduino-cli config.
arduino-cli core update-index --additional-urls "$ESP32_INDEX_URL"
arduino-cli core install "esp32:esp32@${ESP32_CORE_VERSION}" --additional-urls "$ESP32_INDEX_URL"
arduino-cli lib update-index
arduino-cli lib install --no-deps \
  "$LIB_ADAFRUIT_GFX" "$LIB_ADAFRUIT_ST77XX" "$LIB_ADAFRUIT_BUSIO" "$LIB_ADAFRUIT_SEESAW"

echo "--- resolved toolchain ---"
arduino-cli version
arduino-cli core list
arduino-cli lib list
