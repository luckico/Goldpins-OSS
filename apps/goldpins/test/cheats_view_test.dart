// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/cheats/cheat_library.dart';
import 'package:goldpins/src/cheats/cheats_view.dart';
import 'package:goldpins/src/theme.dart';

class _Library extends CheatLibrary {
  @override
  Future<List<CheatGame>> games(CheatSystemId system) async => [
    for (final (name, title, region) in [('Alpha (USA)', 'Alpha', 'USA'), ('Beta (Japan)', 'Beta', 'Japan')])
      CheatGame.fromJson({'n': name, 't': title, 'r': region, 'c': 2, 'o': 0, 'l': 0}),
  ];

  @override
  Future<List<CheatList>> lists(CheatSystemId system, CheatGame game) async => [
    (source: '', cheats: [(name: 'Money', code: '00000000 00000001'), (name: 'Health', code: '00000002 00000003')]),
  ];
}

Future<void> pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GoldpinsTheme(
      palette: GoldpinsPalette.light,
      child: WidgetsApp(
        color: GoldpinsPalette.light.signal,
        localizationsDelegates: const [AppLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
        supportedLocales: const [Locale('en')],
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(pageBuilder: (context, _, _) => builder(context)),
        home: CheatsView(library: _Library()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (label, size) in [('wide', const Size(1100, 700)), ('narrow', const Size(390, 760))]) {
    testWidgets('$label: search games, open one, search its cheats', (tester) async {
      await pump(tester, size);
      expect(find.text('2 games'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'beta');
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsNothing);
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(find.text('Money'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).last, 'heal');
      await tester.pumpAndSettle();
      expect(find.text('Money'), findsNothing);
      expect(find.text('Health'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
