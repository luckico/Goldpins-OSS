// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds Goldpins's and upstream's licenses to the system license page (About → View licenses).
void registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    final gpl = await rootBundle.loadString('assets/licenses/GPL-3.0.md');
    yield LicenseEntryWithLineBreaks(['Goldpins'], 'Copyright © 2026 Luckico LLC.\n\n$gpl');
    yield LicenseEntryWithLineBreaks([
      'PKHeX',
    ], 'Copyright © Kaphotics and contributors. https://github.com/kwsch/PKHeX\n\n$gpl');
    final pokespriteMit = await rootBundle.loadString('assets/licenses/pokesprite-MIT.txt');
    yield LicenseEntryWithLineBreaks(
      ['PKHeX sprites / pokesprite'],
      'Sprites come from PKHeX.Drawing.PokeSprite. Its shiny sprite collection is from pokesprite '
      '(https://github.com/msikma/pokesprite, MIT license); the Legends: Arceus sprites are from the '
      'National Pokédex Icon Dex project. Pokémon names and artwork belong to their respective owners '
      'and are not covered by the repository license.\n\n$pokespriteMit',
    );
    final pokeapi = await rootBundle.loadString('assets/licenses/PokeAPI-BSD-3-Clause.txt');
    yield LicenseEntryWithLineBreaks(['PokeAPI'], 'Move data, move and ability descriptions. https://pokeapi.co\n\n$pokeapi');
    yield const LicenseEntryWithLineBreaks(
      ['PokeAPI sprites'],
      'Badge images from https://github.com/PokeAPI/sprites (repository under CC0 1.0). '
      'Pokémon images © The Pokémon Company; used here as in-app data only.',
    );
    final ccBySa = await rootBundle.loadString('assets/licenses/CC-BY-SA-4.0.txt');
    yield LicenseEntryWithLineBreaks(
      ['libretro-database'],
      'Cheat codes from https://github.com/libretro/libretro-database, licensed CC BY-SA 4.0. '
      'Converted to a compact format: codes regrouped into lines, entries that need a value filled in removed. '
      'The converted data is provided under the same license.\n\n$ccBySa',
    );
    final symbols = await rootBundle.loadString('assets/licenses/Apache-2.0.txt');
    yield LicenseEntryWithLineBreaks(['Material Symbols'], 'https://github.com/google/material-design-icons\n\n$symbols');
    final dotnetMit = await rootBundle.loadString('assets/licenses/DOTNET-MIT.txt');
    final dotnetNotices = await rootBundle.loadString('assets/licenses/DOTNET-THIRD-PARTY-NOTICES.txt');
    yield LicenseEntryWithLineBreaks(
      ['.NET runtime (NativeAOT 10.0.15)'],
      'https://github.com/dotnet/runtime\n\n$dotnetMit\n\n$dotnetNotices',
    );
  });
}
