import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/auth_repository.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/habit_repository.dart';
import 'package:wearable_companion/data/health_repository.dart';
import 'package:wearable_companion/data/profile_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/play/domain/habits.dart';
import 'package:wearable_companion/features/play/habits/chain_spiral.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/main.dart';

// Thursday. The week runs Monday 21 to Sunday 27 December.
final today = DateTime.utc(2026, 12, 24);
DateTime dec(int day) => DateTime.utc(2026, 12, day);
Set<DateTime> days(int from, int to, {Set<int> except = const {}}) => {
  for (var d = from; d <= to; d++)
    if (!except.contains(d)) dec(d),
};
HabitDayStatus statusOn(HabitTrack track, int day) => track.on(dec(day))!.status;

/// Holds the next save until [gate] completes.
class _SlowHabitRepository extends InMemoryHabitRepository {
  _SlowHabitRepository(List<Habit> habits) : super(habits: habits);
  final gate = Completer<void>();

  @override
  Future<void> setCheck(String userId, String habitId, DateTime date, {required bool done}) async {
    await gate.future;
    return super.setCheck(userId, habitId, date, done: done);
  }
}

/// Every day has 8,000 steps. Remembers the ranges asked for.
class _StepsHealthRepository implements HealthRepository {
  final ranges = <(DateTime, DateTime)>[];

  @override
  Future<List<DailyMetrics>> fetchRange(String userId, DateTime start, DateTime end) async {
    ranges.add((start, end));
    return [
      for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1)))
        DailyMetrics(date: d, steps: 8000),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a bracelet chain older than a year loads in ranges of a year at most', () async {
    final health = _StepsHealthRepository();
    final container = ProviderContainer(overrides: [
      backendConfiguredProvider.overrideWithValue(true),
      currentUserProvider.overrideWithValue(const AppUser(id: 'u')),
      profileProvider.overrideWith(
        (ref) async => Profile(userId: 'u', timezone: 'UTC', healthConsentAt: DateTime.utc(2024)),
      ),
      habitRepositoryProvider.overrideWithValue(InMemoryHabitRepository(habits: [
        Habit(id: 's', key: HabitKey.steps7000, startedOn: today.subtract(const Duration(days: 799))),
      ])),
      todayDateProvider.overrideWithValue(DateTime(2026, 12, 24, 9)),
      healthRepositoryProvider.overrideWithValue(health),
    ]);
    addTearDown(container.dispose);
    final board = await container.read(habitBoardProvider.future);
    expect(board!.tracks.single.streak, 800);
    expect(health.ranges.length, 3);
    expect(health.ranges.last.$2, today);
    for (final (start, end) in health.ranges) {
      expect(end.difference(start).inDays, lessThan(365));
    }
  });

  group('trackHabit', () {
    test('a freeze needs a chain to keep: a habit never done has none', () {
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: dec(7)),
        today: dec(22),
      );
      expect(track.days.map((d) => d.status), isNot(contains(HabitDayStatus.freeze)));
      expect(statusOn(track, 21), HabitDayStatus.missed);
      expect((track.streak, track.best, track.strength), (0, 0, 0.0));
    });

    test('a frozen day keeps the chain but lowers the strength', () {
      HabitTrack track(Set<DateTime> checks) => trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: dec(7)),
        today: today,
        checks: checks,
      );
      final full = track(days(7, 24)), frozen = track(days(7, 24, except: {16}));
      expect(statusOn(frozen, 16), HabitDayStatus.freeze);
      expect(frozen.streak, full.streak);
      expect(frozen.strength, lessThan(full.strength));
    });

    test('a chain keeps growing past 180 days', () {
      final start = DateTime.utc(2026, 1, 1);
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: start),
        today: DateTime.utc(2026, 1, 260),
        checks: {for (var d = 1; d <= 260; d++) DateTime.utc(2026, 1, d)},
      );
      expect((track.streak, track.best), (260, 260));
      expect(track.round, 3);
      expect(track.roundDays.length, 260 - 3 * chainRound);
    });

    test('a daily habit done every day is one unbroken chain', () {
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: dec(7)),
        today: today,
        checks: days(7, 24),
      );
      expect(track.streak, 18);
      expect(track.best, 18);
      expect(track.doneToday, isTrue);
      expect(track.days.length, 18);
      expect(track.strength, greaterThan(0.7));
    });

    test('one miss a week is a freeze; a second breaks the chain', () {
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: dec(7)),
        today: today,
        checks: days(7, 23, except: {9, 15, 16}),
      );
      expect(statusOn(track, 9), HabitDayStatus.freeze);
      expect(statusOn(track, 15), HabitDayStatus.freeze);
      expect(statusOn(track, 16), HabitDayStatus.missed);
      // 17 to 23, and today is still open.
      expect(statusOn(track, 24), HabitDayStatus.open);
      expect(track.streak, 7);
      expect(track.best, 9);
    });

    test('a miss earlier this week uses the freeze before the week ends', () {
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: dec(21)),
        today: today,
        checks: {dec(21), dec(23)},
      );
      expect(statusOn(track, 22), HabitDayStatus.freeze);
      expect(track.streak, 3);
    });

    test('days not needed for a 5-a-week habit are rest days', () {
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.daylight, startedOn: dec(14), daysPerWeek: 5),
        today: today,
        checks: days(14, 18).union(days(21, 23)),
      );
      expect(statusOn(track, 19), HabitDayStatus.rest);
      expect(statusOn(track, 20), HabitDayStatus.rest);
      expect(track.streak, 8);
    });

    test('a 5-a-week habit one day short uses the freeze on the last missing day', () {
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.daylight, startedOn: dec(14), daysPerWeek: 5),
        today: today,
        checks: days(14, 17),
      );
      expect(statusOn(track, 18), HabitDayStatus.rest);
      expect(statusOn(track, 19), HabitDayStatus.rest);
      expect(statusOn(track, 20), HabitDayStatus.freeze);
    });

    test('bracelet habits: a short night, a gap in the data and today\'s result', () {
      DailyMetrics night(int day, int minutes) => DailyMetrics(date: dec(day), sleepMinutes: minutes);
      final track = trackHabit(
        Habit(id: 's', key: HabitKey.sleep7h, startedOn: dec(18)),
        today: today,
        rows: [night(18, 480), night(19, 300), night(21, 450), night(22, 450), night(23, 400), night(24, 440)],
      );
      // The first week (Friday on) needs only the two days the bracelet saw.
      expect(statusOn(track, 19), HabitDayStatus.freeze);
      expect(statusOn(track, 20), HabitDayStatus.noData);
      expect(statusOn(track, 23), HabitDayStatus.freeze);
      expect(track.today.status, HabitDayStatus.done);
      expect(track.today.detail, '7 h 20 min asleep');
      expect(track.on(dec(19))!.progress, closeTo(300 / 420, 0.001));
      expect(track.streak, 6);
    });

    test('bedtime counts until 23:30, and after midnight is late', () {
      final early = DailyMetrics(date: dec(24), bedtime: DateTime(2026, 12, 23, 23, 10));
      final late = DailyMetrics(date: dec(24), bedtime: DateTime(2026, 12, 24, 0, 20));
      expect(measure(HabitKey.bedBy2330, early)!.$1, 1);
      expect(measure(HabitKey.bedBy2330, late)!.$1, 0);
      expect(measure(HabitKey.bedBy2330, late)!.$2, 'In bed at 00:20');
      expect(measure(HabitKey.steps7000, DailyMetrics(date: dec(24), steps: 4210))!.$2, '4,210 steps');
    });

    test('a long chain goes round the spiral again after 66 days', () {
      final start = DateTime.utc(2026, 10, 1);
      final track = trackHabit(
        Habit(id: 'a', key: HabitKey.stretch, startedOn: start),
        today: today,
        checks: {for (var d = start; !d.isAfter(today); d = DateTime.utc(d.year, d.month, d.day + 1)) d},
      );
      expect(track.days.length, 85);
      expect(track.round, 1);
      expect(track.roundDays.length, 19);
    });

    test('one-tap habits can change today and the two days before', () {
      final track = trackHabit(Habit(id: 'a', key: HabitKey.stretch, startedOn: dec(1)), today: today);
      expect(canEditTap(track, dec(24), today), isTrue);
      expect(canEditTap(track, dec(22), today), isTrue);
      expect(canEditTap(track, dec(21), today), isFalse);
      expect(canEditTap(track, dec(25), today), isFalse);
      final bracelet = trackHabit(Habit(id: 'b', key: HabitKey.steps7000, startedOn: dec(1)), today: today);
      expect(canEditTap(bracelet, dec(24), today), isFalse);
    });
  });

  group('screens', () {
    Future<InMemoryHabitRepository> open(WidgetTester tester, {InMemoryHabitRepository? habits, String tab = 'Play'}) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = habits ?? InMemoryHabitRepository.demo(today);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...demoOverrides(clock: () => DateTime(2026, 12, 24, 9), habits: repository),
          todayDateProvider.overrideWithValue(DateTime(2026, 12, 24, 9)),
          ambientMotionProvider.overrideWithValue(false),
        ],
        child: const HealthCompanionApp(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      return repository;
    }

    testWidgets('Play shows each habit with its chain', (tester) async {
      await open(tester);
      expect(find.text('Habits'), findsOneWidget);
      expect(find.text('Sleep 7 hours'), findsOneWidget);
      expect(find.text('Screens off by 23:00'), findsOneWidget);
      // Steps (8,900 in the demo) and daylight are done; sleep and screens are not.
      expect(find.text('2/4 today'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('holding the button forges today\'s link, and Undo takes it back', (tester) async {
      final repository = await open(tester);
      await tester.ensureVisible(find.text('Screens off by 23:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screens off by 23:00'));
      await tester.pumpAndSettle();
      expect(find.byType(ChainSpiral), findsOneWidget);
      expect(find.text('HOLD TO FORGE TODAY\'S LINK'), findsOneWidget);
      expect(find.text('After I brush my teeth, I\'ll put my phone on the charger.'), findsOneWidget);

      // A short tap does nothing.
      await tester.tap(find.text('HOLD TO FORGE TODAY\'S LINK'));
      await tester.pumpAndSettle();
      expect(find.text('Done today.'), findsNothing);

      final gesture = await tester.startGesture(tester.getCenter(find.byType(HoldToForgeButton)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Done today.'), findsOneWidget);
      final checks = await repository.fetchChecks('demo', dec(24));
      expect(checks['demo-screens'], contains(dec(24)));

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('HOLD TO FORGE TODAY\'S LINK'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scrolling from the button does not forge a link', (tester) async {
      final repository = await open(tester);
      await tester.ensureVisible(find.text('Screens off by 23:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screens off by 23:00'));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(find.byType(HoldToForgeButton)));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(0, -8));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect((await repository.fetchChecks('demo', dec(24)))['demo-screens'], isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving while a link saves still updates Play', (tester) async {
      final repository = _SlowHabitRepository([
        Habit(id: 's', key: HabitKey.stretch, startedOn: dec(24)),
      ]);
      await open(tester, habits: repository);
      await tester.ensureVisible(find.text('Stretch for 5 minutes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stretch for 5 minutes'));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(find.byType(HoldToForgeButton)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await gesture.up();
      await tester.pump();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('0/1 today'), findsOneWidget);

      repository.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('1/1 today'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('picking habits adds them and opens the chain', (tester) async {
      final repository = await open(tester, habits: InMemoryHabitRepository());
      await tester.ensureVisible(find.text('Pick habits'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pick habits'));
      await tester.pumpAndSettle();
      expect(find.text('0 OF 5 PICKED'), findsOneWidget);
      await tester.tap(find.text('Walk 7,000 steps'));
      await tester.ensureVisible(find.text('Breathe for 2 minutes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Breathe for 2 minutes'));
      await tester.pump();
      expect(find.text('START 2 HABITS'), findsOneWidget);
      await tester.tap(find.text('START 2 HABITS'));
      await tester.pumpAndSettle();
      expect(find.text('KEEP THE CHAIN'), findsOneWidget);
      final habits = await repository.fetchHabits('demo');
      expect(habits.map((h) => h.key), [HabitKey.steps7000, HabitKey.breathe]);
      expect(habits.first.startedOn, dec(24));
    });

    testWidgets('the calendar changes recent days and saves the plan', (tester) async {
      final semantics = tester.ensureSemantics();
      final repository = await open(tester);
      await tester.ensureVisible(find.text('Screens off by 23:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Screens off by 23:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Calendar'));
      await tester.pumpAndSettle();
      expect(find.text('DECEMBER 2026'), findsOneWidget);
      expect(find.text('day chain'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Thursday 24 December: not done yet'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Thursday 24 December: done'), findsOneWidget);
      expect((await repository.fetchChecks('demo', dec(24)))['demo-screens'], contains(dec(24)));

      // Too long ago to change.
      await tester.tap(find.bySemanticsLabel(RegExp('Monday 7 December')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Mon 7 Dec:'), findsOneWidget);

      await tester.ensureVisible(find.text('5 a week'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 a week'));
      await tester.pumpAndSettle();
      expect((await repository.fetchHabits('demo')).firstWhere((h) => h.id == 'demo-screens').daysPerWeek, 5);

      await tester.ensureVisible(find.text('Remove habit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove habit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect((await repository.fetchHabits('demo')).map((h) => h.id), isNot(contains('demo-screens')));
      expect(find.text('KEEP THE CHAIN'), findsOneWidget);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });
}
