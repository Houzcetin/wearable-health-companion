import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/daily_metrics.dart';

/// Where a habit's daily result comes from.
enum HabitSource {
  /// Judged from the bracelet's synced day; nothing to tap.
  bracelet,

  /// The user holds a button once a day.
  tap,
}

/// The colour family a habit is drawn in.
enum HabitFamily { sleep, move, calm, day }

/// The catalogue, as stored in public.habits.key.
enum HabitKey {
  sleep7h('sleep_7h'),
  bedBy2330('bed_by_2330'),
  steadyWake('steady_wake'),
  steps7000('steps_7000'),
  activeZone20('active_zone_20'),
  workout('workout'),
  daylight('daylight'),
  screensOff('screens_off'),
  noLateCaffeine('no_late_caffeine'),
  stretch('stretch'),
  breathe('breathe'),
  water('water');

  const HabitKey(this.code);
  final String code;

  static HabitKey? fromCode(Object? code) => values.where((key) => key.code == code).firstOrNull;

  HabitSpec get spec => habitCatalog.firstWhere((spec) => spec.key == this);
}

/// The most habits someone can have at once (the database agrees).
const maxHabits = 5;

/// Days a chain needs to go round the spiral once: the median time to a habit
/// feeling automatic in Lally et al. (2010).
const chainRound = 66;

/// How many recent days the usual wake time is taken from.
const usualWakeDays = 180;

class HabitSpec {
  const HabitSpec({
    required this.key,
    required this.name,
    required this.why,
    required this.source,
    required this.icon,
    required this.family,
    this.defaultDaysPerWeek = 7,
  });

  final HabitKey key;
  final String name, why;
  final HabitSource source;
  final IconData icon;
  final HabitFamily family;
  final int defaultDaysPerWeek;
}

const habitCatalog = [
  HabitSpec(
    key: HabitKey.sleep7h,
    name: 'Sleep 7 hours',
    why: 'Counted from your bracelet each morning',
    source: HabitSource.bracelet,
    icon: Icons.bedtime_outlined,
    family: HabitFamily.sleep,
  ),
  HabitSpec(
    key: HabitKey.bedBy2330,
    name: 'In bed by 23:30',
    why: 'A steady bedtime helps you fall asleep',
    source: HabitSource.bracelet,
    icon: Icons.bed_outlined,
    family: HabitFamily.sleep,
  ),
  HabitSpec(
    key: HabitKey.steadyWake,
    name: 'Wake at a steady time',
    why: 'Within 30 minutes of your usual time',
    source: HabitSource.bracelet,
    icon: Icons.alarm,
    family: HabitFamily.sleep,
  ),
  HabitSpec(
    key: HabitKey.steps7000,
    name: 'Walk 7,000 steps',
    why: 'Counted from your bracelet',
    source: HabitSource.bracelet,
    icon: Icons.directions_walk,
    family: HabitFamily.move,
  ),
  HabitSpec(
    key: HabitKey.activeZone20,
    name: '20 active zone minutes',
    why: 'Brisk walks and workouts both count',
    source: HabitSource.bracelet,
    icon: Icons.local_fire_department_outlined,
    family: HabitFamily.move,
  ),
  HabitSpec(
    key: HabitKey.workout,
    name: 'Work out',
    why: 'Any workout your bracelet records',
    source: HabitSource.bracelet,
    icon: Icons.directions_run,
    family: HabitFamily.move,
    defaultDaysPerWeek: 3,
  ),
  HabitSpec(
    key: HabitKey.daylight,
    name: 'Morning daylight',
    why: '10 minutes outside soon after waking',
    source: HabitSource.tap,
    icon: Icons.wb_sunny_outlined,
    family: HabitFamily.day,
  ),
  HabitSpec(
    key: HabitKey.screensOff,
    name: 'Screens off by 23:00',
    why: 'Phone on the charger, out of reach',
    source: HabitSource.tap,
    icon: Icons.phonelink_erase,
    family: HabitFamily.calm,
  ),
  HabitSpec(
    key: HabitKey.noLateCaffeine,
    name: 'No caffeine after 14:00',
    why: 'Caffeine can keep you up hours later',
    source: HabitSource.tap,
    icon: Icons.coffee_outlined,
    family: HabitFamily.day,
  ),
  HabitSpec(
    key: HabitKey.stretch,
    name: 'Stretch for 5 minutes',
    why: 'Any time of day',
    source: HabitSource.tap,
    icon: Icons.accessibility_new,
    family: HabitFamily.move,
  ),
  HabitSpec(
    key: HabitKey.breathe,
    name: 'Breathe for 2 minutes',
    why: 'Slow breaths before bed or a hard task',
    source: HabitSource.tap,
    icon: Icons.air,
    family: HabitFamily.calm,
  ),
  HabitSpec(
    key: HabitKey.water,
    name: 'Drink 8 glasses of water',
    why: 'Tap once when the day\'s eighth is done',
    source: HabitSource.tap,
    icon: Icons.water_drop_outlined,
    family: HabitFamily.sleep,
  ),
];

/// One habit the user has picked (a public.habits row).
class Habit {
  const Habit({
    required this.id,
    required this.key,
    required this.startedOn,
    this.daysPerWeek = 7,
    this.cue,
    this.action,
  });

  static Habit? fromJson(Map<String, dynamic> json) {
    final key = HabitKey.fromCode(json['key']);
    final started = DateTime.tryParse('${json['started_on']}');
    final id = json['id'];
    if (key == null || started == null || id is! String) return null;
    return Habit(
      id: id,
      key: key,
      startedOn: civilDate(started),
      daysPerWeek: ((json['days_per_week'] as num?)?.toInt() ?? 7).clamp(1, 7),
      cue: json['cue'] as String?,
      action: json['action'] as String?,
    );
  }

  final String id;
  final HabitKey key;
  final DateTime startedOn;
  final int daysPerWeek;
  final String? cue, action;

  HabitSpec get spec => key.spec;

  Habit copyWith({int? daysPerWeek, String? cue, String? action}) => Habit(
    id: id,
    key: key,
    startedOn: startedOn,
    daysPerWeek: daysPerWeek ?? this.daysPerWeek,
    cue: cue ?? this.cue,
    action: action ?? this.action,
  );
}

/// How a day went for one habit.
enum HabitDayStatus {
  /// Done: a link in the chain.
  done,

  /// Missed, but the week's freeze kept the chain.
  freeze,

  /// Missed: the chain broke here.
  missed,

  /// Not done, and not needed: the week's target still holds.
  rest,

  /// The bracelet sent nothing for this day; it neither counts nor breaks.
  noData,

  /// Today, not done yet.
  open,

  /// After today.
  future,

  /// Before the habit started.
  before;

  bool get links => this == done || this == freeze;
}

class HabitDay {
  const HabitDay({required this.date, required this.status, this.progress, this.detail});
  final DateTime date;
  final HabitDayStatus status;

  /// For bracelet habits: how far the day got towards the goal, 0 and up.
  final double? progress;

  /// What the bracelet measured, such as "7 h 42 min asleep".
  final String? detail;
}

/// A habit with every day from its start to today.
class HabitTrack {
  const HabitTrack({
    required this.habit,
    required this.days,
    required this.streak,
    required this.best,
    required this.strength,
  });

  final Habit habit;

  /// Oldest first; the last is today.
  final List<HabitDay> days;

  /// Links in the current chain: done and frozen days since the last miss.
  final int streak, best;

  /// 0 to 1. Rises with each done day and falls a little with each miss, frozen or
  /// not, so one bad day never wipes a month out.
  final double strength;

  HabitSpec get spec => habit.spec;
  HabitDay get today => days.last;
  bool get doneToday => today.status == HabitDayStatus.done;

  HabitDay? on(DateTime date) {
    final day = civilDate(date);
    for (final d in days.reversed) {
      if (d.date == day) return d;
      if (d.date.isBefore(day)) return null;
    }
    return null;
  }

  /// Which trip round the spiral today is on, from 0.
  int get round => (days.length - 1) ~/ chainRound;

  /// The days on the spiral now: this round's, oldest first, up to today.
  List<HabitDay> get roundDays => days.sublist(round * chainRound);
}

/// Calendar dates here are UTC midnights, as [civilDate] makes them.
DateTime _addDays(DateTime date, int days) => DateTime.utc(date.year, date.month, date.day + days);

/// Monday of [date]'s week.
DateTime weekStart(DateTime date) => _addDays(civilDate(date), -(date.weekday - 1));

/// Minutes after the evening's noon: 23:30 is 690, 00:15 is 735.
int _eveningMinutes(DateTime time) {
  final minutes = time.hour * 60 + time.minute;
  return minutes < 12 * 60 ? minutes + 24 * 60 - 12 * 60 : minutes - 12 * 60;
}

String _clock(DateTime time) => DateFormat('HH:mm').format(time);

String _sleepText(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? '$h h asleep' : '$h h $m min asleep';
}

/// The usual wake time, in minutes after midnight: the median of [rows].
int? usualWakeMinutes(Iterable<DailyMetrics> rows) {
  final minutes = [
    for (final row in rows)
      if (row.wakeTime case final wake?) wake.toLocal().hour * 60 + wake.toLocal().minute,
  ]..sort();
  if (minutes.length < 5) return null;
  return minutes[minutes.length ~/ 2];
}

/// How one synced day measures up for a bracelet habit: (progress, detail), or
/// null when the day has nothing to judge it by.
(double, String)? measure(HabitKey key, DailyMetrics row, {int? usualWake}) {
  final steps = NumberFormat.decimalPattern('en_GB');
  switch (key) {
    case HabitKey.sleep7h:
      final minutes = row.sleepMinutes;
      if (minutes == null || minutes <= 0) return null;
      return (minutes / 420, _sleepText(minutes));
    case HabitKey.bedBy2330:
      final bed = row.bedtime?.toLocal();
      if (bed == null) return null;
      return (_eveningMinutes(bed) <= 690 ? 1 : 0, 'In bed at ${_clock(bed)}');
    case HabitKey.steadyWake:
      final wake = row.wakeTime?.toLocal();
      if (wake == null || usualWake == null) return null;
      final minutes = wake.hour * 60 + wake.minute;
      final off = (minutes - usualWake).abs();
      final usual = _clock(DateTime(2000, 1, 1, usualWake ~/ 60, usualWake % 60));
      return (off <= 30 ? 1 : 0, 'Woke at ${_clock(wake)}, usually $usual');
    case HabitKey.steps7000:
      final count = row.steps;
      if (count == null) return null;
      return (count / 7000, '${steps.format(count)} steps');
    case HabitKey.activeZone20:
      final minutes = row.activeZoneMin;
      if (minutes == null) return null;
      return (minutes / 20, '$minutes active zone min');
    case HabitKey.workout:
      final count = row.exerciseCount;
      if (count == null) return null;
      return (count > 0 ? 1 : 0, count == 0 ? 'No workout' : count == 1 ? '1 workout' : '$count workouts');
    default:
      return null;
  }
}

/// Works out every day of [habit] up to [today].
///
/// Each Monday-to-Sunday week needs [Habit.daysPerWeek] done days (fewer in the
/// first week, and fewer when the bracelet sent nothing). Days not needed are
/// rest days. When a week falls short, the first missing day is a freeze, as on
/// Play's main streak, and any more break the chain. With no chain to keep, that
/// day is a plain miss.
///
/// [rows] are synced days, used for bracelet habits. [checks] are the dates a
/// one-tap habit was done.
HabitTrack trackHabit(
  Habit habit, {
  required DateTime today,
  List<DailyMetrics> rows = const [],
  Set<DateTime> checks = const {},
}) {
  final end = civilDate(today);
  final started = civilDate(habit.startedOn);
  final done = {for (final date in checks) civilDate(date)};
  final start = started.isAfter(end) ? end : started;
  final bracelet = habit.spec.source == HabitSource.bracelet;
  final byDate = {for (final row in rows) civilDate(row.date): row};
  final wakeFrom = _addDays(end, -usualWakeDays);
  final usualWake = habit.key == HabitKey.steadyWake
      ? usualWakeMinutes(rows.where((r) {
          final date = civilDate(r.date);
          return date.isBefore(end) && !date.isBefore(wakeFrom);
        }))
      : null;

  // First pass: done, not done or no data for each day.
  final raw = <({DateTime date, bool? done, double? progress, String? detail})>[];
  for (var date = start; !date.isAfter(end); date = _addDays(date, 1)) {
    if (bracelet) {
      final row = byDate[date];
      final measured = row == null ? null : measure(habit.key, row, usualWake: usualWake);
      raw.add((
        date: date,
        done: measured == null ? null : measured.$1 >= 1,
        progress: measured?.$1,
        detail: measured?.$2,
      ));
    } else {
      raw.add((date: date, done: done.contains(date), progress: null, detail: null));
    }
  }

  // Second pass: judge each week.
  final status = List<HabitDayStatus>.filled(raw.length, HabitDayStatus.rest);
  var i = 0;
  while (i < raw.length) {
    final monday = weekStart(raw[i].date);
    final sunday = _addDays(monday, 6);
    final week = <int>[];
    while (i < raw.length && !raw[i].date.isAfter(sunday)) {
      week.add(i++);
    }
    // Days left after the last one we have (today), counted as chances.
    final daysAfterToday = sunday.difference(end).inDays.clamp(0, 6);
    var doneDays = 0, chances = daysAfterToday, available = daysAfterToday;
    final missing = <int>[];
    for (final k in week) {
      final day = raw[k];
      final isToday = day.date == end;
      if (day.done == true) {
        status[k] = HabitDayStatus.done;
        doneDays++;
        available++;
      } else if (isToday) {
        // Today's bracelet day may still be syncing, so it is open either way.
        status[k] = HabitDayStatus.open;
        chances++;
        available++;
      } else if (day.done == null) {
        status[k] = HabitDayStatus.noData;
      } else {
        missing.add(k);
        available++;
      }
    }
    final target = math.min(habit.daysPerWeek, available);
    final short = target - doneDays - chances;
    for (var m = 0; m < missing.length; m++) {
      // The last [short] missing days are the ones that cost the week.
      final fromEnd = missing.length - m;
      status[missing[m]] = fromEnd > short
          ? HabitDayStatus.rest
          : fromEnd == short
          ? HabitDayStatus.freeze
          : HabitDayStatus.missed;
    }
  }

  var run = 0, best = 0;
  var strength = 0.0;
  final days = <HabitDay>[];
  for (var k = 0; k < raw.length; k++) {
    var s = status[k];
    if (s == HabitDayStatus.freeze && run == 0) s = HabitDayStatus.missed;
    if (s.links) {
      run++;
      best = math.max(best, run);
    } else if (s == HabitDayStatus.missed) {
      run = 0;
    }
    if (s == HabitDayStatus.done) {
      strength = strength * 0.93 + 0.07;
    } else if (s == HabitDayStatus.freeze || s == HabitDayStatus.missed) {
      strength *= 0.93;
    }
    days.add(HabitDay(date: raw[k].date, status: s, progress: raw[k].progress, detail: raw[k].detail));
  }
  return HabitTrack(habit: habit, days: days, streak: run, best: best, strength: strength);
}

/// What Play shows: the user's habits, worked out for today.
class HabitBoard {
  const HabitBoard({required this.today, this.tracks = const []});
  final DateTime today;
  final List<HabitTrack> tracks;

  bool get isEmpty => tracks.isEmpty;
  bool get isFull => tracks.length >= maxHabits;
  Set<HabitKey> get keys => {for (final t in tracks) t.habit.key};
  HabitTrack? byId(String id) => tracks.where((t) => t.habit.id == id).firstOrNull;
}

/// The three days a one-tap habit can still be changed: today and the two before.
bool canEditTap(HabitTrack track, DateTime date, DateTime today) {
  if (track.spec.source != HabitSource.tap) return false;
  final day = civilDate(date), end = civilDate(today);
  return !day.isAfter(end) &&
      !day.isBefore(_addDays(end, -2)) &&
      !day.isBefore(civilDate(track.habit.startedOn));
}
