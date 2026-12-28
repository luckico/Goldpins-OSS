// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

import 'theme.dart';

enum Corner { topLeft, topRight, bottomRight, bottomLeft }

/// Rectangle with 45-degree cut corners; the signature shape of the interface.
class ChamferBorder extends ShapeBorder {
  const ChamferBorder({
    this.cut = GoldpinsMetrics.cutMd,
    this.side = BorderSide.none,
    this.corners = const {Corner.topRight, Corner.bottomLeft},
  });

  final double cut;
  final BorderSide side;
  final Set<Corner> corners;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  Path _path(Rect r) {
    final c = cut.clamp(0.0, r.shortestSide / 2);
    double d(Corner k) => corners.contains(k) ? c : 0.0;
    final tl = d(Corner.topLeft), tr = d(Corner.topRight), br = d(Corner.bottomRight), bl = d(Corner.bottomLeft);
    return Path()
      ..moveTo(r.left + tl, r.top)
      ..lineTo(r.right - tr, r.top)
      ..lineTo(r.right, r.top + tr)
      ..lineTo(r.right, r.bottom - br)
      ..lineTo(r.right - br, r.bottom)
      ..lineTo(r.left + bl, r.bottom)
      ..lineTo(r.left, r.bottom - bl)
      ..lineTo(r.left, r.top + tl)
      ..close();
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(
      _path(rect.deflate(side.width / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = side.width
        ..strokeJoin = StrokeJoin.miter
        ..color = side.color,
    );
  }

  @override
  ShapeBorder scale(double t) => ChamferBorder(cut: cut * t, side: side.scale(t), corners: corners);
}

/// Chamfered, filled and outlined container. Clips its child to the shape.
class ChamferBox extends StatelessWidget {
  const ChamferBox({
    super.key,
    required this.child,
    this.color,
    this.borderColor,
    this.borderWidth = GoldpinsMetrics.strokeHairline,
    this.cut = GoldpinsMetrics.cutMd,
    this.corners = const {Corner.topRight, Corner.bottomLeft},
    this.padding,
    this.width,
    this.height,
    this.duration,
    this.elevation = 0,
  });

  final Widget child;
  final Color? color;
  final Color? borderColor;
  final double borderWidth;
  final double cut;
  final Set<Corner> corners;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Duration? duration;

  /// 0: flat; > 0: floating layer shadow (dialogs, sheets, menus).
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final shape = ChamferBorder(
      cut: cut,
      corners: corners,
      side: borderColor == null ? BorderSide.none : BorderSide(color: borderColor!, width: borderWidth),
    );
    final decoration = ShapeDecoration(
      color: color,
      shape: shape,
      shadows: elevation > 0 ? GoldpinsPalette.of(context).floatShadow : null,
    );
    final inner = padding == null ? child : Padding(padding: padding!, child: child);
    final clipped = ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: inner,
    );
    Widget box = duration != null
        ? AnimatedContainer(duration: duration!, width: width, height: height, decoration: decoration, child: clipped)
        : Container(width: width, height: height, decoration: decoration, child: clipped);
    return box;
  }
}

/// Section code tag: a small chamfered block with a two-digit number or short code.
class CodeChip extends StatelessWidget {
  const CodeChip(this.code, {super.key, this.color, this.foreground});

  final String code;
  final Color? color;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    return ChamferBox(
      color: color ?? p.signal,
      cut: 4,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(code, style: labelStyle(foreground ?? p.signalFg, size: 10, weight: FontWeight.w800)),
    );
  }
}
