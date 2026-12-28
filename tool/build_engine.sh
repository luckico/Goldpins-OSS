#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Compile Goldpins.Engine (with upstream PKHeX.Core) to a native library with NativeAOT.
#
#   tool/build_engine.sh macos|ios|android|windows|all [full|store]   (default: full)
#
# store: App Store and Google Play builds, without Nintendo Switch games.
#
# Output: packages/goldpins_engine/native/<target>/<library>, consumed by the package's build hook.
# Trim/AOT warnings: build/engine/<target>.log (count printed at the end).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/engine/Goldpins.Engine"
OUT_ROOT="$ROOT/packages/goldpins_engine/native"
LOG_DIR="$ROOT/build/engine"
DOTNET="${DOTNET:-$(command -v dotnet || echo "$HOME/.dotnet/dotnet")}"
NAME=goldpins_engine
EDITION="${2:-full}"

die() { echo "build_engine: $*" >&2; exit 1; }
[ -x "$DOTNET" ] || die "dotnet not found. Install the SDK listed in third_party/upstream.json."
case "$EDITION" in full|store) ;; *) die "edition must be full or store, not '$EDITION'." ;; esac
mkdir -p "$LOG_DIR"

find_ndk() {
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  if [ -z "$sdk" ]; then
    for c in "$HOME/Library/Android/sdk" /opt/homebrew/share/android-commandlinetools "$HOME/Android/Sdk"; do
      [ -d "$c/ndk" ] && sdk="$c" && break
    done
  fi
  local ndk="${ANDROID_NDK_HOME:-}"
  [ -n "$ndk" ] || ndk="$(ls -d "$sdk"/ndk/* 2>/dev/null | sort -V | tail -1)"
  [ -d "$ndk" ] || die "Android NDK not found. Set ANDROID_NDK_HOME."
  echo "$ndk"
}

# publish <target> <rid> <library file> [extra msbuild args...]
publish() {
  local target="$1" rid="$2" lib="$3"; shift 3
  local stage="$ROOT/build/engine/$target"
  local log="$LOG_DIR/$target.log"
  echo "== $target ($rid, $EDITION edition)"
  rm -rf "$stage"
  if ! "$DOTNET" publish "$PROJECT" -c Release -r "$rid" \
      -p:PublishAot=true -p:NativeLib=Shared -p:StripSymbols=true -p:GoldpinsEdition="$EDITION" \
      -o "$stage" "$@" >"$log" 2>&1; then
    tail -40 "$log" >&2
    die "$target failed (full log: $log)"
  fi
  local built
  built="$(ls "$stage"/$NAME.{dylib,so,dll} 2>/dev/null | head -1 || true)"
  [ -f "$built" ] || die "$target produced no library (log: $log)"
  mkdir -p "$OUT_ROOT/$target"
  rm -f "$OUT_ROOT/$target"/*
  cp "$built" "$OUT_ROOT/$target/$lib"
  local warnings
  warnings="$(grep -oE 'warning IL[0-9]+' "$log" | sort -u | wc -l | tr -d ' ')"
  echo "   $(du -h "$OUT_ROOT/$target/$lib" | cut -f1)  $OUT_ROOT/$target/$lib  (distinct trim/AOT warning codes: $warnings)"
}

build_macos() {
  [ "$(uname)" = Darwin ] || die "macos must be built on macOS."
  publish macos-arm64 osx-arm64 "lib$NAME.dylib"
}

build_ios() {
  [ "$(uname)" = Darwin ] || die "ios must be built on macOS."
  publish ios-arm64 ios-arm64 "lib$NAME.dylib" -p:PublishAotUsingRuntimePack=true
  publish ios-sim-arm64 iossimulator-arm64 "lib$NAME.dylib" -p:PublishAotUsingRuntimePack=true
}

build_android() {
  local ndk bin
  ndk="$(find_ndk)"
  bin="$(ls -d "$ndk"/toolchains/llvm/prebuilt/*/bin | head -1)"
  # API 30 = Android 11, the minimum supported version. The android-* runtime (not linux-bionic) uses
  # the platform's Java crypto instead of OpenSSL, which Android does not ship.
  for pair in "android-arm64:android-arm64:aarch64" "android-x64:android-x64:x86_64"; do
    IFS=: read -r target rid triple <<<"$pair"
    publish "$target" "$rid" "lib$NAME.so" \
      -p:PublishAotUsingRuntimePack=true -p:DisableUnsupportedError=true \
      -p:CppCompilerAndLinker="$bin/$triple-linux-android30-clang" \
      -p:ObjCopyName="$bin/llvm-objcopy"
  done
  # Java helper classes the crypto layer looks up through JNI; bundled by the package's Android plugin.
  mkdir -p "$OUT_ROOT/android"
  cp "$ROOT/build/engine/android-arm64/libSystem.Security.Cryptography.Native.Android.jar" "$OUT_ROOT/android/"
}

build_windows() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) publish windows-x64 win-x64 "$NAME.dll" ;;
    *) die "windows must be built on Windows (NativeAOT cannot cross-compile to Windows)." ;;
  esac
}

case "${1:-}" in
  macos) build_macos ;;
  ios) build_ios ;;
  android) build_android ;;
  windows) build_windows ;;
  all) build_macos; build_ios; build_android ;;
  *) echo "usage: $0 macos|ios|android|windows|all [full|store]" >&2; exit 2 ;;
esac
