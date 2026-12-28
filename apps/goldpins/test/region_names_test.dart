// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/cheats/cheat_library.dart';
import 'package:goldpins/src/cheats/region_names.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every region in the pack has a name in every language', () async {
    final library = CheatLibrary();
    final regions = <String>{
      for (final s in CheatSystemId.values)
        for (final g in await library.games(s)) ...g.regions,
    };
    expect(regions, contains('USA'));
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final r in regions) {
        expect(l10n.cheatsRegionName(r.toLowerCase()), isNotEmpty, reason: '$r in $locale');
      }
    }
    expect(regionName(await AppLocalizations.delegate.load(const Locale('zh')), 'USA'), '美国');
  });
}
