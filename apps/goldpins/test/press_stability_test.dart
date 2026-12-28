// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goldpins/l10n/app_localizations_en.dart';
import 'package:goldpins/src/app.dart';
import 'package:goldpins/src/controls.dart';
import 'package:goldpins/src/icons.dart';
import 'package:goldpins/src/session.dart';
import 'package:goldpins/src/theme.dart';

/// A button whose action makes the app busy for [busyFor], like save or open: during that time the
/// caller passes `onPressed: null`.
class _Harness extends StatefulWidget {
  const _Harness({required this.build});
  final Widget Function(VoidCallback? onPressed) build;

  /// How long the action keeps the app busy; shorter than [GoldpinsMetrics.holdDisabled].
  static const busyFor = Duration(milliseconds: 80);

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  bool busy = false;

  void _act() {
    setState(() => busy = true);
    Timer(_Harness.busyFor, () => setState(() => busy = false));
  }

  @override
  Widget build(BuildContext context) => widget.build(busy ? null : _act);
}

/// Every fill colour drawn inside [finder]'s subtree, in paint order.
List<Color?> _fills(WidgetTester tester, Finder finder) => [
  for (final e in tester.widgetList<Container>(find.descendant(of: finder, matching: find.byType(Container))))
    switch (e.decoration) {
      final ShapeDecoration d => d.color,
      final BoxDecoration d => d.color,
      _ => e.color,
    },
];

Future<void> _expectSteadyThroughClick(WidgetTester tester, Widget subject, Finder target) async {
  for (final palette in [GoldpinsPalette.light, GoldpinsPalette.dark]) {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GoldpinsTheme(
          palette: palette,
          child: Center(child: _Harness(build: (onPressed) => _wrap(subject, onPressed))),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await tester.pump();
    final resting = _fills(tester, target);
    await mouse.moveTo(tester.getCenter(target));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16)); // hover appears and its fade finishes
    }
    final settled = _fills(tester, target);
    // The hover highlight must really be on, or the checks below would prove nothing.
    expect(settled, isNot(resting), reason: 'hover did not take effect');

    final seen = <List<Color?>>[];
    await mouse.down(tester.getCenter(target));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(_fills(tester, target));
    }
    await mouse.up();
    // The action runs and the app is busy for a moment, then idle again; record every frame.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(_fills(tester, target));
    }
    for (final (i, f) in seen.indexed) {
      expect(f, settled, reason: 'frame $i (${palette.isDark ? 'dark' : 'light'}): fill changed during a click');
    }
    await mouse.removePointer();
  }
}

Widget _wrap(Widget subject, VoidCallback? onPressed) => switch (subject) {
  GoldpinsButton b => GoldpinsButton(label: b.label, icon: b.icon, variant: b.variant, onPressed: onPressed),
  GoldpinsIconButton b => GoldpinsIconButton(icon: b.icon, tooltip: b.tooltip, onPressed: onPressed),
  GoldpinsSwitch b => GoldpinsSwitch(value: b.value, onChanged: onPressed == null ? null : (_) => onPressed()),
  _ => subject,
};

void main() {
  for (final variant in GoldpinsButtonVariant.values) {
    testWidgets('button ($variant) keeps its fill through press, release and a brief busy state', (tester) async {
      await _expectSteadyThroughClick(
        tester,
        GoldpinsButton(label: 'Save', icon: GoldpinsIcons.save, variant: variant, onPressed: () {}),
        find.byType(GoldpinsButton),
      );
    });
  }

  testWidgets('icon button keeps its fill through press, release and a brief busy state', (tester) async {
    await _expectSteadyThroughClick(
      tester,
      GoldpinsIconButton(icon: GoldpinsIcons.undo, tooltip: 'Undo', onPressed: () {}),
      find.byType(GoldpinsIconButton),
    );
  });

  testWidgets('switch keeps its track through press, release and a brief busy state', (tester) async {
    await _expectSteadyThroughClick(
      tester,
      GoldpinsSwitch(value: false, onChanged: (_) {}),
      find.byType(GoldpinsSwitch),
    );
  });

  testWidgets('a state change shows its new fill at once instead of fading through grey', (tester) async {
    Widget box(bool selected) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: HoverBox(
          state: selected,
          width: 40,
          height: 20,
          decoration: BoxDecoration(color: selected ? const Color(0xFFFFFFFF) : const Color(0x00000000)),
        ),
      ),
    );
    await tester.pumpWidget(box(true));
    await tester.pumpWidget(box(false));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_fills(tester, find.byType(HoverBox)), [const Color(0x00000000)]);
  });

  testWidgets('the sidebar row that loses the selection never shows an in-between fill', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);
    final c = (await tester.runAsync(SessionController.start))!;
    addTearDown(c.dispose);
    await tester.pumpWidget(GoldpinsApp(controller: c));
    await tester.pumpAndSettle();
    final l10n = AppLocalizationsEn();
    Finder row(String label) => find.ancestor(of: find.text(label), matching: find.byType(HoverBox)).first;

    final selectedFill = _fills(tester, row(l10n.navModules));
    final restingFill = _fills(tester, row(l10n.navSettings));
    await tester.tap(row(l10n.navSettings));
    final seen = <List<Color?>>[];
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      seen.add(_fills(tester, row(l10n.navModules)));
    }
    expect(seen.last, restingFill);
    for (final (i, f) in seen.indexed) {
      expect(f, anyOf(equals(selectedFill), equals(restingFill)), reason: 'frame $i: in-between fill $f');
    }
  });
}
