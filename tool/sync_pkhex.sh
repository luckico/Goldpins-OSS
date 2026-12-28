#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Sync upstream PKHeX (technical design §5).
#
#   tool/sync_pkhex.sh            # latest upstream master
#   tool/sync_pkhex.sh <commit>   # a specific commit
#
# Steps: move the submodule, apply third_party/patches, check the SDK, build and run the facade
# tests and upstream PKHeX.Core tests, export sprites, then write third_party/upstream.json and a
# summary at build/sync/summary.md. Any failure restores the previous commit, index and sprites.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUB="$ROOT/third_party/PKHeX"
OUT="$ROOT/build/sync"
DOTNET="${DOTNET:-$(command -v dotnet || echo "$HOME/.dotnet/dotnet")}"
TARGET="${1:-}"

die() { echo "sync_pkhex: $*" >&2; exit 1; }
sha256() { if command -v sha256sum >/dev/null; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi; }
log() { echo "== $*"; }

[ -x "$DOTNET" ] || die "dotnet not found."
[ -d "$SUB/.git" ] || [ -f "$SUB/.git" ] || die "submodule missing: run git submodule update --init"
[ -z "$(git -C "$SUB" status --porcelain --untracked-files=no)" ] || die "third_party/PKHeX has local changes; upstream code must not be edited in place."

mkdir -p "$OUT"
OLD="$(git -C "$SUB" rev-parse HEAD)"
OLD_INDEX="$OUT/sprites.before.json"
cp "$ROOT/third_party/sprites.json" "$OLD_INDEX" 2>/dev/null || echo '{"sprites":{}}' >"$OLD_INDEX"
OLD_SPECIES="$(wc -l <"$SUB/PKHeX.Core/Resources/text/other/en/text_Species_en.txt" | tr -d ' ')"
OLD_FORMS="$(wc -l <"$SUB/PKHeX.Core/Resources/text/other/en/text_Forms_en.txt" | tr -d ' ')"
SUCCESS=0

restore() {
  [ "$SUCCESS" = 1 ] && return
  echo "sync_pkhex: failed; restoring $OLD" >&2
  git -C "$SUB" checkout --quiet --force "$OLD" || true
  cp "$OLD_INDEX" "$ROOT/third_party/sprites.json" 2>/dev/null || true
  "$ROOT/tool/export_sprites.sh" >/dev/null 2>&1 || true
  git -C "$ROOT" checkout --quiet -- third_party/sprites.json third_party/upstream.json 2>/dev/null || true
}
trap restore EXIT

log "fetch upstream"
git -C "$SUB" fetch --quiet origin
NEW="$(git -C "$SUB" rev-parse "${TARGET:-origin/master}^{commit}")"
git -C "$SUB" checkout --quiet --force "$NEW"
echo "   $OLD -> $NEW"

log "apply patches"
for p in "$ROOT"/third_party/patches/*.patch; do
  [ -e "$p" ] || continue
  git -C "$SUB" apply --check "$p" || die "patch no longer applies: $(basename "$p")"
  git -C "$SUB" apply "$p"
  echo "   $(basename "$p")"
done

log "check SDK"
TFM="$(sed -n 's:.*<TargetFramework>\(net[0-9.]*\)</TargetFramework>.*:\1:p' "$SUB/PKHeX.Core/PKHeX.Core.csproj" | head -1)"
NEED="${TFM#net}"
SDKS="$("$DOTNET" --list-sdks | cut -d' ' -f1)"
SDK="$(echo "$SDKS" | grep "^${NEED}\." | sort -V | tail -1 || true)"
[ -n "$SDK" ] || die "upstream targets $TFM; install .NET SDK $NEED (have: $(echo $SDKS))"
echo "   $TFM, SDK $SDK"

run_tests() { # name project [msbuild args]
  local name="$1" proj="$2" logf="$OUT/$1.log"; shift 2
  if ! "$DOTNET" test "$proj" -c Release "$@" >"$logf" 2>&1; then
    tail -30 "$logf" >&2
    die "$name tests failed (log: $logf)"
  fi
  grep -E "^(Passed|Failed)!" "$logf" | tail -1 | sed -E 's/.*Failed: *([0-9]+), Passed: *([0-9]+), Skipped: *([0-9]+).*/passed \2, failed \1, skipped \3/'
}

log "facade tests (includes fixture round-trips)"
ENGINE_RESULT="$(run_tests engine "$ROOT/engine/Goldpins.Engine.Tests")"
echo "   $ENGINE_RESULT"
log "facade tests, store edition"
echo "   $(run_tests engine-store "$ROOT/engine/Goldpins.Engine.Tests" -p:GoldpinsEdition=store)"
log "upstream PKHeX.Core tests"
UPSTREAM_RESULT="$(run_tests upstream "$SUB/Tests/PKHeX.Core.Tests")"
echo "   $UPSTREAM_RESULT"

log "export sprites"
"$ROOT/tool/export_sprites.sh" | tail -1

# Summary data.
list_sprites() { grep -oE '^    "[^"]+"' "$1" | tr -d ' "' | sort; }
comm -13 <(list_sprites "$OLD_INDEX") <(list_sprites "$ROOT/third_party/sprites.json") >"$OUT/sprites.added"
comm -23 <(list_sprites "$OLD_INDEX") <(list_sprites "$ROOT/third_party/sprites.json") >"$OUT/sprites.removed"
CHANGED="$(diff <(grep -E '^    "' "$OLD_INDEX" | sort) <(grep -E '^    "' "$ROOT/third_party/sprites.json" | sort) | grep -c '^>' || true)"
SPRITE_COUNT="$(list_sprites "$ROOT/third_party/sprites.json" | wc -l | tr -d ' ')"
NEW_SPECIES="$(wc -l <"$SUB/PKHeX.Core/Resources/text/other/en/text_Species_en.txt" | tr -d ' ')"
NEW_FORMS="$(wc -l <"$SUB/PKHeX.Core/Resources/text/other/en/text_Forms_en.txt" | tr -d ' ')"
RES_HASH="$(cd "$SUB/PKHeX.Core/Resources" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 cat | sha256)"
VERSION="$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$SUB/Directory.Build.props" | head -1)"
DATE="$(git -C "$SUB" show -s --format=%cI "$NEW")"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

cat >"$ROOT/third_party/upstream.json" <<JSON
{
  "repository": "https://github.com/kwsch/PKHeX",
  "commit": "$NEW",
  "commit_date": "$DATE",
  "version": "$VERSION",
  "license": "GPL-3.0-or-later",
  "target_framework": "$TFM",
  "dotnet_sdk": "$SDK",
  "synced_at": "$NOW",
  "tests": {
    "engine": "$ENGINE_RESULT",
    "upstream": "$UPSTREAM_RESULT"
  },
  "resources": {
    "core_sha256": "$RES_HASH",
    "species_lines": $NEW_SPECIES,
    "form_lines": $NEW_FORMS,
    "sprites": $SPRITE_COUNT
  }
}
JSON

{
  echo "# PKHeX sync $(git -C "$SUB" rev-parse --short "$OLD")..$(git -C "$SUB" rev-parse --short "$NEW")"
  echo
  echo "- Upstream version $VERSION, $TFM, SDK $SDK"
  echo "- Facade tests: $ENGINE_RESULT"
  echo "- Upstream tests: $UPSTREAM_RESULT"
  echo "- Species text lines: $OLD_SPECIES -> $NEW_SPECIES; form text lines: $OLD_FORMS -> $NEW_FORMS"
  echo "- Sprites: $SPRITE_COUNT total, $(wc -l <"$OUT/sprites.added" | tr -d ' ') added, $(wc -l <"$OUT/sprites.removed" | tr -d ' ') removed, $CHANGED added or changed"
  echo
  echo "## Upstream commits"
  echo
  if [ "$OLD" = "$NEW" ]; then echo "(none)"; else
    git -C "$SUB" log --no-merges --format='- %h %s' "$OLD..$NEW" | head -200
  fi
  if [ -s "$OUT/sprites.added" ]; then
    echo; echo "## Added sprites"; echo; sed 's/^/- /' "$OUT/sprites.added" | head -100
  fi
  if [ -s "$OUT/sprites.removed" ]; then
    echo; echo "## Removed sprites"; echo; sed 's/^/- /' "$OUT/sprites.removed" | head -100
  fi
} >"$OUT/summary.md"

SUCCESS=1
log "done: $OUT/summary.md"
