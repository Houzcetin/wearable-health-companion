import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/auth_repository.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/device_repository.dart';
import 'package:wearable_companion/data/health_repository.dart';
import 'package:wearable_companion/data/heart_rate_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/trends/domain/trends.dart';
import 'package:wearable_companion/features/vitals/widgets/time_ago.dart';
import 'package:wearable_companion/features/vitals/widgets/vital_row.dart';
import 'package:wearable_companion/main.dart';

import 'support/fake_repositories.dart';

class FakeHeartRateRepository implements HeartRateRepository {
  FakeHeartRateRepository(this.day);
  HeartRateDay? day;
  Object? error;
  int reads = 0;
  @override
  Future<HeartRateDay?> fetchToday() async {
    reads++;
    if (error != null) throw error!;
    return day;
  }
}

/// Noon on the test day.
final noon = DateTime(testToday.year, testToday.month, testToday.day, 12);

HeartRateDay dayWith({Duration age = const Duration(minutes: 14), int bpm = 72}) => HeartRateDay(
  dayStart: testToday,
  dayEnd: testToday.add(const Duration(days: 1)),
  latest: HeartRatePoint(noon.subtract(age), bpm),
  points: [
    for (final minutes in [0, 10, 20, 90, 100, 300])
      HeartRatePoint(testToday.add(Duration(minutes: minutes)), 60 + minutes ~/ 10),
  ],
  low: 52, average: 71, high: 136,
);

void main() {
  Future<ProviderContainer> open(
    WidgetTester tester, {
    HeartRateRepository? heart,
    FakeHealthRepository? health,
    FakeAuthRepository? auth,
    DateTime Function()? now,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final authRepository = auth ?? FakeAuthRepository();
    addTearDown(authRepository.close);
    final container = ProviderContainer(overrides: [
      backendConfiguredProvider.overrideWithValue(true),
      authRepositoryProvider.overrideWithValue(authRepository),
      profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      healthRepositoryProvider.overrideWithValue(
        health ?? FakeHealthRepository(rows: history(nights: 28))),
      deviceRepositoryProvider.overrideWithValue(const NoDeviceRepository()),
      heartRateRepositoryProvider.overrideWithValue(
        heart ?? FakeHeartRateRepository(dayWith())),
      nowProvider.overrideWithValue(now ?? () => noon),
      todayDateProvider.overrideWithValue(testToday),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container, child: const HealthCompanionApp()));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('Today shows the latest reading and opens Heart rate, then Vitals', (tester) async {
    final heart = FakeHeartRateRepository(dayWith());
    await open(tester, heart: heart);
    await tester.scrollUntilVisible(find.byKey(const Key('latest-heart-rate')), 200,
      scrollable: find.byType(Scrollable).first);
    expect(find.text('Latest 72 bpm · 14 min ago', findRichText: true), findsOneWidget);
    await tapKey(tester, 'latest-heart-rate');
    expect(find.text('LATEST READING'), findsOneWidget);
    expect(find.text('72 bpm', findRichText: true), findsOneWidget);
    expect(find.text('14 min ago · 11:46'), findsOneWidget);
    expect(find.text('136', findRichText: true), findsOneWidget);
    expect(heart.reads, 1, reason: 'a fresh read is reused');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Vitals'), findsOneWidget);
    expect(find.text('Latest · 14 min ago'), findsOneWidget);
  });

  testWidgets('the chart leaves a gap where readings are missing', (tester) async {
    await open(tester);
    await tapKey(tester, 'latest-heart-rate');
    final bars = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
    expect(bars.map((bar) => bar.spots.length), [3, 2, 1]);
    expect(bars.first.spots.first.x, 5);
  });

  testWidgets('an old reading says how old it is and how to sync', (tester) async {
    await open(tester, heart: FakeHeartRateRepository(
      dayWith(age: const Duration(hours: 3, minutes: 40), bpm: 78)));
    await tapKey(tester, 'latest-heart-rate');
    expect(find.text('LAST READING'), findsOneWidget);
    expect(find.text('3 h 40 min ago · 08:20'), findsOneWidget);
    expect(find.textContaining('Open the Google Health app'), findsOneWidget);
  });

  testWidgets('a failed refresh keeps the reading and says why', (tester) async {
    final heart = FakeHeartRateRepository(dayWith());
    await open(tester, heart: heart);
    await tapKey(tester, 'latest-heart-rate');
    heart.error = const UserFacingException('Just checked. Try again in a few seconds.');
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(heart.reads, 2);
    expect(find.text('Just checked. Try again in a few seconds.'), findsOneWidget);
    expect(find.text('72 bpm', findRichText: true), findsOneWidget);
  });

  testWidgets('a first read that fails offers a retry, without retrying by itself', (tester) async {
    final heart = FakeHeartRateRepository(dayWith())..error = Exception('offline');
    await open(tester, heart: heart);
    await tester.pump(const Duration(minutes: 1));
    expect(heart.reads, 1);
    await tapKey(tester, 'latest-heart-rate');
    expect(find.text('Could not read your heart rate. Please try again.'), findsOneWidget);
    heart.error = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('LATEST READING'), findsOneWidget);
  });

  testWidgets('opening the screen refreshes a read older than a minute', (tester) async {
    var now = noon;
    final heart = FakeHeartRateRepository(dayWith());
    await open(tester, heart: heart, now: () => now);
    now = noon.add(const Duration(minutes: 5));
    await tapKey(tester, 'latest-heart-rate');
    expect(heart.reads, 2);
  });

  testWidgets('no readings at all', (tester) async {
    await open(tester, heart: FakeHeartRateRepository(HeartRateDay(
      dayStart: testToday, dayEnd: testToday.add(const Duration(days: 1)))));
    expect(find.text("Today's heart rate", findRichText: true, skipOffstage: false), findsOneWidget);
    await tapKey(tester, 'latest-heart-rate');
    expect(find.text('No readings today or yesterday'), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets("another account never sees the previous person's reading", (tester) async {
    final heart = FakeHeartRateRepository(dayWith());
    final auth = FakeAuthRepository();
    final container = await open(tester, heart: heart, auth: auth);
    expect(container.read(heartRateProvider).value?.latest?.bpm, 72);
    heart.error = Exception('offline');
    auth.emit(const AppUser(id: 'user-b', email: 'b@example.com'));
    await tester.pumpAndSettle();
    expect(container.read(heartRateProvider).value, isNull);
  });

  testWidgets('nothing is read without an active connection', (tester) async {
    final heart = FakeHeartRateRepository(dayWith());
    await open(tester, heart: heart, health: FakeHealthRepository(
      connection: const HealthConnection(status: ConnectionStatus.revoked)));
    expect(heart.reads, 0);
  });

  testWidgets('Vitals lists every metric, says what is missing and opens a history', (tester) async {
    await open(tester);
    await tapKey(tester, 'see-all-vitals');
    expect(find.text('64 bpm', findRichText: true), findsOneWidget);
    expect(find.text('Above your usual range (58–62)'), findsOneWidget);
    expect(find.text('Nothing from your Fitbit yet'), findsNWidgets(4)); // SpO2, cardio fitness, active minutes, calories
    await tapKey(tester, 'vital-hrv');
    expect(find.text('Heart rate variability'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.textContaining('This week you averaged 42 ms heart rate variability'), findsOneWidget);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This month you averaged'), findsOneWidget);
  });

  testWidgets('refreshing Vitals syncs, and says when it could not', (tester) async {
    final health = FakeHealthRepository(rows: history(nights: 28));
    await open(tester, health: health);
    await tapKey(tester, 'see-all-vitals');
    health.syncError = const UserFacingException('Sync already in progress. Try again in a minute.');
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(health.syncs, 1);
    expect(find.text('Sync already in progress. Try again in a minute.'), findsOneWidget);
    expect(find.byKey(const Key('vital-steps')), findsOneWidget);
  });

  testWidgets('every screen fits a small phone with large text', (tester) async {
    await open(tester, size: const Size(320, 600), textScale: 1.6);
    await tapKey(tester, 'latest-heart-rate');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1500));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapKey(tester, 'vital-steps');
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo mode opens every history from its row', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: demoOverrides(clock: () {
        final now = DateTime.now();
        return DateTime(now.year, now.month, now.day, 20, 20);
      }),
      child: const HealthCompanionApp(),
    ));
    await tester.pumpAndSettle();
    await tapKey(tester, 'see-all-vitals');
    expect(find.text('Nothing from your Fitbit yet'), findsNothing);
    for (final metric in TrendMetric.values) {
      await tapKey(tester, 'vital-${metric.name}');
      expect(find.byKey(const Key('trends-summary')), findsOneWidget, reason: metric.name);
      expect(tester.takeException(), isNull, reason: metric.name);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
    }
  });

  test('daily totals still growing are not called below usual', () {
    final rows = [
      for (var i = 1; i <= 28; i++)
        DailyMetrics(date: testToday.subtract(Duration(days: i)),
          steps: 8000, activeZoneMin: 20, totalCalories: 2200, spo2Avg: 96),
      DailyMetrics(date: testToday, steps: 900, activeZoneMin: 60, totalCalories: 500),
    ];
    String text(TrendMetric metric) => describeVital(metric, rows, testToday).$2;
    expect(text(TrendMetric.steps), 'So far today · usually 7,200–8,800');
    expect(text(TrendMetric.activeZone), 'Above your usual range (15–25)');
    expect(text(TrendMetric.calories), 'So far today');
    expect(describeVital(TrendMetric.spo2, rows, testToday), (null, 'No reading for today yet'));
  });

  test('cardio fitness shows how old the reading is', () {
    final rows = [
      DailyMetrics(date: testToday.subtract(const Duration(days: 3)), vo2Max: 42.5),
    ];
    final (value, text) = describeVital(TrendMetric.cardioFitness, rows, testToday);
    expect(value, '42.5 ml/kg/min');
    expect(text, 'Latest score · 3 days ago');
  });

  test('ages and clock times', () {
    expect(timeAgo(noon, noon), 'Just now');
    expect(timeAgo(noon.subtract(const Duration(minutes: 59)), noon), '59 min ago');
    expect(timeAgo(noon.subtract(const Duration(hours: 2)), noon), '2 h ago');
    expect(timeAgo(noon.subtract(const Duration(hours: 25)), noon), '1 day ago');
    expect(clockTime(noon.subtract(const Duration(hours: 13)), noon), 'yesterday 23:00');
  });

  test('parses the server response and explains errors', () {
    final day = HeartRateDay.fromJson({
      'day_start': '2026-11-11T21:00:00.000Z', 'day_end': '2026-11-12T21:00:00.000Z',
      'latest': {'at': '2026-11-12T08:03:00.000Z', 'bpm': 72},
      'points': [{'at': '2026-11-12T08:00:00.000Z', 'bpm': 81}],
      'low': 52, 'average': 71, 'high': 136,
    });
    expect(day.latest!.bpm, 72);
    expect(day.points.single.at, DateTime.utc(2026, 11, 12, 8));
    expect(heartRateErrorMessage(429, null), contains('few seconds'));
    expect(heartRateErrorMessage(409, {'error': 'heart_rate_access'}), contains('Reconnect'));
    expect(heartRateErrorMessage(404, null), contains('Please try again'));
  });
}
