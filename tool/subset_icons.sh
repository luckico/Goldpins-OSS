#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Subsets apps/goldpins/assets/fonts/material-symbols/MaterialSymbolsSharp.ttf
# to the exact codepoints declared in apps/goldpins/lib/src/icons.dart,
# pinning wght=300, GRAD=0, opsz=20 while keeping the FILL variable axis (0..1).
#
# Usage:
#   tool/subset_icons.sh [--source /path/to/full/MaterialSymbolsSharp.ttf]
#
# When adding new icons to icons.dart, pass the full upstream TTF (Material Symbols
# Sharp, Apache-2.0, commit 10ecc14) via --source, or extract it from git history.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ICONS_DART="$ROOT/apps/goldpins/lib/src/icons.dart"
TARGET="$ROOT/apps/goldpins/assets/fonts/material-symbols/MaterialSymbolsSharp.ttf"
SOURCE="$TARGET"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --source)
      SOURCE="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if ! command -v hb-subset >/dev/null 2>&1; then
  echo "hb-subset not found (install harfbuzz via Homebrew: brew install harfbuzz)" >&2
  exit 1
fi

UNICODES="$(grep -oE 'IconData\(0x[0-9a-fA-F]+' "$ICONS_DART" \
  | sed 's/IconData(0x//' \
  | tr '[:lower:]' '[:upper:]' \
  | sort -u \
  | paste -sd, -)"

if [[ -z "$UNICODES" ]]; then
  echo "No IconData codepoints found in $ICONS_DART" >&2
  exit 1
fi

COUNT="$(echo "$UNICODES" | tr ',' '\n' | wc -l | tr -d ' ')"
TMP="$(mktemp "${TMPDIR:-/tmp}/material-symbols-subset.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

BEFORE_BYTES="$(wc -c < "$SOURCE" | tr -d ' ')"
hb-subset "$SOURCE" \
  --unicodes="$UNICODES" \
  --variations="wght=300,GRAD=0,opsz=20" \
  --layout-features='*' \
  --output-file="$TMP"

mv "$TMP" "$TARGET"
AFTER_BYTES="$(wc -c < "$TARGET" | tr -d ' ')"
echo "Subset $COUNT unique codepoints: ${BEFORE_BYTES} B -> ${AFTER_BYTES} B"
