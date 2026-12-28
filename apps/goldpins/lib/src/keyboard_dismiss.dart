// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import 'controls.dart';
import 'theme.dart';

/// Ways to put the on-screen keyboard away on touch devices, where there is no click-away:
/// a tap on blank space ([KeyboardTapOutside]), a vertical drag-scroll, or the Done bar that
/// iPhone number pads (which have no return key) and multi-line fields get above the keyboard.
class KeyboardDismiss extends StatelessWidget {
  const KeyboardDismiss({super.key, required this.child});

  final Widget child;

  static const double barHeight = 44;

  /// Focus node of the field that wants the Done bar, if any.
  static final ValueNotifier<FocusNode?> barOwner = ValueNotifier(null);

  /// Whether a field with these settings needs the Done bar on this platform.
  static bool wantsBar({TextInputType? keyboardType, required bool multiline}) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    return multiline || keyboardType?.index == TextInputType.number.index;
  }

  static void dismiss() => FocusManager.instance.primaryFocus?.unfocus();

  bool _onScrollStart(ScrollStartNotification n) {
    final drag = n.dragDetails;
    if (drag == null || drag.kind != ui.PointerDeviceKind.touch) return false;
    if (n.metrics.axis != Axis.vertical) return false;
    // Scrolling inside a multi-line field moves its text, not the page.
    if (n.context?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final focus = FocusManager.instance.primaryFocus;
    // A text field's node belongs to the Focus inside its EditableText.
    if (focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) focus!.unfocus();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollStartNotification>(
      onNotification: _onScrollStart,
      child: ValueListenableBuilder<FocusNode?>(
        valueListenable: barOwner,
        builder: (context, owner, _) {
          final mq = MediaQuery.of(context);
          final show = owner != null && mq.viewInsets.bottom > 0 && mq.size.shortestSide < 600;
          if (!show) return child;
          return Stack(
            children: [
              // Content lays out as if the keyboard were a bar taller, so the focused field stays visible.
              MediaQuery(
                data: mq.copyWith(viewInsets: mq.viewInsets.copyWith(bottom: mq.viewInsets.bottom + barHeight)),
                child: child,
              ),
              Positioned(left: 0, right: 0, bottom: mq.viewInsets.bottom, child: const _DoneBar()),
            ],
          );
        },
      ),
    );
  }
}

class _DoneBar extends StatelessWidget {
  const _DoneBar();

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final l10n = AppLocalizations.of(context);
    // Same tap group as the fields, so pressing Done is not also a tap outside.
    return TextFieldTapRegion(
      child: Container(
        height: KeyboardDismiss.barHeight,
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          border: Border(top: BorderSide(color: p.hairline)),
        ),
        alignment: Alignment.centerRight,
        child: TactilePress(
          onTap: KeyboardDismiss.dismiss,
          borderRadius: BorderRadius.zero,
          semanticLabel: l10n.done,
          builder: (context, _, pressed, _) => Container(
            height: KeyboardDismiss.barHeight,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            child: Text(
              l10n.done,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pressed ? p.inkMuted : p.accent),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap-outside handling for one field: a mouse click away unfocuses at once (desktop
/// behaviour); a touch unfocuses on lift, and only if the finger did not move, so drags
/// on sliders or boxes and long presses keep the keyboard.
class KeyboardTapOutside {
  KeyboardTapOutside(this.focus);

  final FocusNode focus;
  Offset? _touchDown;

  void onDown(PointerDownEvent e) {
    switch (e.kind) {
      case ui.PointerDeviceKind.touch:
        _touchDown = e.position;
      case ui.PointerDeviceKind.trackpad:
        break;
      default:
        focus.unfocus();
    }
  }

  void onUp(PointerUpEvent e) {
    final down = _touchDown;
    _touchDown = null;
    if (e.kind != ui.PointerDeviceKind.touch || down == null) return;
    if ((e.position - down).distance <= kTouchSlop) focus.unfocus();
  }
}
