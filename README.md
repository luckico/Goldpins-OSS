# Goldpins

Cross-platform, 100% offline save editor powered by [PKHeX.Core](https://github.com/kwsch/PKHeX) (NativeAOT) and Flutter for **iOS, iPadOS, macOS (Apple Silicon), and Android**.

> **Read-only source repository.** External pull requests are closed automatically via `.github/workflows/close-prs.yml`.

## Highlights

- **100% Offline** — No account, telemetry, ads, or required network access. All sprites, game data, and cheat references ship inside the app.
- **Safe Save Write-Back** — Creates a timestamped backup in the same folder, writes to a temporary file, re-opens and verifies integrity, then atomically replaces the target.
- **Cross-Platform Native Engine** — Compiles `PKHeX.Core` to native libraries via .NET NativeAOT and bridges to Flutter over FFI.

## Building from Source

### Prerequisites

| Tool | Requirement |
| --- | --- |
| Flutter SDK | Dart `^3.14.0` (see `apps/goldpins/pubspec.yaml`) |
| .NET SDK | `10.0.404` / `net10.0` (see `third_party/upstream.json`) |
| Apple targets | Xcode on Apple Silicon macOS |
| Android target | Android SDK, NDK 28.x (`ANDROID_HOME` / `ANDROID_NDK_HOME`), JDK 17+ |

### 1. Initialize Submodule & Export Sprites

```sh
git submodule update --init --recursive
tool/export_sprites.sh
```

`tool/export_sprites.sh` exports sprites from `third_party/PKHeX` into `apps/goldpins/assets/sprites/` and matches the counts recorded in `third_party/sprites.json` and `third_party/upstream.json`.

### 2. Build NativeAOT Engine & Run Tests

`flutter test` loads the host macOS engine (`macos-arm64`), so build the host engine before running Dart/Flutter tests:

```sh
# Build NativeAOT engine libraries
tool/build_engine.sh macos      # or: ios | android | all

# Engine & upstream PKHeX.Core tests
dotnet test engine/Goldpins.Engine.Tests
dotnet test third_party/PKHeX/Tests/PKHeX.Core.Tests

# Localization check (12 languages)
dart run tool/check_l10n.dart

# FFI & app tests (requires host macOS engine)
(cd packages/goldpins_engine && flutter pub get && flutter test)
(cd apps/goldpins && flutter pub get && flutter analyze && flutter test)
```

Optional external save fixture tests are skipped unless local saves are supplied via `GOLDPINS_TEST_SAVES` or `GOLDPINS_REAL_SAVES`. See [fixtures/EXTERNAL_FIXTURES.md](fixtures/EXTERNAL_FIXTURES.md).

### 3. Platform Release Builds

Signing identities, Apple Team IDs, and Android keystores are supplied by the builder and are never stored in this repository.

#### macOS (Apple Silicon)

```sh
tool/build_engine.sh macos
cd apps/goldpins

# Unsigned local release build:
cfg=$(mktemp -d)
printf '%s\n' 'CODE_SIGNING_ALLOWED = NO' 'CODE_SIGNING_REQUIRED = NO' > "$cfg/unsigned.xcconfig"
XCODE_XCCONFIG_FILE="$cfg/unsigned.xcconfig" flutter build macos --release

# Signed archive (supply your own Apple Team ID):
flutter build macos --release --config-only
xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=macOS' -archivePath build/macos/Goldpins.xcarchive \
  DEVELOPMENT_TEAM="<YOUR_TEAM_ID>" -allowProvisioningUpdates archive
```

#### iOS / iPadOS

```sh
tool/build_engine.sh ios
cd apps/goldpins

# Unsigned verification build:
flutter build ios --release --no-codesign

# Signed IPA (configure DEVELOPMENT_TEAM first):
flutter build ipa --release --export-method app-store
```

#### Android (64-bit, 16 KB Page Aligned)

`apps/goldpins/android/app/build.gradle.kts` reads signing credentials from `GP_ANDROID_STORE_FILE`, `GP_ANDROID_STORE_PASSWORD`, `GP_ANDROID_KEY_ALIAS`, and `GP_ANDROID_KEY_PASSWORD` (or `apps/goldpins/android/key.properties`).

```sh
tool/build_engine.sh android
cd apps/goldpins

# Local APK (falls back to debug signing when release variables are unset):
flutter build apk --release

# Signed App Bundle:
GP_ANDROID_STORE_FILE=/path/to/upload.jks \
GP_ANDROID_STORE_PASSWORD=... \
GP_ANDROID_KEY_ALIAS=... \
GP_ANDROID_KEY_PASSWORD=... \
  flutter build appbundle --release
```

Verify 16 KB ELF LOAD alignment on all bundled `.so` files with `llvm-readelf -lW` and ZIP alignment with `zipalign -c -P 16 4`.

## License & Attribution

- **Goldpins** — **GPL-3.0-or-later** ([LICENSE](LICENSE)).
- **PKHeX / PKHeX.Core** (`third_party/PKHeX`, pinned in `third_party/upstream.json`) — GPL-3.0-or-later ([kwsch/PKHeX](https://github.com/kwsch/PKHeX)).
- **Sprites / pokesprite** — Shiny sprite packaging from [pokesprite](https://github.com/msikma/pokesprite) (MIT, `apps/goldpins/assets/licenses/pokesprite-MIT.txt`); Legends: Arceus icons from the National Pokédex Icon Dex project. Game names and artwork belong to their respective rights holders.
- **PokeAPI** (`third_party/pokeapi.json`) — Move data and descriptions from [PokeAPI/pokeapi](https://github.com/PokeAPI/pokeapi) (BSD-3-Clause, `apps/goldpins/assets/licenses/PokeAPI-BSD-3-Clause.txt`); badge images from [PokeAPI/sprites](https://github.com/PokeAPI/sprites) (repo CC0-1.0; artwork © The Pokémon Company).
- **libretro-database** (`third_party/cheats.json`) — Offline cheat code index from [libretro/libretro-database](https://github.com/libretro/libretro-database) (CC BY-SA 4.0, `apps/goldpins/assets/licenses/CC-BY-SA-4.0.txt`).
- **Material Symbols Sharp** (`apps/goldpins/assets/fonts/material-symbols/`) — Interface icons from [google/material-design-icons](https://github.com/google/material-design-icons) (Apache-2.0, `apps/goldpins/assets/licenses/Apache-2.0.txt`).
- **.NET Runtime (NativeAOT)** — MIT license and third-party notices from [dotnet/runtime](https://github.com/dotnet/runtime) (`apps/goldpins/assets/licenses/DOTNET-MIT.txt`, `DOTNET-THIRD-PARTY-NOTICES.txt`).
