// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/widgets.dart';

import 'icons.dart';
import 'industrial.dart';
import 'theme.dart';

/// Colour coding for the Pokémon module: types, stats and HP. Tuned for the paper surfaces of the
/// industrial palette; every coded value also shows its name or number, colour is never the only cue.
abstract final class PokemonColors {
  /// Indexed by upstream type id (Normal … Fairy).
  static const types = <Color>[
    Color(0xFF9A9A86), // Normal
    Color(0xFFB5452E), // Fighting
    Color(0xFF7E8FD6), // Flying
    Color(0xFF9A4C9A), // Poison
    Color(0xFFC9A24A), // Ground
    Color(0xFFA89238), // Rock
    Color(0xFF8FA12A), // Bug
    Color(0xFF6A5A96), // Ghost
    Color(0xFF8E97A8), // Steel
    Color(0xFFE0682E), // Fire
    Color(0xFF4F7FD9), // Water
    Color(0xFF5EA046), // Grass
    Color(0xFFE5B800), // Electric
    Color(0xFFE2557A), // Psychic
    Color(0xFF6CC2C2), // Ice
    Color(0xFF5D44C8), // Dragon
    Color(0xFF5B4A40), // Dark
    Color(0xFFD88AB0), // Fairy
  ];

  /// HP, Atk, Def, SpA, SpD, Spe (display order).
  static const stats = <Color>[
    Color(0xFF3FA34D),
    Color(0xFFE0682E),
    Color(0xFFD9A800),
    Color(0xFF4F7FD9),
    Color(0xFF2E9A8F),
    Color(0xFFD8557A),
  ];

  /// Gender symbols: blue ♂, pink ♀ (both above 4:1 on paper).
  static const male = Color(0xFF2F6FD0);
  static const female = Color(0xFFD23F7E);

  /// Contest condition colours: Cool, Beauty, Cute, Clever, Tough, Sheen.
  static const contest = <Color>[
    Color(0xFFE5484D),
    Color(0xFF3E7BFA),
    Color(0xFFEC6FA6),
    Color(0xFF30A46C),
    Color(0xFFE2B400),
    Color(0xFFA3A8AE),
  ];

  /// Box marking toggle states (blue / pink).
  static const markBlue = Color(0xFF3E7BFA);
  static const markPink = Color(0xFFEC5A93);

  /// Icon for a gender (drawn from the icon font so it lines up with text); null for genderless.
  static IconData? genderIcon(int g) => switch (g) {
    0 => GoldpinsIcons.male,
    1 => GoldpinsIcons.female,
    _ => null,
  };

  static Color? gender(int g) => switch (g) {
    0 => male,
    1 => female,
    _ => null,
  };

  static Color type(int id) => id >= 0 && id < types.length ? types[id] : const Color(0xFF85878C);

  static Color hp(double fraction, GoldpinsPalette p) =>
      fraction > 0.5 ? p.success : (fraction > 0.2 ? const Color(0xFFD9A800) : p.danger);

  /// Ink or paper, whichever reads better on [c].
  static Color onColor(Color c) {
    const ink = Color(0xFF0D0E10);
    const paper = Color(0xFFFAFAF8);
    double ratio(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
    }

    return ratio(c, ink) >= ratio(c, paper) ? ink : paper;
  }
}

/// Small chamfered tag in a type's colour with the type's name.
class TypeTag extends StatelessWidget {
  const TypeTag({super.key, required this.type, required this.label});

  final int type;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = PokemonColors.type(type);
    return ChamferBox(
      color: c,
      cut: 4,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(label.toUpperCase(), style: labelStyle(PokemonColors.onColor(c), size: 10, weight: FontWeight.w800)),
    );
  }
}

/// Small chamfered square in a type's colour, for menus and lists where a full tag is too wide.
class TypeSwatch extends StatelessWidget {
  const TypeSwatch({super.key, required this.type, this.size = 12});

  final int type;
  final double size;

  @override
  Widget build(BuildContext context) =>
      ChamferBox(color: PokemonColors.type(type), cut: 3, width: size, height: size, child: const SizedBox.shrink());
}

/// Segmented gauge: discrete 1 pt-gapped cells, the industrial take on a pixel HP bar.
/// Plain solid bar on a muted track (party HP).
class ValueBar extends StatelessWidget {
  const ValueBar({super.key, required this.fraction, required this.color, this.height = 3});

  final double fraction;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: fraction.clamp(0.0, 1.0)),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => SizedBox(
        height: height,
        child: ColoredBox(
          color: p.surfaceMuted,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: t, heightFactor: 1, child: ColoredBox(color: color)),
          ),
        ),
      ),
    );
  }
}

class SegmentGauge extends StatelessWidget {
  const SegmentGauge({super.key, required this.fraction, required this.color, this.height = 6, this.cell = 4});

  final double fraction;
  final Color color;
  final double height;
  final double cell;

  @override
  Widget build(BuildContext context) {
    final p = GoldpinsPalette.of(context);
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: fraction.clamp(0.0, 1.0)),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => SizedBox(
        height: height,
        child: CustomPaint(
          painter: _SegmentPainter(fraction: t, color: color, track: p.surfaceMuted, cell: cell),
          size: Size(double.infinity, height),
        ),
      ),
    );
  }
}

class _SegmentPainter extends CustomPainter {
  _SegmentPainter({required this.fraction, required this.color, required this.track, required this.cell});

  final double fraction;
  final Color color;
  final Color track;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 1.0;
    final n = ((size.width + gap) / (cell + gap)).floor().clamp(1, 1000);
    final w = (size.width - gap * (n - 1)) / n;
    final lit = fraction <= 0 ? 0 : (fraction * n).ceil().clamp(1, n);
    final on = Paint()..color = color;
    final off = Paint()..color = track;
    for (var i = 0; i < n; i++) {
      canvas.drawRect(Rect.fromLTWH(i * (w + gap), 0, w, size.height), i < lit ? on : off);
    }
  }

  @override
  bool shouldRepaint(_SegmentPainter old) =>
      old.fraction != fraction || old.color != color || old.track != track || old.cell != cell;
}
