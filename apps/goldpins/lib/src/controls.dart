// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'industrial.dart';
import 'theme.dart';
import 'icons.dart';
import 'keyboard_dismiss.dart';

enum GoldpinsButtonVariant { primary, secondary, ghost, danger, onDark }

enum GoldpinsControlSize { sm, md, lg }

double _controlHeight(GoldpinsControlSize size) => switch (size) {
  GoldpinsControlSize.sm => GoldpinsMetrics.controlSm,
  GoldpinsControlSize.md => GoldpinsMetrics.controlMd,
  GoldpinsControlSize.lg => GoldpinsMetrics.controlLg,
};

/// Tactile, ripple-free interactive wrapper providing hover luminance, press scale,
/// and keyboard focus ring. Respects `MediaQuery.disableAnimations`.
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.onTap,
    required this.builder,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.borderRadius = const BorderRadius.all(Radius.circular(GoldpinsMetrics.radiusSm)),
    this.pressScale = 0.985,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
    this.semanticButton = true,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;
  final Widget Function(BuildContext context, bool hovered, bool pressed, bool focused) builder;
  final BorderRadius borderRadius;
  final double pressScale;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? semanticLabel;
  final bool semanticButton;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _hovered = false;
  Timer? _hoverTimer;

  /// Enabled as drawn: lags [_enabled] by [GoldpinsMetrics.holdDisabled] when turning off, so a brief
  /// busy state never drops the hover highlight.
  late bool _shownEnabled = widget.onTap != null;
  Timer? _holdTimer;

  @override
  void didUpdateWidget(TactilePress old) {
    super.didUpdateWidget(old);
    if (_enabled) {
      _holdTimer?.cancel();
      _holdTimer = null;
      _shownEnabled = true;
    } else {
      _pressed = false;
      if (_shownEnabled && _holdTimer == null) {
        _holdTimer = Timer(GoldpinsMetrics.holdDisabled, () {
          _holdTimer = null;
          if (mounted && !_enabled) setState(() => _shownEnabled = false);
        });
      }
    }
  }

  void _setHover(bool v) {
    _hoverTimer?.cancel();
    if (!v) {
      if (_hovered) setState(() => _hovered = false);
      return;
    }
    _hoverTimer = Timer(GoldpinsMetrics.hoverDelay, () {
      if (mounted) setState(() => _hovered = true);
    });
  }

  @override
  void dispose() {
    _hoverTimer?.cancel();
    _holdTimer?.cancel();
    super.dispose();
  }

  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    // Hover is the pointer being over the control, tracked here rather than through the focus system:
    // that one reports "not hovered" whenever the control is briefly disabled or the highlight mode
    // changes on a click, which made fills blink.
    return Semantics(
      button: widget.semanticButton,
      enabled: _enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => _setHover(true),
        onExit: (_) => _setHover(false),
        child: FocusableActionDetector(
          enabled: _enabled,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap?.call();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress == null
                ? null
                : () {
                    if (_pressed) setState(() => _pressed = false);
                    widget.onLongPress!();
                  },
            onSecondaryTapDown: widget.onSecondaryTapDown,
            child: AnimatedScale(
              scale: (_pressed && _enabled && !reduced) ? widget.pressScale : 1.0,
              duration: reduced ? Duration.zero : const Duration(milliseconds: 90),
              curve: Curves.easeOutCubic,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: widget.borderRadius,
                  border: _focused && _enabled ? Border.all(color: p.accent, width: GoldpinsMetrics.strokeFocus) : null,
                ),
                child: widget.builder(context, _hovered && _shownEnabled, _pressed && _enabled, _focused && _enabled),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds [builder] with an enabled flag that turns off only after [GoldpinsMetrics.holdDisabled].
/// Use it for anything whose look depends on being enabled and that is disabled while the app is busy,
/// so a quick action never makes it blink.
class HoldEnabled extends StatefulWidget {
  const HoldEnabled({super.key, required this.enabled, required this.builder});

  final bool enabled;
  final Widget Function(BuildContext context, bool enabled) builder;

  @override
  State<HoldEnabled> createState() => _HoldEnabledState();
}

class _HoldEnabledState extends State<HoldEnabled> {
  late bool _shown = widget.enabled;
  Timer? _timer;

  @override
  void didUpdateWidget(HoldEnabled old) {
    super.didUpdateWidget(old);
    if (widget.enabled) {
      _timer?.cancel();
      _timer = null;
      _shown = true;
    } else if (_shown && _timer == null) {
      _timer = Timer(GoldpinsMetrics.holdDisabled, () {
        _timer = null;
        if (mounted && !widget.enabled) setState(() => _shown = false);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shown);
}

/// A box whose fill fades only for hover. When [state] changes (selected, active, on) the new look
/// appears at once: a fade between a selected fill and a clear one passes through grey and reads as a
/// flash on the row that loses the selection.
class HoverBox extends StatefulWidget {
  const HoverBox({
    super.key,
    required this.state,
    this.decoration,
    this.color,
    this.width,
    this.height,
    this.padding,
    this.constraints,
    this.alignment,
    this.child,
  });

  final Object? state;
  final Decoration? decoration;
  final Color? color;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final AlignmentGeometry? alignment;
  final Widget? child;

  @override
  State<HoverBox> createState() => _HoverBoxState();
}

class _HoverBoxState extends State<HoverBox> {
  late Object? _state = widget.state;

  @override
  Widget build(BuildContext context) {
    final changed = widget.state != _state;
    _state = widget.state;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedContainer(
      duration: changed || reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
      decoration: widget.decoration,
      color: widget.color,
      width: widget.width,
      height: widget.height,
      padding: widget.padding,
      constraints: widget.constraints,
      alignment: widget.alignment,
      child: widget.child,
    );
  }
}

/// Button: chamfered (top-right, bottom-left), bold label with wide tracking; flat, colour transitions only.
class GoldpinsButton extends StatelessWidget {
  const GoldpinsButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = GoldpinsButtonVariant.secondary,
    this.size = GoldpinsControlSize.md,
    this.expand = false,
    this.iconOnly = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Shows only [icon] in a square button; [label] becomes the tooltip and the spoken name.
  final bool iconOnly;
  final GoldpinsButtonVariant variant;
  final GoldpinsControlSize size;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final h = _controlHeight(size);
    final hPad = switch (size) {
      GoldpinsControlSize.sm => 10.0,
      GoldpinsControlSize.md => 14.0,
      GoldpinsControlSize.lg => 18.0,
    };
    final fontSize = size == GoldpinsControlSize.sm ? 11.0 : 12.0;
    final iconSize = size == GoldpinsControlSize.lg ? 16.0 : 14.0;
    const clear = Color(0x00000000);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return HoldEnabled(
      enabled: onPressed != null,
      builder: (context, enabled) => TactilePress(
        onTap: onPressed,
        borderRadius: BorderRadius.zero,
        semanticLabel: label,
        pressScale: 1.0,
        builder: (context, hovered, pressed, _) {
          final (bg, fg) = switch (variant) {
            GoldpinsButtonVariant.primary => (
              !enabled ? p.surfaceMuted : (hovered ? Color.lerp(p.signal, p.ink, 0.07)! : p.signal),
              enabled ? p.signalFg : p.inkMuted,
            ),
            GoldpinsButtonVariant.secondary ||
            GoldpinsButtonVariant.onDark => (hovered && enabled ? p.fieldHover : p.field, enabled ? p.ink : p.inkMuted),
            GoldpinsButtonVariant.danger => (
              hovered && enabled ? p.fieldHover : p.field,
              enabled ? p.danger : p.inkMuted,
            ),
            GoldpinsButtonVariant.ghost => (
              hovered && enabled ? p.field : clear,
              enabled ? p.inkSecondary : p.inkMuted.withValues(alpha: 0.55),
            ),
          };
          return AnimatedSlide(
            offset: Offset(0, pressed && enabled ? 1 / h : 0),
            duration: reduced ? Duration.zero : const Duration(milliseconds: 60),
            // Only the fill fades; size and padding change at once so the label never overflows mid-way.
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: bg),
              duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
              builder: (context, fill, child) => Container(
                height: h,
                width: iconOnly ? h : null,
                padding: EdgeInsets.symmetric(horizontal: iconOnly ? 0 : hPad),
                decoration: ShapeDecoration(color: fill, shape: const ChamferBorder(cut: GoldpinsMetrics.cutControl)),
                child: child,
              ),
              child: iconOnly && icon != null
                  ? GoldpinsTooltip(
                      message: label,
                      child: Center(
                        child: Icon(icon, size: iconSize + 2, color: fg),
                      ),
                    )
                  : Row(
                      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (icon != null) ...[Icon(icon, size: iconSize, color: fg), const SizedBox(width: 8)],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: fontSize,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.9,
                              color: fg,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// Square tactile icon button with unified 28x28 or 34x34 hit target and frosted tooltip.
class GoldpinsIconButton extends StatelessWidget {
  const GoldpinsIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = GoldpinsControlSize.md,
    this.iconSize,
    this.color,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final GoldpinsControlSize size;
  final double? iconSize;
  final Color? color;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final dim = _controlHeight(size);
    final effectiveIconSize = iconSize ?? (size == GoldpinsControlSize.sm ? 16.0 : 18.0);
    final radius = BorderRadius.zero;

    Widget btn = HoldEnabled(
      enabled: onPressed != null,
      builder: (context, enabled) => TactilePress(
        onTap: onPressed,
        borderRadius: radius,
        pressScale: 0.93,
        semanticLabel: tooltip,
        builder: (context, hovered, pressed, _) {
          final fg = !enabled
              ? p.inkMuted.withValues(alpha: 0.38)
              : active
              ? (activeColor ?? p.accent)
              : (color ?? p.inkSecondary);
          // Pressing never changes the fill; only hover (delayed, faded) does.
          final bg = active
              ? (activeColor ?? p.accent).withValues(alpha: 0.14)
              : hovered && enabled
              ? p.field
              : p.field.withValues(alpha: 0);
          return HoverBox(
            state: (active, enabled),
            width: dim,
            height: dim,
            decoration: BoxDecoration(color: bg, borderRadius: radius, border: null),
            child: Center(
              child: Icon(icon, size: effectiveIconSize, color: fg),
            ),
          );
        },
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      btn = GoldpinsTooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Custom frosted tooltip without Material overlay artifacts.
class GoldpinsTooltip extends StatefulWidget {
  const GoldpinsTooltip({super.key, required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  State<GoldpinsTooltip> createState() => _GoldpinsTooltipState();
}

class _GoldpinsTooltipState extends State<GoldpinsTooltip> {
  OverlayEntry? _entry;
  Timer? _timer;

  void _scheduleShow() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 380), _show);
  }

  void _show() {
    if (!mounted || _entry != null) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize || overlay == null || overlayBox == null) return;
    final p = GoldpinsPalette.of(context);
    final topLeft = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final targetRect = topLeft & renderBox.size;

    _entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: CustomSingleChildLayout(
          delegate: _TooltipPositionDelegate(target: targetRect),
          child: DecoratedBox(
            decoration: BoxDecoration(color: p.surface, boxShadow: p.floatShadow),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                widget.message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_entry!);
  }

  void _hide() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => _scheduleShow(),
      onExit: (_) => _hide(),
      child: Listener(onPointerDown: (_) => _hide(), child: widget.child),
    );
  }
}

class _TooltipPositionDelegate extends SingleChildLayoutDelegate {
  const _TooltipPositionDelegate({required this.target});

  final Rect target;

  static const double _maxWidth = 220.0;
  static const double _margin = 8.0;
  static const double _gap = 6.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    maxWidth: math.max(0.0, math.min(_maxWidth, constraints.maxWidth - _margin * 2)),
    maxHeight: math.max(0.0, constraints.maxHeight - _margin * 2),
  );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxLeft = math.max(_margin, size.width - childSize.width - _margin);
    final left = (target.center.dx - childSize.width / 2).clamp(_margin, maxLeft).toDouble();

    final below = target.bottom + _gap;
    final fitsBelow = below + childSize.height <= size.height - _margin;
    final above = target.top - childSize.height - _gap;
    final maxTop = math.max(_margin, size.height - childSize.height - _margin);
    final top = (fitsBelow ? below : above).clamp(_margin, maxTop).toDouble();

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_TooltipPositionDelegate old) => old.target != target;
}

/// Sliding-thumb segmented control with unified height and smooth spring-like motion.
enum GoldpinsSegmentedStyle { underline, boxed }

/// Sliding-thumb segmented control with unified height and smooth motion.
/// Use [GoldpinsSegmentedStyle.underline] for primary workspace/inspector tabs (an underline marks
/// the active tab), and [GoldpinsSegmentedStyle.boxed] for secondary sub-views or inline
/// form toggles so nested tab bars never compete visually.
class GoldpinsSegmentedControl<T> extends StatelessWidget {
  const GoldpinsSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.compact = false,
    this.style = GoldpinsSegmentedStyle.underline,
    this.showBaseline = true,
    this.scrollable = false,
    this.enabled = true,
  });

  final List<(T value, String label, IconData? icon)> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool compact;
  final GoldpinsSegmentedStyle style;
  final bool showBaseline;

  /// Sizes each underline tab to its natural content width inside a horizontal scroller so long
  /// labels never truncate.
  final bool scrollable;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final selectedIndex = math.max(0, items.indexWhere((e) => e.$1 == selected));
    final height = GoldpinsMetrics.touch
        ? GoldpinsMetrics.controlMd
        : (compact ? (style == GoldpinsSegmentedStyle.boxed ? 28.0 : 32.0) : GoldpinsMetrics.controlMd);

    if (style == GoldpinsSegmentedStyle.boxed) {
      return Container(
        height: height,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: p.field),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final count = items.length;
            if (count == 0) return const SizedBox.shrink();
            final thumbWidth = constraints.maxWidth / count;

            return Stack(
              children: [
                AnimatedPositioned(
                  duration: reduced ? Duration.zero : const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  left: thumbWidth * selectedIndex,
                  top: 0,
                  bottom: 0,
                  width: thumbWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: p.surface, boxShadow: p.cardShadow()),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: Semantics(
                          selected: i == selectedIndex,
                          child: TactilePress(
                            onTap: enabled ? () => onChanged(items[i].$1) : null,
                            borderRadius: BorderRadius.zero,
                            pressScale: 1,
                            semanticLabel: items[i].$2.isNotEmpty ? items[i].$2 : null,
                            builder: (context, hovered, _, _) => Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (items[i].$3 != null && items[i].$2.isEmpty)
                                      Icon(
                                        items[i].$3,
                                        size: GoldpinsMetrics.iconSm,
                                        color: !enabled
                                            ? p.inkMuted.withValues(alpha: 0.5)
                                            : (i == selectedIndex ? p.ink : p.inkSecondary),
                                      )
                                    else if (items[i].$3 != null) ...[
                                      Icon(
                                        items[i].$3,
                                        size: GoldpinsMetrics.iconXs,
                                        color: !enabled
                                            ? p.inkMuted.withValues(alpha: 0.5)
                                            : (i == selectedIndex ? p.ink : p.inkSecondary),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    if (items[i].$2.isNotEmpty)
                                      Flexible(
                                        child: Text(
                                          items[i].$2,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: compact ? 11.5 : 12.5,
                                            fontWeight: i == selectedIndex ? FontWeight.w600 : FontWeight.w500,
                                            letterSpacing: 0.2,
                                            color: !enabled
                                                ? p.inkMuted.withValues(alpha: 0.5)
                                                : (i == selectedIndex ? p.ink : p.inkSecondary),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      );
    }

    if (scrollable) {
      // The row's baseline and the selected tab's underline share the same bottom edge: one rule, no
      // stacked borders.
      return SizedBox(
        height: height,
        child: Stack(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Semantics(
                      selected: i == selectedIndex,
                      child: TactilePress(
                        onTap: enabled ? () => onChanged(items[i].$1) : null,
                        borderRadius: BorderRadius.zero,
                        pressScale: 1,
                        semanticLabel: items[i].$2.isNotEmpty ? items[i].$2 : null,
                        builder: (context, hovered, _, _) {
                          final fg = !enabled
                              ? p.inkMuted.withValues(alpha: 0.5)
                              : (i == selectedIndex ? p.ink : p.inkSecondary);
                          return Container(
                            height: height,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: enabled && hovered && i != selectedIndex ? p.field : null,
                              border: Border(
                                bottom: BorderSide(
                                  color: i == selectedIndex
                                      ? (enabled ? p.signalLine : p.inkMuted.withValues(alpha: 0.4))
                                      : const Color(0x00000000),
                                  width: 2,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (items[i].$3 != null && items[i].$2.isEmpty)
                                  Icon(items[i].$3, size: GoldpinsMetrics.iconSm, color: fg)
                                else if (items[i].$3 != null) ...[
                                  Icon(items[i].$3, size: GoldpinsMetrics.iconXs, color: fg),
                                  const SizedBox(width: 4),
                                ],
                                if (items[i].$2.isNotEmpty)
                                  Text(
                                    items[i].$2,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: compact ? 12.0 : 13.0,
                                      fontWeight: i == selectedIndex ? FontWeight.w600 : FontWeight.w500,
                                      letterSpacing: 0.2,
                                      color: fg,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = items.length;
          if (count == 0) return const SizedBox.shrink();
          final thumbWidth = constraints.maxWidth / count;

          return Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedPositioned(
                duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                left: thumbWidth * selectedIndex,
                bottom: 0,
                height: 2,
                width: thumbWidth,
                child: ColoredBox(color: enabled ? p.signalLine : p.inkMuted.withValues(alpha: 0.4)),
              ),
              Row(
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: Semantics(
                        selected: i == selectedIndex,
                        child: TactilePress(
                          onTap: enabled ? () => onChanged(items[i].$1) : null,
                          borderRadius: BorderRadius.zero,
                          pressScale: 1,
                          semanticLabel: items[i].$2.isNotEmpty ? items[i].$2 : null,
                          builder: (context, hovered, _, _) {
                            final fg = !enabled
                                ? p.inkMuted.withValues(alpha: 0.5)
                                : (i == selectedIndex ? p.ink : p.inkSecondary);
                            return ColoredBox(
                              color: enabled && hovered && i != selectedIndex ? p.field : const Color(0x00000000),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (items[i].$3 != null && items[i].$2.isEmpty)
                                        Icon(items[i].$3, size: GoldpinsMetrics.iconSm, color: fg)
                                      else if (items[i].$3 != null) ...[
                                        Icon(items[i].$3, size: GoldpinsMetrics.iconXs, color: fg),
                                        const SizedBox(width: 4),
                                      ],
                                      if (items[i].$2.isNotEmpty)
                                        Flexible(
                                          child: Text(
                                            items[i].$2,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: compact ? 12.0 : 13.0,
                                              fontWeight: i == selectedIndex ? FontWeight.w600 : FontWeight.w500,
                                              letterSpacing: 0.2,
                                              color: fg,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Precision hardware toggle switch replacing Material Switch.
class GoldpinsSwitch extends StatelessWidget {
  const GoldpinsSwitch({super.key, required this.value, required this.onChanged, this.semanticLabel});

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return HoldEnabled(
      enabled: onChanged != null,
      builder: (context, enabled) => Semantics(
        toggled: value,
        child: TactilePress(
          onTap: onChanged == null ? null : () => onChanged!(!value),
          borderRadius: BorderRadius.zero,
          pressScale: 0.97,
          semanticLabel: semanticLabel,
          builder: (context, hovered, _, _) {
            final on = value;
            final trackColor = on
                ? (enabled ? p.signal : p.signal.withValues(alpha: 0.45))
                : (hovered ? p.ink.withValues(alpha: 0.16) : p.ink.withValues(alpha: 0.11));
            final track = HoverBox(
              state: (on, enabled),
              width: 40,
              height: 20,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: trackColor),
              child: AnimatedAlign(
                duration: reduced ? Duration.zero : const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(width: 12, height: 12, color: on ? p.signalFg : p.surface),
              ),
            );
            if (!GoldpinsMetrics.touch) return track;
            return SizedBox(width: 44, height: 44, child: Center(child: track));
          },
        ),
      ),
    );
  }
}

/// Bespoke text field built directly on EditableText with unified heights and focus halo.
class GoldpinsTextField extends StatefulWidget {
  const GoldpinsTextField({
    super.key,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.label,
    this.hintText,
    this.prefixIcon,
    this.enabled = true,
    this.autofocus = false,
    this.maxLines = 1,
    this.minLines,
    this.keyboardType,
    this.inputFormatters,
    this.pill = false,
    this.monospace = false,
    this.showClear = false,
    this.suffix,
    this.labelMark,
  });

  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? label;

  /// Colour key shown as a short vertical bar before [label] (a stat's colour).
  final Color? labelMark;
  final String? hintText;
  final IconData? prefixIcon;
  final bool enabled;
  final bool autofocus;
  final int maxLines;
  final int? minLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool pill;
  final bool monospace;
  final bool showClear;

  /// Small control at the field's trailing edge, such as a quick-fill button.
  final Widget? suffix;

  @override
  State<GoldpinsTextField> createState() => _GoldpinsTextFieldState();
}

class _GoldpinsTextFieldState extends State<GoldpinsTextField> {
  late TextEditingController _ctrl = widget.controller ?? TextEditingController();
  late final FocusNode _focus = FocusNode(canRequestFocus: widget.enabled)..addListener(_onFocusChange);
  late final KeyboardTapOutside _tapOutside = KeyboardTapOutside(_focus);
  bool _hovered = false;

  void _onFocusChange() {
    final owner = KeyboardDismiss.barOwner;
    if (_focus.hasFocus && KeyboardDismiss.wantsBar(keyboardType: widget.keyboardType, multiline: widget.maxLines > 1)) {
      owner.value = _focus;
    } else if (owner.value == _focus) {
      owner.value = null;
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant GoldpinsTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _focus.canRequestFocus = widget.enabled;
    if (!widget.enabled && _focus.hasFocus) _focus.unfocus();
    if (widget.controller != null && widget.controller != _ctrl) {
      if (oldWidget.controller == null) _ctrl.dispose();
      _ctrl = widget.controller!;
    }
  }

  @override
  void dispose() {
    if (widget.controller == null) _ctrl.dispose();
    if (KeyboardDismiss.barOwner.value == _focus) KeyboardDismiss.barOwner.value = null;
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HoldEnabled(enabled: widget.enabled, builder: _build);

  Widget _build(BuildContext context, bool shownEnabled) {
    final p = GoldpinsPalette.of(context);
    final focused = _focus.hasFocus;
    final multiline = widget.maxLines > 1;
    final baseStyle = TextStyle(fontSize: 13, color: shownEnabled ? p.ink : p.inkMuted, height: 1.3);
    final textStyle = widget.monospace ? monoTabular(baseStyle) : tabular(baseStyle);

    final box = MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.text : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? () => _focus.requestFocus() : null,
        child: HoverBox(
          state: shownEnabled,
          constraints: BoxConstraints(minHeight: multiline ? 68 : GoldpinsMetrics.controlMd),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: !shownEnabled
                ? p.field.withValues(alpha: p.field.a * 0.5)
                : (_hovered || focused ? p.fieldHover : p.field),
          ),
          child: Row(
            crossAxisAlignment: multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              if (widget.prefixIcon != null) ...[
                Icon(widget.prefixIcon, size: GoldpinsMetrics.iconSm, color: focused ? p.ink : p.inkMuted),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Stack(
                  alignment: multiline ? Alignment.topLeft : Alignment.centerLeft,
                  children: [
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _ctrl,
                      builder: (_, value, _) {
                        if (value.text.isNotEmpty || widget.hintText == null) {
                          return const SizedBox.shrink();
                        }
                        return IgnorePointer(
                          child: Text(
                            widget.hintText!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: p.inkMuted),
                          ),
                        );
                      },
                    ),
                    EditableText(
                      controller: _ctrl,
                      focusNode: _focus,
                      readOnly: !widget.enabled,
                      autofocus: widget.autofocus,
                      maxLines: widget.maxLines,
                      minLines: widget.minLines,
                      keyboardType: widget.keyboardType,
                      inputFormatters: widget.inputFormatters,
                      style: textStyle,
                      cursorColor: p.accent,
                      backgroundCursorColor: p.surfaceMuted,
                      selectionColor: p.accent.withValues(alpha: 0.24),
                      onChanged: widget.onChanged,
                      onSubmitted: widget.onSubmitted,
                      onTapOutside: _tapOutside.onDown,
                      onTapUpOutside: _tapOutside.onUp,
                    ),
                  ],
                ),
              ),
              if (widget.showClear)
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _ctrl,
                  builder: (_, value, _) {
                    if (value.text.isEmpty || !widget.enabled) return const SizedBox.shrink();
                    return TactilePress(
                      onTap: () {
                        _ctrl.clear();
                        widget.onChanged?.call('');
                      },
                      borderRadius: BorderRadius.zero,
                      pressScale: 0.94,
                      semanticLabel: 'Clear',
                      builder: (context, hovered, _, _) => Container(
                        width: GoldpinsMetrics.touch ? 36 : 24,
                        height: GoldpinsMetrics.touch ? 36 : 24,
                        alignment: Alignment.center,
                        color: hovered ? p.fieldHover : const Color(0x00000000),
                        child: Icon(GoldpinsIcons.close, size: GoldpinsMetrics.iconXs, color: hovered ? p.ink : p.inkMuted),
                      ),
                    );
                  },
                ),
              if (widget.suffix != null) ...[const SizedBox(width: 4), widget.suffix!],
            ],
          ),
        ),
      ),
    );

    // The whole box (padding, clear button, suffix) counts as inside the field for tap-outside.
    final field = TextFieldTapRegion(child: box);
    if (widget.label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.labelMark != null) ...[
                Container(width: 3, height: 10, color: widget.labelMark),
                const SizedBox(width: 4),
              ],
              Text(widget.label!.toUpperCase(), style: labelStyle(p.inkSecondary, size: 10.5, weight: FontWeight.w600)),
            ],
          ),
        ),
        field,
      ],
    );
  }
}

/// Hairline horizontal or vertical divider without Material dependency.
class GoldpinsDivider extends StatelessWidget {
  const GoldpinsDivider({super.key, this.indent = 0, this.endIndent = 0});

  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(left: indent, right: endIndent),
      child: Container(height: GoldpinsMetrics.strokeHairline, color: p.ink.withValues(alpha: 0.07)),
    );
  }
}

/// Zero-layout-shift sweeping progress overlay replacing Material LinearProgressIndicator.
/// Designed to sit inside a [Stack] ([Positioned] + [IgnorePointer]) so toggling [active] never shifts
/// page content. Brief operations shorter than [delay] stay invisible to prevent flicker.
class GoldpinsProgressBar extends StatefulWidget {
  const GoldpinsProgressBar({
    super.key,
    this.active = true,
    this.height = 2.5,
    this.delay = const Duration(milliseconds: 180),
  });

  final bool active;
  final double height;
  final Duration delay;

  @override
  State<GoldpinsProgressBar> createState() => _GoldpinsProgressBarState();
}

class _GoldpinsProgressBarState extends State<GoldpinsProgressBar> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  Timer? _delayTimer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _scheduleShow();
  }

  @override
  void didUpdateWidget(covariant GoldpinsProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      _scheduleShow();
    } else {
      _delayTimer?.cancel();
      _delayTimer = null;
      if (_visible) {
        setState(() => _visible = false);
      }
      _anim.stop();
    }
  }

  void _scheduleShow() {
    _delayTimer?.cancel();
    if (widget.delay == Duration.zero) {
      _showNow();
      return;
    }
    _delayTimer = Timer(widget.delay, () {
      if (mounted && widget.active) _showNow();
    });
  }

  void _showNow() {
    if (!_anim.isAnimating) _anim.repeat();
    if (!_visible) setState(() => _visible = true);
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tint = p.signalLine;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _visible ? 1.0 : 0.0,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: reduced
              ? ColoredBox(color: tint.withValues(alpha: 0.72))
              : AnimatedBuilder(
                  animation: _anim,
                  builder: (_, _) => CustomPaint(
                    painter: _ProgressSheenPainter(progress: _anim.value, color: tint),
                    size: Size.infinite,
                  ),
                ),
        ),
      ),
    );
  }
}

class _ProgressSheenPainter extends CustomPainter {
  _ProgressSheenPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    // Subtle translucent track so the sweeping beam reads cleanly on light and dark grounds.
    canvas.drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.12));

    // Primary smooth eased beam.
    final eased = Curves.easeInOutCubic.transform(progress);
    final bandWidth = math.max(56.0, size.width * 0.34);
    final start = -bandWidth + (size.width + bandWidth * 2) * eased;
    final rect = Rect.fromLTWH(start, 0, bandWidth, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: 0.85),
          color,
          color.withValues(alpha: 0.85),
          color.withValues(alpha: 0),
        ],
        stops: const [0.0, 0.28, 0.5, 0.72, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect.intersect(Offset.zero & size), paint);
  }

  @override
  bool shouldRepaint(_ProgressSheenPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Synchronized subtle metallic shimmer driver for skeleton loading states.
class GoldpinsShimmer extends StatefulWidget {
  const GoldpinsShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<GoldpinsShimmer> createState() => _GoldpinsShimmerState();
}

class _GoldpinsShimmerState extends State<GoldpinsShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  )..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) return widget.child;
    return _ShimmerScope(animation: _anim, child: widget.child);
  }
}

class _ShimmerScope extends InheritedWidget {
  const _ShimmerScope({required this.animation, required super.child});
  final Animation<double> animation;

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShimmerScope>()?.animation;

  @override
  bool updateShouldNotify(covariant _ShimmerScope oldWidget) => oldWidget.animation != animation;
}

/// Rectangular skeleton block with a soft sweeping highlight driven by an ancestor [GoldpinsShimmer].
class GoldpinsSkeletonBar extends StatelessWidget {
  const GoldpinsSkeletonBar({super.key, this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final anim = _ShimmerScope.maybeOf(context);
    final base = p.field;
    final hi = p.ink.withValues(alpha: p.isDark ? 0.085 : 0.075);
    if (anim == null) {
      return Container(width: width, height: height, color: base);
    }
    return SizedBox(
      width: width,
      height: height,
      child: AnimatedBuilder(
        animation: anim,
        builder: (_, _) => CustomPaint(
          painter: _SkeletonBarPainter(progress: anim.value, base: base, highlight: hi),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _SkeletonBarPainter extends CustomPainter {
  const _SkeletonBarPainter({required this.progress, required this.base, required this.highlight});

  final double progress;
  final Color base;
  final Color highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Offset.zero & size;
    canvas.drawRect(full, Paint()..color = base);
    if (size.width <= 0 || size.height <= 0) return;
    final eased = Curves.easeInOutCubic.transform(progress);
    final band = math.max(48.0, size.width * 0.45);
    final start = -band + (size.width + band * 2) * eased;
    final rect = Rect.fromLTWH(start, 0, band, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [highlight.withValues(alpha: 0), highlight, highlight.withValues(alpha: 0)],
      ).createShader(rect);
    canvas.drawRect(rect.intersect(full), paint);
  }

  @override
  bool shouldRepaint(covariant _SkeletonBarPainter old) =>
      old.progress != progress || old.base != base || old.highlight != highlight;
}

/// Precision orbital pin-ring spinner replacing Material CircularProgressIndicator.
class GoldpinsSpinner extends StatefulWidget {
  const GoldpinsSpinner({super.key, this.size = 20, this.strokeWidth = 2.0});

  final double size;
  final double strokeWidth;

  @override
  State<GoldpinsSpinner> createState() => _GoldpinsSpinnerState();
}

class _GoldpinsSpinnerState extends State<GoldpinsSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      if (_anim.isAnimating) _anim.stop();
    } else if (!_anim.isAnimating) {
      _anim.repeat();
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (_, _) => CustomPaint(
          painter: _SpinnerPainter(
            angle: _anim.value * math.pi * 2,
            color: p.accent,
            trackColor: p.hairlineStrong,
            strokeWidth: widget.strokeWidth,
          ),
        ),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter({required this.angle, required this.color, required this.trackColor, required this.strokeWidth});

  final double angle;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    canvas.drawArc(
      rect,
      angle,
      math.pi * 0.78,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt
        ..strokeWidth = strokeWidth,
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter oldDelegate) => oldDelegate.angle != angle || oldDelegate.color != color;
}

/// Smooth cross-fade + micro-slide transition for view & tab switching.
class GoldpinsPageSwitcher extends StatelessWidget {
  const GoldpinsPageSwitcher({super.key, required this.child, this.duration = const Duration(milliseconds: 160)});

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) return child;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      // Pages fill the slot so short forms stay top-aligned instead of being centred.
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.012), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Frosted modal dialog replacing Material showDialog / AlertDialog.
Future<T?> showGoldpinsDialog<T>({
  required BuildContext context,
  String? title,
  required Widget content,
  List<Widget> actions = const [],
  double maxWidth = 440,
}) {
  final p = GoldpinsPalette.of(context);
  final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: const Color(0x99101114),
    transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 150),
    pageBuilder: (ctx, _, _) => GoldpinsTheme(
      palette: p,
      child: AnimatedPadding(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: _Floating(
              child: ChamferBox(
                color: p.surface,
                cut: GoldpinsMetrics.cutLg,
                elevation: 1,
                child: DefaultTextStyle(
                  style: TextStyle(fontSize: 13.5, color: p.ink, decoration: TextDecoration.none),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(height: 3, color: p.signal),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (title != null) ...[
                                Text(
                                  title,
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink),
                                ),
                                const SizedBox(height: 12),
                              ],
                              Flexible(child: content),
                              if (actions.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: actions,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, anim, _, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved), child: child),
      );
    },
  );
}

/// Frosted modal bottom sheet replacing Material showModalBottomSheet.
Future<T?> showGoldpinsSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 560,
  double maxHeight = 740,
}) {
  final p = GoldpinsPalette.of(context);
  final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: const Color(0x99101114),
    transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 200),
    pageBuilder: (ctx, _, _) => GoldpinsTheme(
      palette: p,
      child: SafeArea(
        top: true,
        left: true,
        right: true,
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
            child: ChamferBox(
              color: p.surface,
              cut: GoldpinsMetrics.cutLg,
              corners: const {Corner.topLeft, Corner.topRight},
              elevation: 1,
              child: DefaultTextStyle(
                style: TextStyle(fontSize: 13.5, color: p.ink, decoration: TextDecoration.none),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(height: 3, color: p.signal),
                    Expanded(child: builder(ctx)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, anim, _, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.14), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Positioned frosted popover holding arbitrary [child] content; dismissed by tapping outside.
Future<void> showGoldpinsPopover({
  required BuildContext context,
  required Offset anchor,
  required Widget child,
  double width = 300,
}) {
  final p = GoldpinsPalette.of(context);
  final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final screen = MediaQuery.sizeOf(context);
  final pad = MediaQuery.paddingOf(context);
  final effectiveWidth = math.min(width, math.max(120.0, screen.width - pad.left - pad.right - 24.0));
  final minLeft = pad.left + 12.0;
  final maxLeft = math.max(minLeft, screen.width - pad.right - effectiveWidth - 12.0);
  final left = anchor.dx.clamp(minLeft, maxLeft).toDouble();
  final minTop = pad.top + 12.0;
  final maxTop = math.max(minTop, screen.height - pad.bottom - 60.0);
  final top = anchor.dy.clamp(minTop, maxTop).toDouble();
  final maxHeight = math.max(48.0, screen.height - pad.bottom - top - 12.0);

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0x00000000),
    transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 130),
    pageBuilder: (ctx, _, _) => GoldpinsTheme(
      palette: p,
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: effectiveWidth,
            child: ChamferBox(
              color: p.surface,
              cut: GoldpinsMetrics.cutSm,
              corners: const {Corner.bottomRight},
              elevation: 1,
              child: DefaultTextStyle(
                style: TextStyle(fontSize: 13, color: p.ink, decoration: TextDecoration.none),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  child: SingleChildScrollView(child: child),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    transitionBuilder: (_, anim, _, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, -0.025), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class GoldpinsMenuItem<T> {
  const GoldpinsMenuItem({
    required this.value,
    required this.label,
    this.semanticLabel,
    this.icon,
    this.enabled = true,
    this.danger = false,
    this.selected = false,
    this.color,
    this.leading,
  });

  final T value;
  final String label;
  final String? semanticLabel;

  /// Small art before the label (a type's colour swatch); shown in place of [icon].
  final Widget? leading;

  /// Label colour that carries meaning (a gender symbol's blue or pink); kept on hover.
  final Color? color;
  final IconData? icon;
  final bool enabled;
  final bool danger;

  /// Current choice of a select-style menu; marked with a check.
  final bool selected;
}

/// Positioned frosted glass popover menu replacing Material PopupMenuButton / showMenu.
Future<T?> showGoldpinsMenu<T>({
  required BuildContext context,
  required Offset anchor,
  required List<GoldpinsMenuItem<T>?> items,
  double width = 200,
  double? maxHeight,
}) {
  final p = GoldpinsPalette.of(context);
  final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final screen = MediaQuery.sizeOf(context);
  final pad = MediaQuery.paddingOf(context);
  final rowHeight = GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 32.0;
  final effectiveWidth = math.min(width, math.max(120.0, screen.width - pad.left - pad.right - 24.0));
  final minLeft = pad.left + 12.0;
  final maxLeft = math.max(minLeft, screen.width - pad.right - effectiveWidth - 12.0);
  final left = anchor.dx.clamp(minLeft, maxLeft).toDouble();
  final availHeight = math.max(48.0, screen.height - pad.top - pad.bottom - 24.0);
  final defaultCap = GoldpinsMetrics.touch
      ? math.min(300.0, availHeight * 0.55)
      : math.min(420.0, availHeight * 0.72);
  final heightCap = math.min(maxHeight ?? defaultCap, availHeight);
  final natural = math.min(
    heightCap,
    8.0 + items.fold<double>(0, (h, i) => h + (i == null ? 9 : rowHeight)),
  );
  final minTop = pad.top + 12.0;
  final maxTop = math.max(minTop, screen.height - pad.bottom - natural - 12.0);
  final top = anchor.dy.clamp(minTop, maxTop).toDouble();
  final effectiveMaxHeight = math.min(heightCap, math.max(48.0, screen.height - pad.bottom - top - 12.0));

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: const Color(0x00000000),
    transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 130),
    pageBuilder: (ctx, _, _) => GoldpinsTheme(
      palette: p,
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: effectiveWidth,
            child: _Floating(
              cut: GoldpinsMetrics.cutSm,
              corners: const {Corner.bottomRight},
              child: ChamferBox(
                color: p.surface,
                cut: GoldpinsMetrics.cutSm,
                corners: const {Corner.bottomRight},
                elevation: 1,
                child: DefaultTextStyle(
                  style: TextStyle(fontSize: 13, color: p.ink, decoration: TextDecoration.none),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: effectiveMaxHeight),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final item in items)
                            if (item == null)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                                child: GoldpinsDivider(),
                              )
                            else
                              _MenuRow<T>(item: item),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    transitionBuilder: (_, anim, _, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        // Drops straight down from the anchor: a short vertical slide, no diagonal scaling.
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, -0.025), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.item});

  final GoldpinsMenuItem<T> item;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Semantics(
      selected: item.selected,
      child: TactilePress(
        onTap: item.enabled ? () => Navigator.of(context).pop(item.value) : null,
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticLabel: item.semanticLabel ?? (item.label.isNotEmpty ? item.label : null),
        builder: (context, hovered, _, _) {
          final lit = hovered && item.enabled;
          final fg = !item.enabled
              ? p.inkMuted.withValues(alpha: 0.45)
              : item.danger
              ? p.danger
              : p.ink;
          final labelFg = item.enabled && item.color != null ? item.color! : fg;
          final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          return AnimatedContainer(
            duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
            height: GoldpinsMetrics.touch ? GoldpinsMetrics.controlMd : 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            color: lit ? p.fieldHover : p.field.withValues(alpha: 0),
            child: Row(
              children: [
                if (item.leading != null) ...[
                  item.leading!,
                  if (item.label.isNotEmpty) const SizedBox(width: 8),
                ] else if (item.icon != null) ...[
                  Icon(item.icon, size: GoldpinsMetrics.iconSm, color: labelFg),
                  if (item.label.isNotEmpty) const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: item.color != null ? 15 : 12.5,
                      fontWeight: item.color != null ? FontWeight.w800 : FontWeight.w600,
                      color: labelFg,
                    ),
                  ),
                ),
                if (item.selected) Icon(GoldpinsIcons.check, size: GoldpinsMetrics.iconXs, color: fg),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Selectable chip: flat field fill; selected fills with the signal colour.
class GoldpinsChip extends StatelessWidget {
  const GoldpinsChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
    this.leading,
    this.height,
    this.enabled = true,
  });

  final String label;

  /// A drawing before the label, in its own colours; [icon] is tinted with the label instead.
  final Widget? leading;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final IconData? icon;

  /// Defaults to [GoldpinsMetrics.controlSm] (28 pt desktop, 44 pt touch).
  final double? height;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final h = height ?? GoldpinsMetrics.controlSm;
    return Semantics(
      selected: selected,
      child: TactilePress(
        onTap: enabled ? () => onSelected(!selected) : null,
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticLabel: label,
        builder: (context, hovered, _, _) {
          final fg = !enabled
              ? p.inkMuted.withValues(alpha: 0.55)
              : (selected ? p.signalFg : p.ink);
          final bg = !enabled
              ? (selected ? p.signal.withValues(alpha: 0.45) : p.field.withValues(alpha: p.field.a * 0.5))
              : (selected ? p.signal : (hovered ? p.fieldHover : p.field));
          return HoverBox(
            state: (selected, enabled),
            height: h,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: bg),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[ExcludeSemantics(child: leading!), const SizedBox(width: 8)],
                if (icon != null) ...[Icon(icon, size: GoldpinsMetrics.iconXs, color: fg), const SizedBox(width: 4)],
                Text(
                  label,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Aligned label + GoldpinsSwitch row replacing Material SwitchListTile.
class GoldpinsSwitchRow extends StatelessWidget {
  const GoldpinsSwitchRow({super.key, required this.label, required this.value, required this.onChanged});

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: GoldpinsMetrics.controlMd),
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onChanged == null ? null : () => onChanged!(!value),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.ink),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GoldpinsSwitch(value: value, onChanged: onChanged, semanticLabel: label),
          ],
        ),
      ),
    );
  }
}

OverlayEntry? _activeToastEntry;
Timer? _activeToastTimer;

/// Floating frosted pill toast replacing Material SnackBar.
/// Uses an [OverlayEntry] so it never shifts page layout. Pass [isError] for error feedback (e.g. save failure).
void showGoldpinsToast(BuildContext context, String message, {bool isError = false, Duration? duration}) {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;
  _activeToastTimer?.cancel();
  if (_activeToastEntry?.mounted == true) _activeToastEntry!.remove();
  final p = GoldpinsPalette.of(context);
  final pad = MediaQuery.paddingOf(context);
  final bg = isError ? p.danger : p.dockBg;
  final fg = isError
      ? (p.danger.computeLuminance() > 0.25 ? const Color(0xFF0D0E10) : const Color(0xFFFAFAF8))
      : p.dockInk;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned(
      left: pad.left + 20,
      right: pad.right + 20,
      bottom: pad.bottom + 24,
      child: IgnorePointer(
        child: Semantics(
          liveRegion: true,
          child: Center(
            child: ChamferBox(
              color: bg,
              cut: GoldpinsMetrics.cutSm,
              corners: const {Corner.bottomRight},
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isError) ...[
                      Icon(GoldpinsIcons.error, size: GoldpinsMetrics.iconSm, color: fg),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        message,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: fg,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  _activeToastEntry = entry;
  overlay.insert(entry);
  _activeToastTimer = Timer(duration ?? Duration(milliseconds: isError ? 3200 : 2200), () {
    if (entry.mounted) entry.remove();
    if (identical(_activeToastEntry, entry)) _activeToastEntry = null;
  });
}

/// Floating layer wrapper (dialogs, menus). Flat: the layer's own rule separates it from the page.
class _Floating extends StatelessWidget {
  const _Floating({
    required this.child,
    this.cut = GoldpinsMetrics.cutLg,
    this.corners = const {Corner.topRight, Corner.bottomLeft},
  });

  final Widget child;
  final double cut;
  final Set<Corner> corners;

  @override
  Widget build(BuildContext context) => child;
}

/// Dropdown: a filled field showing the current choice; opens a menu of [options] beneath it.
class GoldpinsSelect<T> extends StatelessWidget {
  const GoldpinsSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.semanticLabel,
    this.enabled = true,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;
  final bool enabled;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset(0, box.size.height + 4));
    final picked = await showGoldpinsMenu<int>(
      context: context,
      anchor: origin,
      width: box.size.width,
      items: [
        for (var i = 0; i < options.length; i++)
          GoldpinsMenuItem(value: i, label: options[i].$2, selected: options[i].$1 == value),
      ],
    );
    if (picked != null && options[picked].$1 != value) onChanged(options[picked].$1);
  }

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final current = options.where((o) => o.$1 == value).map((o) => o.$2).firstOrNull ?? '';
    return HoldEnabled(
      enabled: enabled,
      builder: (context, shownEnabled) => TactilePress(
        onTap: enabled ? () => _open(context) : null,
        borderRadius: BorderRadius.zero,
        pressScale: 1,
        semanticLabel: semanticLabel,
        builder: (context, hovered, _, _) => AnimatedContainer(
          duration: reduced ? Duration.zero : GoldpinsMetrics.hoverFade,
          height: GoldpinsMetrics.controlMd,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: !shownEnabled
                ? p.field.withValues(alpha: p.field.a * 0.5)
                : (hovered ? p.fieldHover : p.field),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  current,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: shownEnabled ? p.ink : p.inkMuted),
                ),
              ),
              Icon(
                GoldpinsIcons.caretDown,
                size: GoldpinsMetrics.iconXs,
                color: shownEnabled ? p.inkSecondary : p.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
