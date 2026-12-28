# Goldpins App Icons

Goldpins uses a tactile industrial hardware aesthetic: a matte charcoal base, a 45° chamfered dark titanium cartridge body, and four brushed gold contact pins along the bottom recess.

Run `swift -O tool/render_app_icons.swift` from the repository root to regenerate all platform icon assets:

- **Apple (iOS / iPadOS / macOS)**: `apps/goldpins/branding/AppIcon.icon` — layered light, dark, and monochrome (Liquid Glass) compositions.
- **Android**: 5-density (`mdpi`–`xxxhdpi`) adaptive foregrounds, Material You monochrome layers, legacy rounded icons under `apps/goldpins/android/app/src/main/res/`, linear gradient `drawable/ic_launcher_background.xml`, and 512 px store artwork `apps/goldpins/branding/GooglePlay.png`.
- **Windows**: 11-frame (`16`–`256` px) `apps/goldpins/windows/runner/resources/app_icon.ico`.

Licensed under GPL-3.0-or-later.
