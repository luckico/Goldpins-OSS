// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'controls.dart';
import 'sprite_pack.dart';
import 'theme.dart';
import 'icons.dart';

enum NoticeKind { info, locked, error, success }

enum PillTone { neutral, accent, shiny, locked, danger, success }

enum LedState { idle, ready, active, error }

/// Square status lamp. Lit states carry a thin outline instead of a glow.
class StatusLed extends StatelessWidget {
  const StatusLed({super.key, required this.state, this.size = 7});

  final LedState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final color = switch (state) {
      LedState.ready => p.success,
      LedState.active => p.alert,
      LedState.error => p.danger,
      LedState.idle => p.inkMuted.withValues(alpha: 0.45),
    };
    return AnimatedContainer(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
      width: size,
      height: size,
      color: color,
    );
  }
}

/// Plain page canvas shared by every hub page (kept as a wrapper so pages can gain a backdrop later).
class DotGridBackdrop extends StatelessWidget {
  const DotGridBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Section header: title, optional subtitle, optional trailing widget at the far edge.
class InstrumentHeader extends StatelessWidget {
  const InstrumentHeader({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 28),
      child: LayoutBuilder(
        builder: (context, c) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.2, color: p.ink),
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 0,
                      child: Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle(p.inkMuted, weight: FontWeight.w500),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), Flexible(flex: 0, child: trailing!)],
          ],
        ),
      ),
    );
  }
}

/// Compact hardware-stamped console / platform badge (`GBA`, `NDS`, `3DS`, `PS1`, `ALL`).
class CartridgeBadge extends StatelessWidget {
  const CartridgeBadge({super.key, required this.label, this.highlighted = false, this.onDark = false});

  final String label;
  final bool highlighted;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final (bg, fg) = switch ((onDark, highlighted)) {
      (_, true) => (p.signal, p.signalFg),
      (true, false) => (p.dockSurface, p.dockInkMuted),
      (false, false) => (p.field, p.inkSecondary),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: bg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Text(label.toUpperCase(), style: labelStyle(fg, size: 10)),
      ),
    );
  }
}

/// Solid panel surface for toolbars, floating bars and inspector headers.
class GlassSurface extends StatelessWidget {
  const GlassSurface({super.key, required this.child, this.borderRadius, this.border, this.padding, this.blur = 0});

  final Widget child;
  final BorderRadius? borderRadius;
  final BoxBorder? border;
  final EdgeInsetsGeometry? padding;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: p.canvas, border: border),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
  }
}

/// Standard panel: paper fill lifted off the canvas by a soft shadow. No outline.
class SilverCard extends StatelessWidget {
  const SilverCard({
    super.key,
    required this.child,
    this.padding,
    this.radius = 0,
    this.color,
    this.borderColor,
    this.elevation = 0,
    this.brackets = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  /// Kept for call-site compatibility; panels are square and flat.
  final double elevation;
  final double radius;
  final Color? color;

  /// Kept for call-site compatibility; panels have no outline.
  final Color? borderColor;

  /// Kept for call-site compatibility; no longer drawn.
  final bool brackets;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(color: color ?? p.surface, boxShadow: p.cardShadow()),
      child: child,
    );
  }
}

/// Compact metadata pill (generation badge, read-only status, box occupancy, module status).
class SilverPill extends StatelessWidget {
  const SilverPill({super.key, required this.label, this.icon, this.led, this.tone = PillTone.neutral});

  final String label;
  final IconData? icon;
  final LedState? led;
  final PillTone tone;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final (bg, fg) = switch (tone) {
      PillTone.neutral => (p.field, p.inkSecondary),
      PillTone.accent => (p.signal, p.signalFg),
      PillTone.shiny => (p.shinySoft, p.shiny),
      PillTone.locked => (p.field, p.inkSecondary),
      PillTone.danger => (p.dangerSoft, p.danger),
      PillTone.success => (p.successSoft, p.success),
    };
    return DecoratedBox(
      decoration: BoxDecoration(color: bg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (led != null) ...[
              StatusLed(state: led!, size: 6),
              const SizedBox(width: 5),
            ] else if (icon != null) ...[
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle(fg, size: 10.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line in the header status popover, with an optional action button.
class StatusEntry {
  const StatusEntry(this.text, this.kind, {this.actionLabel, this.onAction});

  final String text;
  final NoticeKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Compact inline notice banner for native-chrome screens where there is no custom header bar
/// to host [StatusIndicator] without overlapping page cards.
class StatusNoticeStrip extends StatelessWidget {
  const StatusNoticeStrip({super.key, required this.entry});

  final StatusEntry entry;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final (fg, icon) = StatusIndicator.style(p, entry.kind);
    final bg = switch (entry.kind) {
      NoticeKind.error => p.dangerSoft,
      NoticeKind.success => p.successSoft,
      NoticeKind.locked => p.field,
      NoticeKind.info => p.accentSoft,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        border: Border(left: BorderSide(color: fg, width: 3)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                entry.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg, height: 1.3),
              ),
            ),
            if (entry.actionLabel != null && entry.onAction != null) ...[
              const SizedBox(width: 8),
              GoldpinsButton(
                label: entry.actionLabel!,
                variant: GoldpinsButtonVariant.ghost,
                size: GoldpinsControlSize.sm,
                onPressed: entry.onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Header status icon: shows the most urgent entry's icon and lists every entry in a popover.
/// Renders nothing when [entries] is empty, so the header never reserves space for it.
class StatusIndicator extends StatelessWidget {
  const StatusIndicator({
    super.key,
    required this.entries,
    required this.tooltip,
    this.size = GoldpinsControlSize.md,
    this.iconSize = GoldpinsMetrics.iconMd,
  });

  final List<StatusEntry> entries;
  final String tooltip;
  final GoldpinsControlSize size;
  final double iconSize;

  static int _rank(NoticeKind k) => switch (k) {
    NoticeKind.error => 0,
    NoticeKind.info => 1,
    NoticeKind.locked => 2,
    NoticeKind.success => 3,
  };

  static (Color, IconData) style(GoldpinsPalette p, NoticeKind kind) => switch (kind) {
    NoticeKind.error => (p.danger, GoldpinsIcons.error),
    NoticeKind.locked => (p.inkSecondary, GoldpinsIcons.lock),
    NoticeKind.success => (p.success, GoldpinsIcons.checkCircle),
    NoticeKind.info => (p.alertInk, GoldpinsIcons.info),
  };

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final p = GoldpinsPalette.of(context);
    final sorted = [...entries]..sort((a, b) => _rank(a.kind).compareTo(_rank(b.kind)));
    final (fg, icon) = style(p, sorted.first.kind);
    return Builder(
      builder: (anchorContext) => GoldpinsIconButton(
        key: const ValueKey('status-indicator'),
        tooltip: tooltip,
        size: size,
        iconSize: iconSize,
        icon: icon,
        color: fg,
        onPressed: () {
          const width = 300.0;
          final box = anchorContext.findRenderObject() as RenderBox?;
          final anchor = box != null
              ? box.localToGlobal(Offset(box.size.width - width, box.size.height + 4))
              : const Offset(200, 56);
          showGoldpinsPopover(
            context: context,
            anchor: anchor,
            width: width,
            child: _StatusList(entries: sorted),
          );
        },
      ),
    );
  }
}

class _StatusList extends StatelessWidget {
  const _StatusList({required this.entries});

  final List<StatusEntry> entries;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: GoldpinsDivider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Builder(
                builder: (context) {
                  final e = entries[i];
                  final (fg, icon) = StatusIndicator.style(p, e.kind);
                  final action = e.onAction;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(icon, color: fg, size: 14),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.text, style: TextStyle(color: p.ink, fontSize: 12.5, height: 1.35)),
                            if (e.actionLabel != null && action != null) ...[
                              const SizedBox(height: 8),
                              GoldpinsButton(
                                label: e.actionLabel!,
                                size: GoldpinsControlSize.sm,
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  action();
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Tactile segmented tab bar for inspector tabs.
class SegmentedPillBar extends StatelessWidget {
  const SegmentedPillBar({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.compact = false,
    this.showBaseline = true,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final bool compact;
  final bool showBaseline;

  @override
  Widget build(BuildContext context) {
    return GoldpinsSegmentedControl<int>(
      compact: compact,
      showBaseline: showBaseline,
      selected: index,
      onChanged: onChanged,
      items: [for (var i = 0; i < labels.length; i++) (i, labels[i], null)],
    );
  }
}

/// Upstream sprite by resource name with a fallback chain; never leaves a blank.
///
/// Upstream canvases put the creature off-centre (usually low and to one side), so the drawing is
/// shifted until its visible pixels sit in the middle of the box, both ways. The pixel scale is not
/// changed by this, so sprites in the same list keep their relative sizes.
class SpriteImage extends StatelessWidget {
  const SpriteImage(this.name, {super.key, this.fallback, this.size, this.maxScale = 2});
  final String name;
  final String? fallback;
  final double? size;

  /// Largest whole-number magnification. Pixel art is only drawn at 1x, 2x, … so every source pixel
  /// stays square.
  final int maxScale;

  /// Native size of the upstream sprite sheets: creatures 68x56, items and balls 20x20.
  static Size? nativeSize(String n) {
    if (n.startsWith('bitem') || n.startsWith('_ball')) return const Size(20, 20);
    if (n.startsWith('b_') || n == 'b_egg') return const Size(68, 56);
    return null;
  }

  /// Whole-number scale for a sprite canvas of [native] size in a [box]; null means the canvas does not
  /// fit at 1x and is scaled down instead. Every sprite of a kind shares one canvas size, so all sprites in
  /// the same box get the same pixel size and keep their relative sizes.
  @visibleForTesting
  static int? integerScale(Size native, Size box, int maxScale) {
    final raw = math.min(box.width / native.width, box.height / native.height);
    if (raw < 1) return null;
    return raw.floor().clamp(1, maxScale);
  }

  /// Shift (in screen pixels) that moves the centre of the [opaque] area of a [canvas] drawn at [scale]
  /// onto the canvas centre. Rounded to whole screen pixels so pixel art stays crisp.
  @visibleForTesting
  static Offset centringShift(Size canvas, Rect opaque, double scale) => Offset(
    ((canvas.width / 2 - opaque.center.dx) * scale).roundToDouble(),
    ((canvas.height / 2 - opaque.center.dy) * scale).roundToDouble(),
  );

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    Widget missing() => Center(
      child: Icon(GoldpinsIcons.creature, size: size == null ? 22 : size! * 0.45, color: p.inkMuted),
    );
    Widget image(String n, Widget Function() orElse) => _CentredSprite(
      name: n,
      native: nativeSize(n),
      size: size,
      maxScale: maxScale,
      orElse: orElse,
    );
    if (name.isEmpty) return fallback == null ? missing() : image(fallback!, missing);
    return image(name, () => fallback == null ? missing() : image(fallback!, missing));
  }
}

/// Canvas size and the bounding box of a sprite's visible pixels, in source pixels.
typedef SpriteGeometry = ({Size canvas, Rect opaque});

/// Reads each sprite once and remembers where its visible pixels are.
abstract final class SpriteGeometryCache {
  static final _done = <String, SpriteGeometry?>{};
  static final _pending = <String, Future<SpriteGeometry?>>{};

  static bool isKnown(String name) => _done.containsKey(name);
  static SpriteGeometry? known(String name) => _done[name];

  static Future<SpriteGeometry?> load(String name) => _pending[name] ??= _measure(name).then((g) {
    _done[name] = g;
    _pending.remove(name);
    return g;
  });

  static Future<SpriteGeometry?> _measure(String name) async {
    try {
      final pack = await SpritePack.load();
      final raw = pack.bytesOf(name);
      if (raw == null) return null;
      final codec = await ui.instantiateImageCodec(raw);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width, h = img.height;
      final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      codec.dispose();
      if (bytes == null) return null;
      final opaque = opaqueBounds(bytes, w, h);
      return opaque == null ? null : (canvas: Size(w.toDouble(), h.toDouble()), opaque: opaque);
    } catch (_) {
      return null; // Missing or unreadable: drawn uncentred, and the image's own fallback takes over.
    }
  }

  /// Smallest rectangle holding every pixel with alpha above [threshold] in an RGBA buffer; null if none.
  @visibleForTesting
  static Rect? opaqueBounds(ByteData rgba, int width, int height, {int threshold = 8}) {
    var minX = width, minY = height, maxX = -1, maxY = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (rgba.getUint8((y * width + x) * 4 + 3) <= threshold) continue;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    if (maxX < 0) return null;
    return Rect.fromLTRB(minX.toDouble(), minY.toDouble(), maxX + 1.0, maxY + 1.0);
  }
}

class _CentredSprite extends StatefulWidget {
  const _CentredSprite({
    required this.name,
    required this.native,
    required this.size,
    required this.maxScale,
    required this.orElse,
  });

  final String name;
  final Size? native;
  final double? size;
  final int maxScale;
  final Widget Function() orElse;

  @override
  State<_CentredSprite> createState() => _CentredSpriteState();
}

class _CentredSpriteState extends State<_CentredSprite> {
  @override
  void initState() {
    super.initState();
    _ensure();
  }

  @override
  void didUpdateWidget(_CentredSprite old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) _ensure();
  }

  void _ensure() {
    final name = widget.name;
    if (SpriteGeometryCache.isKnown(name)) return;
    SpriteGeometryCache.load(name).then((_) {
      if (mounted && widget.name == name) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    final size = widget.size;
    final native = widget.native;
    // Until the sprite has been measured, hold its place empty rather than draw it off-centre and jump.
    final known = SpriteGeometryCache.isKnown(name);
    final geo = SpriteGeometryCache.known(name);

    return LayoutBuilder(
      builder: (context, c) {
        final canvas = geo?.canvas ?? native;
        final box = Size(
          size ?? (c.hasBoundedWidth ? c.maxWidth : (canvas?.width ?? 40) * widget.maxScale),
          size ?? (c.hasBoundedHeight ? c.maxHeight : (canvas?.height ?? 40) * widget.maxScale),
        );
        if (!known) return SizedBox(width: box.width, height: box.height);

        final k = native == null ? null : SpriteImage.integerScale(native, box, widget.maxScale);
        final Widget img;
        final double scale;
        final isArtwork = name.startsWith('b_') || name == 'b_egg';
        if (k != null) {
          scale = k.toDouble();
          img = Image(
            image: SpritePackImage(name),
            width: native!.width * k,
            height: native.height * k,
            filterQuality: isArtwork ? FilterQuality.medium : FilterQuality.none,
            fit: BoxFit.fill,
            errorBuilder: (_, _, _) => widget.orElse(),
          );
        } else {
          scale = canvas == null ? 1 : math.min(box.width / canvas.width, box.height / canvas.height);
          img = Image(
            image: SpritePackImage(name),
            width: canvas == null ? box.width : canvas.width * scale,
            height: canvas == null ? box.height : canvas.height * scale,
            filterQuality: FilterQuality.medium,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => widget.orElse(),
          );
        }
        final shift = geo == null ? Offset.zero : SpriteImage.centringShift(geo.canvas, geo.opaque, scale);
        return SizedBox(
          width: box.width,
          height: box.height,
          child: ClipRect(
            // Center loosens the box's tight constraints so the image keeps its own size and aspect;
            // the shift is paint-only and never changes layout.
            child: Center(
              child: Transform.translate(offset: shift, child: img),
            ),
          ),
        );
      },
    );
  }
}
