// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';

void main() {
  test('every language states that Goldpins is unofficial', () async {
    final seen = <String>{};
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(locale);
      expect(l10n.aboutUnofficial, isNotEmpty, reason: '$locale');
      seen.add(l10n.aboutUnofficial);
    }
    // Both Spanish variants share one text.
    expect(seen.length, AppLocalizations.supportedLocales.length - 1);
  });
}
