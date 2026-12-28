#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Export upstream sprites into the app bundle and refresh the committed index.
#   tool/export_sprites.sh [full|store]   (default: full)
#
# store: App Store and Google Play builds; leaves out images only Nintendo Switch games use, index untouched.
set -euo pipefail
# Physical path: through a symlink (macOS /var), PKHeX.Core is restored twice at once and the two collide.
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
DOTNET="${DOTNET:-$(command -v dotnet || echo "$HOME/.dotnet/dotnet")}"
"$DOTNET" run --project "$ROOT/engine/Goldpins.SpriteExport" -c Release -- \
  "$ROOT/third_party/PKHeX" "$ROOT/apps/goldpins/assets/sprites" "$ROOT/third_party/sprites.json" "${1:-full}"
