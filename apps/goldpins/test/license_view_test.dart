// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/license_view.dart';
import 'package:goldpins/src/theme.dart';

void main() {
  testWidgets('license list opens the full text and goes back', (tester) async {
    LicenseRegistry.addLicense(() async* {
      yield const LicenseEntryWithLineBreaks(['Goldpins'], 'full license text');
    });
    await tester.pumpWidget(
      GoldpinsTheme(
        palette: GoldpinsPalette.light,
        child: WidgetsApp(
          color: GoldpinsPalette.light.signal,
          localizationsDelegates: const [AppLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
          supportedLocales: const [Locale('en')],
          pageRouteBuilder: <T>(settings, builder) =>
              PageRouteBuilder<T>(pageBuilder: (context, _, _) => builder(context)),
          home: Builder(
            builder: (context) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showGoldpinsLicenses(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Goldpins'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('full license text'), findsOneWidget);
    await tester.tap(find.byType(Icon).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('full license text'), findsNothing);
    expect(find.text('Open-Source Licenses'), findsOneWidget);
  });
}
