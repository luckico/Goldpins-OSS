// SPDX-License-Identifier: GPL-3.0-or-later
//
// Console drawings copied from Kinkan (apps/kinkan/lib/src/ui/system_logo.dart).
import 'package:flutter/widgets.dart';

import 'cheat_library.dart';

class SystemLogo extends StatelessWidget {
  const SystemLogo(this.system, {super.key, this.size = 20});

  final CheatSystemId system;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _SystemLogoPainter(system));
}

class _SystemLogoPainter extends CustomPainter {
  _SystemLogoPainter(this.system);

  final CheatSystemId system;

  static const _ink = Color(0xFF352C42);

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..isAntiAlias = true;
    final outline = Paint()
      ..isAntiAlias = true
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    void shape(RRect bounds, Color color, {bool border = false}) {
      canvas.drawRRect(bounds, fill..color = color);
      if (border) canvas.drawRRect(bounds, outline);
    }

    void rect(double x, double y, double width, double height, double radius, Color color, {bool border = false}) =>
        shape(RRect.fromLTRBR(x, y, x + width, y + height, Radius.circular(radius)), color, border: border);

    void dot(double x, double y, double radius, Color color) =>
        canvas.drawCircle(Offset(x, y), radius, fill..color = color);

    void dpad(double x, double y, Color color) {
      rect(x - 2.5, y - 0.9, 5, 1.8, 0.45, color);
      rect(x - 0.9, y - 2.5, 1.8, 5, 0.45, color);
    }

    canvas.save();
    canvas.scale(size.width / 32, size.height / 32);
    switch (system) {
      case CheatSystemId.nds:
        rect(3, 3.2, 26, 11.8, 2.4, const Color(0xFFA6C1D5), border: true);
        rect(3, 16.8, 26, 12.0, 2.4, const Color(0xFFA6C1D5), border: true);
        rect(5.5, 15.0, 21, 1.8, 0.9, const Color(0xFF7FA0B8), border: true);
        rect(9, 4.9, 14, 8.4, 1.3, _ink);
        rect(10.5, 6.4, 11, 5.4, 0.6, const Color(0xFFD0EDF4));
        rect(9, 18.5, 14, 8.4, 1.3, _ink);
        rect(10.5, 20.0, 11, 5.4, 0.6, const Color(0xFFD0EDF4));
        dpad(6.0, 22.6, _ink);
        dot(26.0, 21.0, 0.72, _ink);
        dot(24.5, 22.5, 0.72, _ink);
        dot(27.5, 22.5, 0.72, _ink);
        dot(26.0, 24.0, 0.72, _ink);
      case CheatSystemId.gba:
        const controls = Color(0xFFE4E1EF);
        final shell = Path()
          ..moveTo(8, 7.8)
          ..quadraticBezierTo(16, 6.8, 24, 7.8)
          ..lineTo(28.5, 9.3)
          ..quadraticBezierTo(30.1, 9.8, 30.5, 12.0)
          ..lineTo(31, 18.5)
          ..quadraticBezierTo(31.2, 22, 28.4, 23.3)
          ..quadraticBezierTo(16, 28, 3.6, 23.3)
          ..quadraticBezierTo(0.8, 22, 1, 18.5)
          ..lineTo(1.5, 12.0)
          ..quadraticBezierTo(1.9, 9.8, 3.5, 9.3)
          ..close();
        rect(2.4, 8.2, 5.8, 3.8, 1.5, controls, border: true);
        rect(23.8, 8.2, 5.8, 3.8, 1.5, controls, border: true);
        canvas.drawPath(shell, fill..color = const Color(0xFF7763C8));
        canvas.drawPath(shell, outline);
        rect(8.7, 9.4, 14.6, 13.5, 2, _ink);
        rect(10.4, 11.3, 11.2, 7.5, 0.55, const Color(0xFFCBD2DC));
        rect(13.1, 20.5, 5.8, 0.65, 0.3, const Color(0xFFAA9CC1));
        dpad(5.1, 14.9, controls);
        dot(6.7, 19.3, 0.65, controls);
        dot(6.7, 21.1, 0.65, controls);
        dot(25.15, 15.6, 1.15, controls);
        dot(27.85, 14.6, 1.15, controls);
        dot(25.25, 10.7, 0.6, const Color(0xFFC9DB8B));
        canvas.save();
        canvas.translate(24.7, 19.5);
        canvas.rotate(-0.29);
        rect(0, 0, 3.8, 0.65, 0.32, _ink);
        rect(0, 1.25, 3.8, 0.65, 0.32, _ink);
        rect(0, 2.5, 3.8, 0.65, 0.32, _ink);
        canvas.restore();
      case CheatSystemId.ps1:
        // L1 / R1 shoulder triggers peeking behind the top domes.
        rect(5.4, 7.0, 5.2, 3.0, 1.3, const Color(0xFF9EA2B0), border: true);
        rect(21.4, 7.0, 5.2, 3.0, 1.3, const Color(0xFF9EA2B0), border: true);
        // Unified DualShock silhouette with angled ergonomic grips.
        final psShell = Path()
          ..moveTo(8.5, 8.8)
          ..lineTo(23.5, 8.8)
          ..cubicTo(27.5, 8.8, 29.8, 11.5, 30.2, 15.6)
          ..cubicTo(30.6, 19.8, 30.4, 24.4, 28.0, 25.4)
          ..cubicTo(25.6, 26.3, 23.6, 23.4, 22.0, 20.6)
          ..quadraticBezierTo(20.6, 19.6, 16.0, 19.6)
          ..quadraticBezierTo(11.4, 19.6, 10.0, 20.6)
          ..cubicTo(8.4, 23.4, 6.4, 26.3, 4.0, 25.4)
          ..cubicTo(1.6, 24.4, 1.4, 19.8, 1.8, 15.6)
          ..cubicTo(2.2, 11.5, 4.5, 8.8, 8.5, 8.8)
          ..close();
        canvas.drawPath(psShell, fill..color = const Color(0xFFD2D4DC));
        canvas.drawPath(psShell, outline);
        // Subtle circular control recesses.
        dot(8.2, 14.3, 3.7, const Color(0xFFC1C4CF));
        dot(23.8, 14.3, 3.7, const Color(0xFFC1C4CF));
        dpad(8.2, 14.3, _ink);
        // SELECT / START.
        rect(13.2, 13.7, 2.1, 1.0, 0.45, const Color(0xFF6B6F80));
        rect(16.7, 13.7, 2.1, 1.0, 0.45, const Color(0xFF6B6F80));
        // Dual analog sticks.
        dot(12.5, 18.6, 2.15, _ink);
        dot(12.5, 18.6, 1.35, const Color(0xFF7B8091));
        dot(19.5, 18.6, 2.15, _ink);
        dot(19.5, 18.6, 1.35, const Color(0xFF7B8091));
        // Face buttons (Triangle, Square, Circle, Cross).
        dot(23.8, 12.1, 1.05, const Color(0xFF35B88B));
        dot(21.6, 14.3, 1.05, const Color(0xFFD97AB8));
        dot(26.0, 14.3, 1.05, const Color(0xFFE35B5B));
        dot(23.8, 16.5, 1.05, const Color(0xFF5B8EE6));
      case CheatSystemId.psp:
        const controls = Color(0xFFA4A9BC);
        final shell = Path()
          ..moveTo(5, 9.2)
          ..lineTo(27, 9.2)
          ..cubicTo(29, 9.2, 31.1, 12.8, 31.1, 16)
          ..cubicTo(31.1, 19.2, 29.4, 22.7, 27, 22.7)
          ..lineTo(5, 22.7)
          ..cubicTo(2.6, 22.7, 0.9, 19.2, 0.9, 16)
          ..cubicTo(0.9, 12.8, 3, 9.2, 5, 9.2)
          ..close();
        canvas.drawPath(shell, fill..color = const Color(0xFF22232E));
        canvas.drawPath(
          shell,
          Paint()
            ..isAntiAlias = true
            ..color = const Color(0xFF777B91)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
        rect(7.4, 10.5, 17.2, 9.7, 0.5, const Color(0xFFAFBDD4));
        rect(8.05, 11.15, 15.9, 8.4, 0.3, const Color(0xFF818FAA));
        rect(3.7, 12.2, 1.35, 1.3, 0.38, controls);
        rect(2.4, 13.6, 1.3, 1.35, 0.38, controls);
        rect(5.05, 13.6, 1.3, 1.35, 0.38, controls);
        rect(3.7, 15.05, 1.35, 1.3, 0.38, controls);
        dot(4.45, 18.8, 1.4, const Color(0xFF8B92A6));
        dot(27.6, 12.5, 0.9, controls);
        dot(26.05, 14.15, 0.9, controls);
        dot(29.15, 14.15, 0.9, controls);
        dot(27.6, 15.8, 0.9, controls);
        dot(28.8, 18.4, 0.48, const Color(0xFFB0CC99));
        rect(7.6, 21.05, 2.3, 0.75, 0.36, controls);
        rect(10.8, 21.05, 1.55, 0.75, 0.36, controls);
        rect(19.65, 21.05, 1.55, 0.75, 0.36, controls);
        rect(22.1, 21.05, 2.3, 0.75, 0.36, controls);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SystemLogoPainter oldDelegate) => oldDelegate.system != system;
}
