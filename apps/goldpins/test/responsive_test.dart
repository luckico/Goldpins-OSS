// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:goldpins/l10n/app_localizations.dart';
import 'package:goldpins/l10n/app_localizations_en.dart';
import 'package:goldpins/src/app.dart';
import 'package:goldpins/src/controls.dart';
import 'package:goldpins/src/game_theme.dart';
import 'package:goldpins/src/modules_view.dart';
import 'package:goldpins/src/save_view.dart';
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/sprite_pack.dart';
import 'package:goldpins/src/theme.dart';
import 'package:goldpins/src/widgets.dart';

final _sunMoon = File('../../third_party/PKHeX/Tests/PKHeX.Core.Tests/TestData/SM Project 802.main');

void main() {
  test('sprites share one whole-number scale per box size', () {
    const creature = Size(68, 56);
    // Box grid cell: the whole canvas fits at 1x only, so every creature is drawn at 1x.
    expect(SpriteImage.integerScale(creature, const Size(81, 67), 2), 1);
    // Editor header: 2x.
    expect(SpriteImage.integerScale(creature, const Size(144, 120), 2), 2);
    // Smaller than the canvas: scale down.
    expect(SpriteImage.integerScale(creature, const Size(56, 44), 2), isNull);
    expect(SpriteImage.nativeSize('bitem_1'), const Size(20, 20));
    expect(SpriteImage.nativeSize('b_25'), creature);
  });

  test('sprites are centred on their visible pixels', () {
    // 4x4 canvas with one opaque pixel block at (0..2, 2..4): bottom-left corner.
    final rgba = ByteData(4 * 4 * 4);
    for (final (x, y) in [(0, 2), (1, 2), (0, 3), (1, 3)]) {
      rgba.setUint8((y * 4 + x) * 4 + 3, 255);
    }
    final opaque = SpriteGeometryCache.opaqueBounds(rgba, 4, 4)!;
    expect(opaque, const Rect.fromLTRB(0, 2, 2, 4));
    // Moves right and up by one source pixel, times the draw scale.
    expect(SpriteImage.centringShift(const Size(4, 4), opaque, 2), const Offset(2, -2));
    expect(SpriteGeometryCache.opaqueBounds(ByteData(16), 2, 2), isNull);
  });

  testWidgets('centred sprites keep their size and aspect ratio in any box', (tester) async {
    await tester.runAsync(() => SpriteGeometryCache.load('b_1'));
    expect(SpritePack.loaded, isNotNull);
    expect(SpritePack.loaded!.contains('b_1'), isTrue);
    expect(const SpritePackImage('b_1'), const SpritePackImage('b_1'));
    expect(const SpritePackImage('b_1').hashCode, const SpritePackImage('b_1').hashCode);
    expect(const SpritePackImage('b_1'), isNot(const SpritePackImage('b_25')));
    for (final (box, expected) in [
      (const Size(144, 120), const Size(136, 112)), // whole-number 2x
      (const Size(90, 70), const Size(68, 56)), // 1x, box wider and taller than the canvas
      (const Size(90, 52), const Size(68 * 52 / 56, 52)), // scaled down, width must not stretch to 90
    ]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(width: box.width, height: box.height, child: const SpriteImage('b_1')),
          ),
        ),
      );
      final drawn = tester.getSize(find.byType(Image));
      expect(drawn.width, moreOrLessEquals(expected.width, epsilon: 0.01), reason: '$box');
      expect(drawn.height, moreOrLessEquals(expected.height, epsilon: 0.01), reason: '$box');
    }
  });

  test('text and control-boundary colours meet contrast minimums on every ground', () {
    double ratio(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
    }

    for (final pal in [GoldpinsPalette.light, GoldpinsPalette.dark]) {
      for (final ground in [pal.canvas, pal.surface, pal.surfaceMuted]) {
        // Body and caption text: 4.5:1 (WCAG AA).
        for (final text in [pal.ink, pal.inkSecondary, pal.inkMuted, pal.danger, pal.success, pal.shiny]) {
          expect(ratio(text, ground), greaterThanOrEqualTo(4.5), reason: '$text on $ground');
        }
      }
      // Selection lines: the brand line colour and every game's line colour read on paper (3:1).
      expect(ratio(pal.signalLine, pal.canvas), greaterThanOrEqualTo(3.0));
      for (final g in GameTheme.all) {
        final line = pal.withGame(g.color).signalLine;
        expect(ratio(line, pal.canvas), greaterThanOrEqualTo(3.0), reason: g.code);
        expect(ratio(line, pal.surface), greaterThanOrEqualTo(3.0), reason: g.code);
        // Game fill: its code text reads (black needs a light fill, 7:1; light text 4.5:1) and the fill
        // stands apart from the page.
        final game = pal.withGame(g.color);
        final dark = game.signalFg.computeLuminance() < 0.5;
        expect(ratio(game.signalFg, game.signal), greaterThanOrEqualTo(dark ? 7.0 : 4.5), reason: g.code);
        expect(ratio(game.signal, pal.canvas), greaterThanOrEqualTo(1.5), reason: g.code);
        expect(ratio(game.signal, pal.surface), greaterThanOrEqualTo(1.5), reason: g.code);
      }
      expect(ratio(pal.alertInk, pal.surface), greaterThanOrEqualTo(4.5));
      // Input and control outlines: 3:1 against the panel they sit on.
      expect(ratio(pal.hairlineStrong, pal.surface), greaterThanOrEqualTo(3.0));
      expect(ratio(pal.hairlineStrong, pal.canvas), greaterThanOrEqualTo(3.0));
    }
  });

  final l10n = AppLocalizationsEn();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('goldpins-resp-'));
  tearDown(() => tmp.deleteSync(recursive: true));

  const sizes = [Size(320, 568), Size(390, 844), Size(844, 390), Size(768, 1024), Size(1280, 800), Size(1920, 1080)];

  test('box column count grows with the available width', () {
    final counts = [
      for (final w in [280.0, 420.0, 600.0, 800.0, 1100.0, 1500.0]) boxGridColumns(w),
    ];
    for (var i = 1; i < counts.length; i++) {
      expect(counts[i], greaterThanOrEqualTo(counts[i - 1]));
    }
    expect(counts.first, lessThan(counts.last));
  });

  test('game themes: known versions get their own colour, unknown fall back by generation', () {
    expect(GameTheme.forGame('SN', 7).color, isNot(GameTheme.forGame('MN', 7).color));
    expect(GameTheme.forGame('???', 4).motif, GameMotif.rings);
    expect(GameTheme.forGame(null, 0).motif, GameMotif.grid);
  });

  test('withGame keeps text readable on both palettes', () {
    for (final base in [GoldpinsPalette.light, GoldpinsPalette.dark]) {
      for (final id in ['RD', 'GD', 'B', 'W', 'SL', 'Pt']) {
        final g = base.withGame(GameTheme.forGame(id, 1).color);
        final ratio = _contrast(g.signal, g.signalFg);
        expect(ratio, greaterThan(3.0), reason: id);
      }
    }
  });

  testWidgets('GameSaveCard aligns its close button flush to the top-right corner', (tester) async {
    await tester.pumpWidget(
      WidgetsApp(
        color: GoldpinsPalette.light.canvas,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        builder: (context, _) => Center(
          child: SizedBox(
            width: 340,
            child: GameSaveCard(
              game: GameTheme.forGame('MN', 7),
              title: 'Moon',
              system: '',
              generation: 7,
              meta: 'SM Project 802.main',
              footnote: 'Dec 5, 2026',
              enabled: true,
              onTap: () {},
              onRemove: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final cardRect = tester.getRect(find.byType(GameSaveCard));
    final closeRect = tester.getRect(find.byType(GoldpinsIconButton));
    expect(cardRect.right - closeRect.right, lessThanOrEqualTo(14.0));
    expect(closeRect.top - cardRect.top, lessThanOrEqualTo(14.0));
  });

  testWidgets('GoldpinsTooltip stays aligned to edge targets without drifting', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(600, 400);

    await tester.pumpWidget(
      WidgetsApp(
        color: GoldpinsPalette.light.canvas,
        builder: (context, _) => Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (_) => Stack(
                children: const [
                  Positioned(
                    right: 16,
                    top: 100,
                    child: GoldpinsTooltip(
                      message: 'Tip',
                      child: SizedBox(key: ValueKey('right-target'), width: 44, height: 36),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    bottom: 16,
                    child: GoldpinsTooltip(
                      message: 'Back',
                      child: SizedBox(key: ValueKey('bottom-left-target'), width: 36, height: 36),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    // Right-edge target: short tooltip centres directly under the target instead of drifting left.
    final rightTarget = tester.getRect(find.byKey(const ValueKey('right-target')));
    await mouse.moveTo(rightTarget.center);
    await tester.pump(const Duration(milliseconds: 450));
    final rightTip = tester.getRect(find.text('Tip'));
    expect((rightTip.center.dx - rightTarget.center.dx).abs(), lessThan(1.0));
    expect(rightTip.top, greaterThanOrEqualTo(rightTarget.bottom));

    // Bottom-left target: tooltip flips above the target and stays inside the left margin.
    final blTarget = tester.getRect(find.byKey(const ValueKey('bottom-left-target')));
    await mouse.moveTo(blTarget.center);
    await tester.pump(const Duration(milliseconds: 450));
    final blTip = tester.getRect(find.text('Back'));
    expect(blTip.left, greaterThanOrEqualTo(8.0));
    expect((blTip.center.dx - blTarget.center.dx).abs(), lessThan(12.0));
    expect(blTip.bottom, lessThanOrEqualTo(blTarget.top));
  });

  testWidgets('hub screens and save workspace lay out without overflow at all sizes', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final file = File(p.join(tmp.path, 'main'))..writeAsBytesSync(_sunMoon.readAsBytesSync());
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);

    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = sizes.first;
    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pumpAndSettle();

    for (final size in sizes) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      for (final label in [l10n.navModules, l10n.navCheats, l10n.navSettings]) {
        final nav = find.text(label);
        if (nav.evaluate().isEmpty) continue;
        await tester.tap(nav.first);
        if (label == l10n.navCheats) {
          await tester.pump(const Duration(milliseconds: 300));
        } else {
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: '$label at $size');
      }
    }

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    await tester.runAsync(() => c.openBytes(file.readAsBytesSync(), fileName: 'main', path: file.path));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    for (final size in sizes) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'workspace at $size');
      for (final label in [
        l10n.workspaceTabTrainer,
        l10n.dbTabEncounters,
        l10n.dbTabBatch,
        l10n.dbTabShowdown,
        l10n.workspaceTabBoxes,
      ]) {
        final tab = find.text(label);
        if (tab.evaluate().isEmpty) continue;
        await tester.tap(tab.first);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull, reason: '$label at $size');
      }
    }
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
