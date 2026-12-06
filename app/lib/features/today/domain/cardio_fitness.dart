import '../../../data/daily_metrics.dart';

/// Fitbit's cardio fitness score (VO2 max) for the Today card: the latest
/// reading and how it moved since one at least [minSpanDays] earlier.
class CardioFitness {
  const CardioFitness({
    required this.value,
    required this.date,
    this.level,
    this.change,
    this.since,
  });

  /// ml/kg/min, as Google sends it.
  final double value;
  final DateTime date;

  /// Google's level, already worded for people ("Very good"), or null.
  final String? level;

  /// [value] minus the reading on [since]; null without an earlier reading.
  final double? change;
  final DateTime? since;
}

/// Readings closer together than this are not compared: VO2 max moves slowly.
const minSpanDays = 14;

/// A reading older than this is too stale for Today.
const maxAgeDays = 30;

/// Null when no reading in [rows] is recent enough.
CardioFitness? latestCardioFitness(List<DailyMetrics> rows, DateTime today) {
  final end = civilDate(today);
  final readings = rows
      .where((row) => row.vo2Max != null && !civilDate(row.date).isAfter(end))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  if (readings.isEmpty) return null;
  final latest = readings.last;
  final latestDate = civilDate(latest.date);
  if (end.difference(latestDate).inDays > maxAgeDays) return null;
  final earlier = readings
      .where((row) => latestDate.difference(civilDate(row.date)).inDays >= minSpanDays)
      .firstOrNull;
  return CardioFitness(
    value: latest.vo2Max!,
    date: latestDate,
    level: fitnessLevelText(latest.cardioFitnessLevel),
    change: earlier == null
        ? null
        : ((latest.vo2Max! - earlier.vo2Max!) * 10).round() / 10,
    since: earlier == null ? null : civilDate(earlier.date),
  );
}

/// `VERY_GOOD` -> "Very good". Null for a missing or unexpected value.
String? fitnessLevelText(String? level) {
  if (level == null || !RegExp(r'^[A-Z_]{1,40}$').hasMatch(level)) return null;
  if (level.endsWith('UNSPECIFIED')) return null;
  final words = level.toLowerCase().split('_').where((w) => w.isNotEmpty).join(' ');
  return words.isEmpty ? null : words[0].toUpperCase() + words.substring(1);
}
