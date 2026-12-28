// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/controls.dart';
import 'package:goldpins/src/keyboard_dismiss.dart';
import 'package:goldpins/src/theme.dart';

Future<void> pump(WidgetTester tester, {TextInputType? keyboardType}) async {
  tester.view.physicalSize = const Size(390, 760);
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
        builder: (context, child) => KeyboardDismiss(child: child!),
        home: ListView(
          children: [
            GoldpinsTextField(
              keyboardType: keyboardType,
              showClear: true,
              controller: TextEditingController(text: 'x'),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    ),
  );
}

bool focused(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

void main() {
  testWidgets('touch tap on blank space dismisses; tap inside the field box does not', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    expect(focused(tester), isTrue);

    // Clear button sits inside the field's box.
    await tester.tap(find.bySemanticsLabel('Clear'));
    await tester.pump();
    expect(focused(tester), isTrue);

    await tester.tapAt(const Offset(200, 600));
    await tester.pump();
    expect(focused(tester), isFalse);
  });

  testWidgets('vertical drag-scroll dismisses', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    // Short, slow drag: the field stays on screen, so only the scroll can have dismissed it.
    await tester.timedDragFrom(const Offset(200, 600), const Offset(0, -40), const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(focused(tester), isFalse);
  });

  testWidgets('iPhone number pad gets a Done bar above the keyboard', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await pump(tester, keyboardType: TextInputType.number);
      await tester.tap(find.byType(EditableText));
      await tester.pump();
      expect(find.text('Done'), findsNothing); // No keyboard yet.

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(find.text('Done'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(focused(tester), isFalse);
      expect(find.text('Done'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('Done bar only for iOS number pads and multi-line fields', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(KeyboardDismiss.wantsBar(keyboardType: TextInputType.number, multiline: false), isTrue);
    expect(
      KeyboardDismiss.wantsBar(keyboardType: const TextInputType.numberWithOptions(signed: true), multiline: false),
      isTrue,
    );
    expect(KeyboardDismiss.wantsBar(keyboardType: null, multiline: false), isFalse);
    expect(KeyboardDismiss.wantsBar(keyboardType: null, multiline: true), isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(KeyboardDismiss.wantsBar(keyboardType: TextInputType.number, multiline: false), isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
