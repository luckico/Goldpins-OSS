// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:math' as math;

import 'package:flutter/widgets.dart';


/// Line-art motif drawn behind a game's cards and workspace header.
enum GameMotif { ball, star, facets, rings, split, chevrons, rays, bolt, stripes, grid, claw, leaf, crest }

/// Identity of one game: short code, colour and motif.
@immutable
class GameTheme {
  const GameTheme(this.code, this.color, this.motif);

  final String code;
  final Color color;
  final GameMotif motif;

  static const pokemon = GameTheme('PKM', Color(0xFFD33428), GameMotif.ball);
  static const monsterHunter = GameTheme('MH', Color(0xFFDB8A38), GameMotif.claw);
  static const animalCrossing = GameTheme('AC', Color(0xFF5BB56B), GameMotif.leaf);
  static const fireEmblem = GameTheme('FE', Color(0xFF3B64B5), GameMotif.crest);
  static const neutral = GameTheme('', Color(0xFFFFD400), GameMotif.grid);

  /// Theme for a save by engine game id (the upstream version name) and generation.
  static GameTheme forGame(String? gameId, int generation) {
    final id = gameId ?? '';
    final known = _byVersion[id];
    if (known != null) return known;
    final motif = switch (generation) {
      1 => GameMotif.ball,
      2 => GameMotif.star,
      3 => GameMotif.facets,
      4 => GameMotif.rings,
      5 => GameMotif.split,
      6 => GameMotif.chevrons,
      7 => GameMotif.rays,
      8 => GameMotif.bolt,
      9 => GameMotif.stripes,
      _ => GameMotif.grid,
    };
    return GameTheme(id.toUpperCase(), neutral.color, motif);
  }

  /// Every registered game version (for checks over the whole set).
  static Iterable<GameTheme> get all => _byVersion.values;

  // Colours carry the code's text: black text only on fills light enough for 7:1, light text at 4.5:1 or
  // better (checked in responsive_test). Themes darken or lighten a fill that would vanish on the page.
  static const _byVersion = <String, GameTheme>{
    // Generation 1
    'RD': GameTheme('RD', Color(0xFFD3352B), GameMotif.ball),
    'GN': GameTheme('GN', Color(0xFF54AE70), GameMotif.ball),
    'BU': GameTheme('BU', Color(0xFF2F5FD0), GameMotif.ball),
    'YW': GameTheme('YW', Color(0xFFF2C500), GameMotif.ball),
    // Generation 2
    'GD': GameTheme('GD', Color(0xFFD2A02A), GameMotif.star),
    'SI': GameTheme('SI', Color(0xFF356EA8), GameMotif.star),
    'C': GameTheme('C', Color(0xFF4FC3E6), GameMotif.star),
    // Generation 3
    'R': GameTheme('R', Color(0xFFC0272D), GameMotif.facets),
    'S': GameTheme('S', Color(0xFF2358C2), GameMotif.facets),
    'E': GameTheme('E', Color(0xFF3CB077), GameMotif.facets),
    'FR': GameTheme('FR', Color(0xFFBE4F22), GameMotif.facets),
    'LG': GameTheme('LG', Color(0xFF58B33F), GameMotif.facets),
    // Generation 4
    'D': GameTheme('D', Color(0xFF7FA9DC), GameMotif.rings),
    'P': GameTheme('P', Color(0xFFE2A3BF), GameMotif.rings),
    'Pt': GameTheme('PT', Color(0xFF5E4FD6), GameMotif.rings),
    'HG': GameTheme('HG', Color(0xFFDDA83A), GameMotif.rings),
    'SS': GameTheme('SS', Color(0xFF3A73B5), GameMotif.rings),
    // Generation 5
    'B': GameTheme('B', Color(0xFF3A55C8), GameMotif.split),
    'W': GameTheme('W', Color(0xFFE8963A), GameMotif.split),
    'B2': GameTheme('B2', Color(0xFF2B67AA), GameMotif.split),
    'W2': GameTheme('W2', Color(0xFF247F7A), GameMotif.split),
    // Generation 6
    'X': GameTheme('X', Color(0xFF2F72C4), GameMotif.chevrons),
    'Y': GameTheme('Y', Color(0xFFD0374E), GameMotif.chevrons),
    'OR': GameTheme('OR', Color(0xFFC63D2C), GameMotif.chevrons),
    'AS': GameTheme('AS', Color(0xFF2E70C9), GameMotif.chevrons),
    // Generation 7
    'SN': GameTheme('SN', Color(0xFFF08A1C), GameMotif.rays),
    'MN': GameTheme('MN', Color(0xFF6A4BC0), GameMotif.rays),
    'US': GameTheme('US', Color(0xFFBA5323), GameMotif.rays),
    'UM': GameTheme('UM', Color(0xFF4C5BC0), GameMotif.rays),
    'GP': GameTheme('GP', Color(0xFFE9B21F), GameMotif.rays),
    'GE': GameTheme('GE', Color(0xFFC39358), GameMotif.rays),
    // Generation 8
    'SW': GameTheme('SW', Color(0xFF35A6E1), GameMotif.bolt),
    'SH': GameTheme('SH', Color(0xFFD03169), GameMotif.bolt),
    'BD': GameTheme('BD', Color(0xFF709EDD), GameMotif.bolt),
    'SP': GameTheme('SP', Color(0xFFDA80A9), GameMotif.bolt),
    'PLA': GameTheme('PLA', Color(0xFF7BA876), GameMotif.bolt),
    // Generation 9
    'SL': GameTheme('SL', Color(0xFFCC412B), GameMotif.stripes),
    'VL': GameTheme('VL', Color(0xFF8A44C9), GameMotif.stripes),
  };
}

/// Draws a game motif as flat solid shapes in [color], anchored to the right edge.
class GameMotifPainter extends CustomPainter {
  GameMotifPainter({required this.motif, required this.color});

  final GameMotif motif;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final fill = Paint()..color = color;
    final w = size.width, h = size.height;
    final c = Offset(w - h * 0.42, h * 0.5);
    final r = h * 0.62;
    Path poly(List<Offset> pts) => Path()..addPolygon(pts, true);

    switch (motif) {
      case GameMotif.ball:
        canvas.drawPath(
          Path.combine(
            PathOperation.difference,
            Path()..addOval(Rect.fromCircle(center: c, radius: r)),
            Path()
              ..addRect(Rect.fromCenter(center: c, width: r * 2.2, height: r * 0.16))
              ..addOval(Rect.fromCircle(center: c, radius: r * 0.3)),
          ),
          fill,
        );
        canvas.drawCircle(c, r * 0.16, fill);
      case GameMotif.star:
        canvas.drawPath(
          poly([
            for (var i = 0; i < 8; i++)
              c + Offset(math.cos(math.pi / 4 * i - math.pi / 2), math.sin(math.pi / 4 * i - math.pi / 2)) * (i.isEven ? r : r * 0.3),
          ]),
          fill,
        );
      case GameMotif.facets:
        canvas.drawPath(poly([for (var i = 0; i < 6; i++) c + Offset(math.cos(math.pi / 3 * i + math.pi / 6), math.sin(math.pi / 3 * i + math.pi / 6)) * r]), fill);
      case GameMotif.rings:
        canvas.drawPath(
          Path.combine(
            PathOperation.difference,
            Path()..addOval(Rect.fromCircle(center: c, radius: r)),
            Path()..addOval(Rect.fromCircle(center: c, radius: r * 0.62)),
          ),
          fill,
        );
        canvas.drawCircle(c, r * 0.3, fill);
      case GameMotif.split:
        canvas.drawPath(poly([Offset(w - h * 0.55, 0), Offset(w, 0), Offset(w, h), Offset(w - h * 0.95, h)]), fill);
      case GameMotif.chevrons:
        for (var i = 0; i < 2; i++) {
          final x = w - h * 1.05 + i * h * 0.42;
          canvas.drawPath(
            poly([Offset(x, 0), Offset(x + h * 0.22, 0), Offset(x + h * 0.72, h * 0.5), Offset(x + h * 0.22, h), Offset(x, h), Offset(x + h * 0.5, h * 0.5)]),
            fill,
          );
        }
      case GameMotif.rays:
        final o = Offset(w, 0);
        canvas.drawCircle(o, h * 0.42, fill);
        for (var i = 0; i < 5; i++) {
          final a0 = math.pi / 2 + math.pi / 2 * (i + 0.15) / 5;
          final a1 = math.pi / 2 + math.pi / 2 * (i + 0.55) / 5;
          canvas.drawPath(poly([o, o + Offset(math.cos(a0), math.sin(a0)) * h * 1.3, o + Offset(math.cos(a1), math.sin(a1)) * h * 1.3]), fill);
        }
      case GameMotif.bolt:
        canvas.drawPath(
          poly([
            Offset(w - h * 0.25, 0),
            Offset(w - h * 0.62, h * 0.55),
            Offset(w - h * 0.4, h * 0.55),
            Offset(w - h * 0.7, h),
            Offset(w - h * 0.45, h),
            Offset(w - h * 0.12, h * 0.42),
            Offset(w - h * 0.34, h * 0.42),
            Offset(w - h * 0.02, 0),
          ]),
          fill,
        );
      case GameMotif.stripes:
        for (var i = 0; i < 3; i++) {
          final x = w - h * 1.1 + i * h * 0.36;
          canvas.drawPath(poly([Offset(x, h), Offset(x + h * 0.6, 0), Offset(x + h * 0.78, 0), Offset(x + h * 0.18, h)]), fill);
        }
      case GameMotif.grid:
        for (var i = 0; i < 3; i++) {
          for (var j = 0; j < 3; j++) {
            canvas.drawRect(Rect.fromLTWH(w - h * 0.9 + i * h * 0.28, h * 0.12 + j * h * 0.28, h * 0.2, h * 0.2), fill);
          }
        }
      case GameMotif.claw:
        for (var i = 0; i < 3; i++) {
          final x = w - h * 0.95 + i * h * 0.3;
          canvas.drawPath(poly([Offset(x + h * 0.12, 0), Offset(x + h * 0.24, 0), Offset(x + h * 0.04, h), Offset(x - h * 0.06, h)]), fill);
        }
      case GameMotif.leaf:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - r, c.dy + r * 0.6)
            ..quadraticBezierTo(c.dx - r * 0.2, c.dy - r * 1.1, c.dx + r, c.dy - r * 0.7)
            ..quadraticBezierTo(c.dx + r * 0.7, c.dy + r * 0.8, c.dx - r, c.dy + r * 0.6)
            ..close(),
          fill,
        );
      case GameMotif.crest:
        canvas.drawPath(
          poly([
            Offset(c.dx - r * 0.7, c.dy - r * 0.8),
            Offset(c.dx + r * 0.7, c.dy - r * 0.8),
            Offset(c.dx + r * 0.7, c.dy + r * 0.1),
            Offset(c.dx, c.dy + r * 0.95),
            Offset(c.dx - r * 0.7, c.dy + r * 0.1),
          ]),
          fill,
        );
    }
  }

  @override
  bool shouldRepaint(GameMotifPainter old) => old.motif != motif || old.color != color;
}

/// Game motif as a decorative layer for a card.
class GameArt extends StatelessWidget {
  const GameArt({super.key, required this.game, this.alpha = 0.18});

  final GameTheme game;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: GameMotifPainter(motif: game.motif, color: game.color.withValues(alpha: alpha)),
        size: Size.infinite,
      ),
    );
  }
}
