import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/features/today/domain/cardio_fitness.dart';

void main() {
  final today = DateTime(2026, 11, 30);
  DailyMetrics reading(int daysAgo, double? value, [String? level]) => DailyMetrics(
    date: DateTime(2026, 11, 30 - daysAgo),
    vo2Max: value,
    cardioFitnessLevel: level,
  );

  test('no reading, or only stale or future ones, gives null', () {
    expect(latestCardioFitness([], today), isNull);
    expect(latestCardioFitness([reading(0, null)], today), isNull);
    expect(latestCardioFitness([reading(31, 40)], today), isNull);
    expect(latestCardioFitness([reading(-1, 40)], today), isNull);
  });

  test('the latest reading wins, compared with one at least 14 days earlier', () {
    final fitness = latestCardioFitness(
      [reading(20, 40.1), reading(10, 41), reading(2, 42.3, 'VERY_GOOD'), reading(0, null)],
      today,
    )!;
    expect(fitness.value, 42.3);
    expect(fitness.date, DateTime.utc(2026, 11, 28));
    expect(fitness.level, 'Very good');
    expect(fitness.change, 2.2);
    expect(fitness.since, DateTime.utc(2026, 11, 10));
  });

  test('readings closer than 14 days are not compared', () {
    final fitness = latestCardioFitness([reading(10, 40), reading(0, 41)], today)!;
    expect(fitness.change, isNull);
    expect(fitness.since, isNull);
  });

  test('fitness levels are worded for people and unknown ones dropped', () {
    expect(fitnessLevelText('GOOD'), 'Good');
    expect(fitnessLevelText('VERY_GOOD'), 'Very good');
    expect(fitnessLevelText('CARDIO_FITNESS_LEVEL_UNSPECIFIED'), isNull);
    expect(fitnessLevelText('<b>'), isNull);
    expect(fitnessLevelText(null), isNull);
  });
}
