import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/profile_repository.dart';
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

  group('estimate', () {
    DailyMetrics heart(int daysAgo, double? bpm) =>
        DailyMetrics(date: DateTime(2026, 11, 30 - daysAgo), restingHr: bpm);

    test('needs a birth year, a sensible age and three recent days', () {
      final rows = [heart(0, 60), heart(1, 60), heart(2, 60)];
      expect(estimateCardioFitness(rows, today, null), isNull);
      expect(estimateCardioFitness(rows, today, 2020), isNull);
      expect(estimateCardioFitness(rows.take(2).toList(), today, 1996), isNull);
      expect(estimateCardioFitness([heart(8, 60), heart(9, 60), heart(10, 60)], today, 1996), isNull);
    });

    test('uses 15.3 × (208 − 0.7 × age) ÷ median resting heart rate', () {
      // Age 30: HRmax 187; median of 58, 60, 70 is 60; 15.3 × 187 / 60 = 47.7.
      final fitness = estimateCardioFitness(
        [heart(0, 70), heart(1, 60), heart(2, 58), heart(3, null)],
        today,
        1996,
      )!;
      expect(fitness.value, 48);
      expect(fitness.estimated, isTrue);
      expect(fitness.date, DateTime.utc(2026, 11, 30));
      expect(fitness.change, isNull);
    });

    test('compares with the estimate two weeks earlier', () {
      final fitness = estimateCardioFitness(
        [
          for (var d = 14; d <= 16; d++) heart(d, 66),
          for (var d = 0; d <= 2; d++) heart(d, 60),
        ],
        today,
        1996,
      )!;
      // 15.3 × 187 / 66 = 43.4 -> 43; now 48.
      expect(fitness.change, 5);
      expect(fitness.since, DateTime.utc(2026, 11, 16));
    });
  });

  group('fitness class', () {
    test('needs an age of at least 13 and a sex', () {
      expect(fitnessClassFor(45, null, Sex.male), isNull);
      expect(fitnessClassFor(45, 30, null), isNull);
      expect(fitnessClassFor(45, 12, Sex.male), isNull);
    });

    test('uses the age band and sex, with each limit in the higher class', () {
      final good = fitnessClassFor(42.3, 30, Sex.male)!;
      expect(good.label, 'Good');
      expect(good.group, 'men aged 30–39');
      expect(good.nextLabel, 'Excellent');
      expect(good.nextAt, 45.0);

      expect(fitnessClassFor(45.0, 39, Sex.male)!.label, 'Excellent');
      expect(fitnessClassFor(44.9, 39, Sex.male)!.label, 'Good');
      expect(fitnessClassFor(42.3, 30, Sex.female)!.label, 'Superior');
      expect(fitnessClassFor(42.3, 30, Sex.female)!.nextAt, isNull);
      expect(fitnessClassFor(20, 25, Sex.female)!.label, 'Very poor');
      expect(fitnessClassFor(30, 13, Sex.male)!.group, 'men aged 13–19');
      expect(fitnessClassFor(30, 75, Sex.female)!.group, 'women aged 60+');
    });

    test('age comes from the birth year', () {
      expect(ageFrom(1996, today), 30);
      expect(ageFrom(null, today), isNull);
    });
  });
}
