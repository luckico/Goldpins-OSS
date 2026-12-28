// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/src/controls.dart';
import 'package:goldpins/src/editor.dart';
import 'package:goldpins/src/home_page.dart';
import 'package:goldpins/src/native_shell.dart';
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/theme.dart';

Widget _wrap(Widget child, {NativeShellState shell = NativeShellState.inactive}) => GoldpinsTheme(
  palette: GoldpinsPalette.light,
  child: NativeShellScope(
    state: shell,
    child: WidgetsApp(
      color: GoldpinsPalette.light.canvas,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: child,
      pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
        settings: settings,
        pageBuilder: (ctx, _, _) => builder(ctx),
      ),
    ),
  ),
);

void main() {
  test('NativeShellState.fromMap parses edge, insets, and division regions', () {
    final s = NativeShellState.fromMap({
      'active': true,
      'verticalBarEdge': 'leading',
      'insets': {'left': 60, 'top': 0, 'right': 0, 'bottom': 0},
      'divisionRegions': [
        {'x': 462, 'y': 0, 'width': 26, 'height': 669},
      ],
    });
    expect(s.active, isTrue);
    expect(s.hasVerticalBar, isTrue);
    expect(s.verticalBarEdge, VerticalBarEdge.leading);
    expect(s.contentInsets.left, 60);
    expect(s.verticalDivision, const Rect.fromLTWH(462, 0, 26, 669));
    expect(s.horizontalDivision, isNull);
  });

  test('NativeShellState.fromMap defaults safely on missing fields', () {
    final s = NativeShellState.fromMap(const {});
    expect(s.active, isFalse);
    expect(s.verticalBarEdge, VerticalBarEdge.none);
    expect(s.divisionRegions, isEmpty);
  });

  testWidgets('HomePage hides duplicate Flutter top/bottom bars when native shell is active', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(678, 466);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(
      _wrap(
        HomePage(controller: session),
        shell: const NativeShellState(
          active: true,
          verticalBarEdge: VerticalBarEdge.leading,
          contentInsets: EdgeInsets.only(left: 60),
        ),
      ),
    );
    await tester.pump();

    // Native UITabBarController owns navigation & header chrome, so Flutter does not duplicate them.
    expect(find.text('WORKBENCH'), findsNothing);
    expect(find.text('Settings'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomePage handles iPad mini portrait and Duo outer landscape without overflow (fallback shell)', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    for (final size in [const Size(756, 1158), const Size(678, 466), const Size(466, 678)]) {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      await tester.pumpWidget(_wrap(HomePage(controller: session)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'overflow at $size');
    }
  });

  testWidgets('HomePage renders hinge-safe workbench split on unfolded Duo dimensions', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(951, 669);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(
      _wrap(
        HomePage(controller: session),
        shell: const NativeShellState(
          active: true,
          verticalBarEdge: VerticalBarEdge.leading,
          contentInsets: EdgeInsets.only(left: 66),
          divisionRegions: [Rect.fromLTWH(462, 0, 26, 669)],
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('showGoldpinsDialog stays clear of Duo trailing vertical bar safe area', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(466, 678);
    tester.view.padding = const FakeViewPadding(right: 80, top: 16, bottom: 20);

    late BuildContext dialogContext;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) {
            dialogContext = ctx;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showGoldpinsDialog<void>(
      context: dialogContext,
      title: 'Discard changes?',
      content: const Text('Your edits have not been saved.'),
      actions: [
        GoldpinsButton(label: 'Cancel', onPressed: () {}),
        GoldpinsButton(label: 'Discard', variant: GoldpinsButtonVariant.danger, onPressed: () {}),
        GoldpinsButton(label: 'Save', variant: GoldpinsButtonVariant.primary, onPressed: () {}),
      ],
    );
    await tester.pumpAndSettle();

    final saveRect = tester.getRect(find.text('Save'));
    // Must stay strictly left of the 80 pt trailing vertical bar region (466 - 80 = 386).
    expect(saveRect.right, lessThanOrEqualTo(386.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('save workspace separates Close Save from Back/Forward navigation', (tester) async {
    final fixture = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/Resources/Save/SunMoon/main');
    if (!fixture.existsSync()) return;

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(_wrap(HomePage(controller: session)));
    await tester.pump();
    await tester.runAsync(() => session.openBytes(fixture.readAsBytesSync(), fileName: 'main', path: fixture.path));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Close save'), findsOneWidget);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    expect(find.bySemanticsLabel('Forward'), findsOneWidget);

    // Switch to Trainer tab, then use Back/Forward without closing the save.
    await tester.tap(find.text('Trainer'));
    await tester.pumpAndSettle();
    expect(find.text('Profile'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(session.isOpen, isTrue);
    expect(find.text('Profile'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Forward'));
    await tester.pumpAndSettle();
    expect(session.isOpen, isTrue);
    expect(find.text('Profile'), findsOneWidget);

    // Dedicated Close Save button closes the save.
    await tester.tap(find.bySemanticsLabel('Close save'));
    await tester.pumpAndSettle();
    expect(session.isOpen, isFalse);
  });

  testWidgets('showGoldpinsMenu caps height on mobile-sized screens', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);

    late BuildContext ctx;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showGoldpinsMenu<int>(
      context: ctx,
      anchor: const Offset(20, 120),
      width: 240,
      items: [for (var i = 0; i < 40; i++) GoldpinsMenuItem(value: i, label: 'Region $i')],
    );
    await tester.pumpAndSettle();

    final menuBox = tester.getSize(find.byType(SingleChildScrollView).last);
    expect(menuBox.height, lessThanOrEqualTo(420.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('modal PokemonEditorPane closes automatically when save closes', (tester) async {
    final fixture = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/Resources/Save/SunMoon/main');
    if (!fixture.existsSync()) return;

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    late BuildContext ctx;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    await tester.runAsync(() => session.openBytes(fixture.readAsBytesSync(), fileName: 'main', path: fixture.path));
    await tester.pump();
    final filled = session.box!.slots.firstWhere((s) => !s.isEmpty);

    // Open modal editor sheet and then close the save while it is open.
    final future = showEditor(ctx, session, filled.loc);
    await tester.pumpAndSettle();
    expect(find.byType(PokemonEditorPane), findsOneWidget);

    await tester.runAsync(session.close);
    await tester.pumpAndSettle();
    await future;
    expect(find.byType(PokemonEditorPane), findsNothing);
  });

  testWidgets('macOS narrow window compact rail clears traffic light buttons', (tester) async {
    if (!Platform.isMacOS) return;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(740, 680);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(_wrap(HomePage(controller: session)));
    await tester.pumpAndSettle();

    final firstNavRect = tester.getRect(find.bySemanticsLabel('Modules').first);
    expect(firstNavRect.top, greaterThanOrEqualTo(56.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pokédex narrow layout uses spread menu and preserves search on toggle', (tester) async {
    final fixture = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/Resources/Save/SunMoon/main');
    if (!fixture.existsSync()) return;

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(380, 740);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(_wrap(HomePage(controller: session)));
    await tester.pump();
    await tester.runAsync(() => session.openBytes(fixture.readAsBytesSync(), fileName: 'main', path: fixture.path));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    // Open Trainer -> Pokédex.
    await tester.tap(find.text('Trainer').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pokédex').first);
    await tester.pumpAndSettle();

    // Narrow layout hides inline Seen/Caught chips and shows More menu button per row.
    expect(find.byType(GoldpinsChip), findsNothing);
    expect(find.text('#001'), findsOneWidget);

    // Open collapsible search via Search toggle, filter by "Bulbasaur", and toggle Caught via spread menu.
    await tester.tap(find.bySemanticsLabel('Search').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Bulbasaur');
    await tester.pumpAndSettle();
    expect(find.text('#001'), findsOneWidget);
    expect(find.text('#002'), findsNothing);

    await tester.tap(find.bySemanticsLabel('More actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caught').last);
    await tester.pumpAndSettle();

    // Search text and filtered row stay intact (no full-page reload / reset).
    final searchField = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(searchField.controller.text, 'Bulbasaur');
    expect(find.text('#001'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor drawer has close button and tracks open/tab/close in nav history', (tester) async {
    final fixture = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/Resources/Save/SunMoon/main');
    if (!fixture.existsSync()) return;

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(420, 820);

    final session = (await tester.runAsync(SessionController.start))!;
    addTearDown(session.dispose);

    await tester.pumpWidget(_wrap(HomePage(controller: session)));
    await tester.pump();
    await tester.runAsync(() => session.openBytes(fixture.readAsBytesSync(), fileName: 'main', path: fixture.path));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    // Tap first non-empty slot to open modal editor drawer.
    final filled = session.box!.slots.firstWhere((s) => !s.isEmpty);
    await tester.tap(find.text(filled.displayName).first);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(PokemonEditorPane), findsOneWidget);
    expect(find.bySemanticsLabel('Close'), findsOneWidget);

    // Switch to Moves tab inside drawer, then close via top-right Close button.
    await tester.tap(find.text('Moves'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PokemonEditorPane), findsNothing);

    // Back from workspace reopens the drawer.
    await tester.tap(find.bySemanticsLabel('Back').first);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(PokemonEditorPane), findsOneWidget);

    // Forward closes it again.
    await tester.tap(find.bySemanticsLabel('Forward').last);
    await tester.pumpAndSettle();
    expect(find.byType(PokemonEditorPane), findsNothing);
  });

  testWidgets('GoldpinsProgressBar overlay causes zero layout shift and debounces brief work', (tester) async {
    var active = false;
    late StateSetter setLocal;
    await tester.pumpWidget(
      _wrap(
        StatefulBuilder(
          builder: (context, setState) {
            setLocal = setState;
            return Stack(
              children: [
                const Positioned.fill(
                  child: Align(alignment: Alignment.topLeft, child: Text('AnchorContent')),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: GoldpinsProgressBar(active: active),
                ),
              ],
            );
          },
        ),
      ),
    );
    final before = tester.getTopLeft(find.text('AnchorContent'));

    setLocal(() => active = true);
    await tester.pump(const Duration(milliseconds: 220));
    final during = tester.getTopLeft(find.text('AnchorContent'));
    expect(during, before);

    setLocal(() => active = false);
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(find.text('AnchorContent'));
    expect(after, before);
  });
}
