import 'dart:math' as math;

import 'ozzie_look.dart';

/// Ozzie's five moods, as stored in public.characters.mood.
enum OzzieMood {
  energized,
  content,
  sleepy,
  sluggish,
  proud;

  static OzzieMood parse(Object? value) => OzzieMood.values.firstWhere(
    (mood) => mood.name == value,
    orElse: () => OzzieMood.content,
  );
}

/// One day of rings from public.daily_rings. Progress is 0–1, null without data.
class RingDay {
  const RingDay({
    required this.date,
    this.sleep,
    this.move,
    this.windDown,
    this.sleepGoalMinutes = 420,
    this.stepGoal = 7000,
    this.bedtimeTarget = '23:30',
    this.points = 0,
  });

  factory RingDay.fromJson(Map<String, dynamic> json) {
    double? progress(Object? value) =>
        value is num ? value.toDouble().clamp(0.0, 1.0) : value is String ? double.tryParse(value)?.clamp(0.0, 1.0) : null;
    return RingDay(
      date: DateTime.parse(json['date'] as String),
      sleep: progress(json['sleep_progress']),
      move: progress(json['move_progress']),
      windDown: progress(json['wind_down_progress']),
      sleepGoalMinutes: (json['sleep_goal_min'] as num?)?.round() ?? 420,
      stepGoal: (json['step_goal'] as num?)?.round() ?? 7000,
      bedtimeTarget: json['bedtime_target'] as String? ?? '23:30',
      points: (json['points'] as num?)?.round() ?? 0,
    );
  }

  final DateTime date;
  final double? sleep, move, windDown;
  final int sleepGoalMinutes, stepGoal, points;
  final String bedtimeTarget;

  static bool _closed(double? value) => value != null && value >= 1;
  bool get sleepClosed => _closed(sleep);
  bool get moveClosed => _closed(move);
  bool get windDownClosed => _closed(windDown);

  /// Steps until Move closes, to the nearest hundred.
  int get stepsLeft => ((1 - (move ?? 0)) * stepGoal / 100).round() * 100;
  int get closedCount => [sleepClosed, moveClosed, windDownClosed].where((c) => c).length;
}

/// Level n starts at 25 * n * (n - 1) XP, as public.game_level computes it.
int xpForLevel(int level) => 25 * level * (level - 1);

int levelForXp(int xp) => math.max(1, ((1 + math.sqrt(1 + 0.16 * math.max(xp, 0))) / 2).floor());

/// Ozzie's title grows with the level; his look is the user's choice.
String gearTitle(int level) => level >= 35
    ? 'Legend'
    : level >= 20
    ? 'Racer'
    : level >= 10
    ? 'Runner'
    : level >= 4
    ? 'Jogger'
    : 'Rookie';

class GameState {
  const GameState({
    this.name = 'Ozzie',
    this.look = const OzzieLook(),
    this.level = 1,
    this.xp = 0,
    this.mood = OzzieMood.content,
    this.moodReason,
    this.takeItEasy = false,
    this.streak = 0,
    this.bestStreak = 0,
    this.freezeAvailable = true,
    this.days = const [],
    required this.today,
  });

  final String name;
  final OzzieLook look;
  final int level, xp, streak, bestStreak;
  final OzzieMood mood;
  final String? moodReason;

  /// Today's body signals say not to push, whatever the mood.
  final bool takeItEasy;
  final bool freezeAvailable;

  /// Up to the last seven days of rings, oldest first. Days without rows are absent.
  final List<RingDay> days;
  final DateTime today;

  GameState copyWith({OzzieMood? mood, String? moodReason, bool? takeItEasy}) => GameState(
    name: name,
    look: look,
    level: level,
    xp: xp,
    mood: mood ?? this.mood,
    moodReason: moodReason ?? this.moodReason,
    takeItEasy: takeItEasy ?? this.takeItEasy,
    streak: streak,
    bestStreak: bestStreak,
    freezeAvailable: freezeAvailable,
    days: days,
    today: today,
  );

  RingDay? get todayRings {
    for (final day in days) {
      if (_sameDate(day.date, today)) return day;
    }
    return null;
  }

  bool get hasRings => days.isNotEmpty;

  int get weekPoints => days.fold(0, (sum, day) => sum + day.points);

  /// XP into the current level and the XP the level spans.
  (int, int) get levelProgress {
    final start = xpForLevel(level);
    final span = xpForLevel(level + 1) - start;
    return ((xp - start).clamp(0, span), span);
  }

  String get title => switch (mood) {
    OzzieMood.energized => '$name is energized',
    OzzieMood.content => '$name is feeling good',
    OzzieMood.sleepy => '$name is sleepy',
    OzzieMood.sluggish => '$name feels slow',
    OzzieMood.proud => '$name is proud',
  };

  /// Why Ozzie feels this way, in plain words.
  String get reason => switch (moodReason) {
    'short_sleep' => 'Last night was shorter than your sleep goal.',
    'less_sleep' => 'You slept less than usual.',
    'strain' => 'Your body shows more strain than usual today.',
    'steady' => 'Resting heart rate or HRV is outside your usual range today.',
    'all_rings' => 'You closed all three rings yesterday.',
    'rested_and_active' => 'You slept well and closed Move yesterday.',
    'quiet_days' => 'The last two days were quieter than usual.',
    'no_data' => '$name needs a day of data to get going.',
    _ => 'Nothing unusual since yesterday.',
  };
}

bool _sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
