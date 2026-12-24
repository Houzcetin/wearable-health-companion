import 'package:flutter/material.dart';

import '../domain/habits.dart';

/// Colours of the chain at night (the spiral screen) and of the calendar.
class ChainColors {
  static const night = Color(0xFF0B1638);
  static const panel = Color(0xFF10214F);
  static const line = Color(0xFF1C2F66);
  static const track = Color(0xFF22356C);
  static const text = Color(0xFFF3F5F9);
  static const muted = Color(0xFFA9B4CF);
  static const volt = Color(0xFFD9F24B);
  static const earlier = Color(0xFF8C9BC4);
  static const freeze = Color(0xFF8FD3F4);
  static const missed = Color(0xFFF59A8F);
  static const slot = Color(0xFF2B3D72);
  static const rest = Color(0xFF52648F);
  static const progress = Color(0xFF7FD1AC);
}

/// A habit family's colour on the calendar: the fill of a done day, a light
/// tint for part of the goal, and the number drawn on a done day.
class HabitPalette {
  const HabitPalette(this.fill, this.tint, this.onFill);
  final Color fill, tint, onFill;

  static HabitPalette of(BuildContext context, HabitFamily family) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch ((family, dark)) {
      (HabitFamily.sleep, false) => const HabitPalette(Color(0xFF2346A0), Color(0xFFC9D4F0), Colors.white),
      (HabitFamily.move, false) => const HabitPalette(Color(0xFF1F7A55), Color(0xFFC3E3D4), Colors.white),
      (HabitFamily.calm, false) => const HabitPalette(Color(0xFF6A4BB5), Color(0xFFE2DAF4), Colors.white),
      (HabitFamily.day, false) => const HabitPalette(Color(0xFF8F5B0E), Color(0xFFF2E1C2), Colors.white),
      (HabitFamily.sleep, true) => const HabitPalette(Color(0xFF9DB3F2), Color(0xFF2A3D78), Color(0xFF0B1638)),
      (HabitFamily.move, true) => const HabitPalette(Color(0xFF7FD1AC), Color(0xFF1D4A46), Color(0xFF0B1638)),
      (HabitFamily.calm, true) => const HabitPalette(Color(0xFFBBA8F2), Color(0xFF3A2F6A), Color(0xFF0B1638)),
      (HabitFamily.day, true) => const HabitPalette(Color(0xFFF0C27A), Color(0xFF4A3A20), Color(0xFF0B1638)),
    };
  }

  /// A frozen day on the calendar.
  static Color freeze(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF24506A) : const Color(0xFFCFE9F7);
}

/// "23-day chain", "1-day chain", "No chain yet".
String chainLabel(int days) => days == 0 ? 'No chain yet' : '$days-day chain';

/// How many days a week, as said in the plan.
String daysPerWeekLabel(int days) => days == 7 ? 'Every day' : '$days days a week';
