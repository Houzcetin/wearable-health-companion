import '../../../data/daily_metrics.dart';
import '../../../data/profile_repository.dart';

/// Fitbit's cardio fitness score (VO2 max) for the Today card: the latest
/// reading and how it moved since one at least [minSpanDays] earlier.
class CardioFitness {
  const CardioFitness({
    required this.value,
    required this.date,
    this.level,
    this.change,
    this.since,
    this.estimated = false,
  });

  /// ml/kg/min, as Google sends it.
  final double value;
  final DateTime date;

  /// Google's level, already worded for people ("Very good"), or null.
  final String? level;

  /// [value] minus the reading on [since]; null without an earlier reading.
  final double? change;
  final DateTime? since;

  /// True for the app's own estimate, false for Fitbit's score.
  final bool estimated;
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

/// Days of resting heart rate behind one estimate, and how many must have data.
const estimateWindowDays = 7, minEstimateDays = 3;

/// The app's own rough estimate when Fitbit has no score: the heart-rate ratio
/// method (Uth et al. 2004), VO2 max ≈ 15.3 × HRmax / HRrest, with
/// HRmax = 208 − 0.7 × age (Tanaka et al. 2001) and HRrest the median resting
/// heart rate of the last [estimateWindowDays] days. Null without a birth year
/// or enough days. The change compares with the same estimate two weeks earlier.
CardioFitness? estimateCardioFitness(
  List<DailyMetrics> rows,
  DateTime today,
  int? birthYear,
) {
  final end = civilDate(today);
  if (birthYear == null) return null;
  final age = end.year - birthYear;
  if (age < 13 || age > 100) return null;
  final hrMax = 208 - 0.7 * age;

  double? estimateEnding(DateTime last) {
    final first = last.subtract(const Duration(days: estimateWindowDays - 1));
    final values = rows
        .where((row) {
          final date = civilDate(row.date);
          return row.restingHr != null &&
              row.restingHr! >= 30 &&
              row.restingHr! <= 120 &&
              !date.isBefore(first) &&
              !date.isAfter(last);
        })
        .map((row) => row.restingHr!)
        .toList()
      ..sort();
    if (values.length < minEstimateDays) return null;
    final mid = values.length ~/ 2;
    final median = values.length.isOdd
        ? values[mid]
        : (values[mid - 1] + values[mid]) / 2;
    final vo2 = 15.3 * hrMax / median;
    return vo2 < 15 || vo2 > 90 ? null : vo2.roundToDouble();
  }

  final now = estimateWindowEnd(rows, end);
  if (now == null) return null;
  final value = estimateEnding(now);
  if (value == null) return null;
  final sinceDate = now.subtract(const Duration(days: minSpanDays));
  final earlier = estimateEnding(sinceDate);
  return CardioFitness(
    value: value,
    date: now,
    change: earlier == null ? null : value - earlier,
    since: earlier == null ? null : sinceDate,
    estimated: true,
  );
}

/// The latest day with a resting heart rate, up to [today]; null if none in
/// the last [estimateWindowDays] days.
DateTime? estimateWindowEnd(List<DailyMetrics> rows, DateTime today) {
  final dates = rows
      .where((row) => row.restingHr != null && !civilDate(row.date).isAfter(today))
      .map((row) => civilDate(row.date))
      .toList()
    ..sort();
  if (dates.isEmpty) return null;
  return today.difference(dates.last).inDays < estimateWindowDays ? dates.last : null;
}

/// The classes of [fitnessClassFor], lowest first.
const fitnessClasses = ['Very poor', 'Poor', 'Fair', 'Good', 'Excellent', 'Superior'];

/// Where a VO2 max sits among people of the same age and sex.
class FitnessClass {
  const FitnessClass({required this.index, required this.group, this.nextAt});

  /// Position in [fitnessClasses].
  final int index;

  /// "men aged 30–39".
  final String group;

  /// The lowest VO2 max of the next class up; null in the top class.
  final double? nextAt;

  String get label => fitnessClasses[index];
  String? get nextLabel =>
      index + 1 < fitnessClasses.length ? fitnessClasses[index + 1] : null;
}

/// Lowest VO2 max (ml/kg/min) of Poor, Fair, Good, Excellent and Superior, by
/// age band. Cooper Institute norms as published by Heyward, Advanced Fitness
/// Assessment and Exercise Prescription (1998).
const _ageBands = [(13, 19), (20, 29), (30, 39), (40, 49), (50, 59), (60, null)];
const _norms = <Sex, List<List<double>>>{
  Sex.male: [
    [35.0, 38.4, 45.2, 51.0, 56.0],
    [33.0, 36.5, 42.5, 46.5, 52.5],
    [31.5, 35.5, 41.0, 45.0, 49.5],
    [30.2, 33.6, 39.0, 43.8, 48.1],
    [26.1, 31.0, 35.8, 41.0, 45.4],
    [20.5, 26.1, 32.3, 36.5, 44.3],
  ],
  Sex.female: [
    [25.0, 31.0, 35.0, 39.0, 42.0],
    [23.6, 29.0, 33.0, 37.0, 41.1],
    [22.8, 27.0, 31.5, 35.7, 40.1],
    [21.0, 24.5, 29.0, 32.9, 37.0],
    [20.2, 22.8, 27.0, 31.5, 35.8],
    [17.5, 20.2, 24.5, 30.3, 31.5],
  ],
};

/// Null without an age or sex, or for an age outside the norms (under 13).
FitnessClass? fitnessClassFor(double vo2Max, int? age, Sex? sex) {
  if (age == null || sex == null || age < 13 || age > 120) return null;
  final band = _ageBands.indexWhere((b) => age <= (b.$2 ?? 120));
  final limits = _norms[sex]![band];
  final index = limits.where((limit) => vo2Max >= limit).length;
  final (from, to) = _ageBands[band];
  final people = sex == Sex.male ? 'men' : 'women';
  return FitnessClass(
    index: index,
    group: to == null ? '$people aged $from+' : '$people aged $from–$to',
    nextAt: index < limits.length ? limits[index] : null,
  );
}

/// Age on [today] from a birth year: the year difference, as the estimate
/// uses. Null without a birth year.
int? ageFrom(int? birthYear, DateTime today) =>
    birthYear == null ? null : today.year - birthYear;
