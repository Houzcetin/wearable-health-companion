import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wearable_companion/core/demo/demo_overrides.dart';
import 'package:wearable_companion/data/daily_metrics.dart';
import 'package:wearable_companion/data/game_repository.dart';
import 'package:wearable_companion/data/heart_rate_repository.dart';
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/play/domain/game.dart';
import 'package:wearable_companion/features/play/domain/ozzie_advice.dart';
import 'package:wearable_companion/features/play/domain/ozzie_look.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_tip.dart';
import 'package:wearable_companion/features/play/ozzie/ozzie_view.dart';
import 'package:wearable_companion/features/today/domain/readiness.dart';
import 'package:wearable_companion/features/today/domain/usual.dart';
import 'package:wearable_companion/features/trends/domain/trends.dart';
import 'package:wearable_companion/main.dart';

final _today = DateTime(2026, 12, 3);
final _noon = DateTime(2026, 12, 3, 12);

List<DailyMetrics> _rows({int sleep = 450, double heart = 60, double hrv = 44, int steps = 8000}) => [
  for (var i = 1; i <= 35; i++)
    DailyMetrics(
      date: _today.subtract(Duration(days: i)),
      sleepMinutes: 440 + i % 3 * 10,
      restingHr: 59.0 + i % 3,
      hrvMs: 43.0 + i % 3,
      steps: 7900 + i % 3 * 100,
    ),
  DailyMetrics(date: _today, sleepMinutes: sleep, restingHr: heart, hrvMs: hrv, steps: steps),
];

GameState _feel(OzzieMood mood, List<DailyMetrics> rows, {String? reason}) => withReadiness(
  GameState(today: _today, mood: mood, moodReason: reason),
  assessReadiness(calculateUsual(rows, _today)),
);

void main() {
  group('mood', () {
    test('stays as scored when the body signals look usual', () {
      final game = _feel(OzzieMood.energized, _rows());
      expect((game.mood, game.takeItEasy), (OzzieMood.energized, false));
    });

    test('a short night makes him sleepy, whatever yesterday was', () {
      final game = _feel(OzzieMood.proud, _rows(sleep: 330), reason: 'all_rings');
      expect((game.mood, game.reason), (OzzieMood.sleepy, 'You slept less than usual.'));
    });

    test('heart rate and HRV both off slow him down', () {
      final game = _feel(OzzieMood.energized, _rows(heart: 70, hrv: 30));
      expect((game.mood, game.moodReason), (OzzieMood.sluggish, 'strain'));
    });

    test('one heart signal off keeps pride but stops the pushing', () {
      expect(_feel(OzzieMood.energized, _rows(hrv: 30)).mood, OzzieMood.content);
      expect(_feel(OzzieMood.proud, _rows(hrv: 30)).mood, OzzieMood.proud);
    });

    test('never urges on a day with a signal off', () {
      for (final mood in OzzieMood.values) {
        for (final rows in [_rows(sleep: 330), _rows(hrv: 30), _rows(heart: 70, hrv: 30)]) {
          final lines = todayAdvice(_feel(mood, rows), _noon).lines.join(' ');
          expect(lines, isNot(contains('Race')), reason: '$mood');
          expect(lines, isNot(contains('again')), reason: '$mood');
        }
      }
    });
  });

  group('Today tips', () {
    GameState rings(double? sleep, double? move, {String bedtime = '23:30', double? windDown}) =>
        GameState(today: _today, mood: OzzieMood.proud, days: [
          RingDay(date: _today, sleep: sleep, move: move, windDown: windDown,
            stepGoal: 8500, bedtimeTarget: bedtime),
        ]);
    String tips(GameState game, int hour, [int minute = 0]) =>
        todayAdvice(game, DateTime(2026, 12, 3, hour, minute)).lines.join(' ');

    test('count the steps left only once Move is halfway in the afternoon', () {
      expect(tips(rings(0.9, 0.73), 14), contains('About 2,300 steps to close Move'));
      expect(tips(rings(0.9, 0.73), 9), isNot(contains('steps')));
      expect(tips(rings(0.9, 0.3), 14), isNot(contains('steps')));
      // Rounds to zero hundred steps.
      expect(tips(rings(0.9, 0.999), 14), isNot(contains('steps')));
    });

    test('celebrate closed rings', () {
      expect(tips(rings(1, 1), 14), contains('Only bedtime is left'));
      expect(tips(rings(1, 1, windDown: 1), 14), contains('All three rings'));
    });

    test('turn to bedtime in the evening, and drop the target once it has passed', () {
      expect(tips(rings(1, 1), 21), contains('In bed by 23:30'));
      expect(tips(rings(1, 1), 23, 40), isNot(contains('23:30')));
      expect(tips(rings(1, 1, bedtime: '00:15'), 23, 40), contains('In bed by 00:15'));
      expect(tips(rings(1, 1), 1), contains('Sleep well'));
      expect(tips(GameState(today: _today), 22), contains('Sleep well'));
    });

    test('every state has a tip', () {
      for (final mood in OzzieMood.values) {
        for (var hour = 0; hour < 24; hour++) {
          final game = GameState(today: _today, mood: mood);
          expect(todayAdvice(game, DateTime(2026, 12, 3, hour)).lines, isNotEmpty);
          expect(coachAdvice(game).question, isNotNull);
        }
      }
    });
  });

  group('Trends tips', () {
    TrendsData data(TrendMetric metric, List<DailyMetrics> rows) =>
        TrendsData(metric: metric, range: TrendRange.week, end: _today, rows: rows);

    test('follow the chart in view', () {
      expect(trendsAdvice(data(TrendMetric.sleep, const [])).lines.single, startsWith('Nothing here yet'));
      expect(trendsAdvice(data(TrendMetric.sleep, _rows().sublist(30))).lines.single,
          contains('few more days'));
      expect(trendsAdvice(data(TrendMetric.sleep, _rows())).lines.first,
          'No nights outside your usual range this week. Nice and steady!');
      expect(trendsAdvice(data(TrendMetric.sleep, _rows(sleep: 400))).lines.single,
          '1 night outside your usual range this week. Tap a bar to see the night.');
      expect(trendsAdvice(data(TrendMetric.steps, _rows(steps: 40000))).lines.single,
          'More steps than usual this week. Strong pace!');
    });
  });

  group('app', () {
    const look = OzzieLook(hair: OzzieHair.curly, shirt: OzzieGearColor.blue);
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<void> openApp(WidgetTester tester, {
      List overrides = const [],
    }) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final game = DemoGameRepository();
      await game.setCharacter('Zıpzıp', look);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...demoOverrides(game: game),
          todayDateProvider.overrideWithValue(_noon),
          nowProvider.overrideWithValue(() => _noon),
          ambientMotionProvider.overrideWithValue(false),
          ...overrides.cast(),
        ],
        child: const HealthCompanionApp(),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tab(WidgetTester tester, String label) async {
      await tester.tap(find.descendant(
        of: find.byType(NavigationBar), matching: find.text(label)));
      await tester.pumpAndSettle();
    }

    String line(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('ozzie-line'))).data!;

    testWidgets('the user\'s own Ozzie is on every tab', (tester) async {
      await openApp(tester);
      for (final label in ['Today', 'Trends', 'Play', 'Coach', 'Settings']) {
        if (label != 'Today') await tab(tester, label);
        if (label == 'Settings') {
          await tester.scrollUntilVisible(find.byKey(const Key('settings-ozzie')), 200,
            scrollable: find.byType(Scrollable).first);
        }
        expect(tester.widgetList<OzzieView>(find.byType(OzzieView)).map((view) => view.look),
          contains(look), reason: label);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('opening a tab again shows the next line', (tester) async {
      await openApp(tester);
      final first = line(tester);
      await tab(tester, 'Trends');
      await tab(tester, 'Today');
      expect(line(tester), isNot(first));
    });

    testWidgets('tapping the coach tip fills in its question', (tester) async {
      await openApp(tester);
      await tab(tester, 'Coach');
      // The demo opens an earlier chat: he is in the app bar and under the chat.
      expect(find.descendant(of: find.byType(AppBar), matching: find.byType(OzzieView)), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('ozzie-line')));
      await tester.tap(find.byKey(const Key('ozzie-line')));
      await tester.pumpAndSettle();
      final input = tester.widget<TextField>(find.byKey(const Key('coach-input')));
      expect(input.controller!.text, endsWith('?'));
      // Once a question is asked, Ozzie leaves the chat to the coach.
      await tester.tap(find.byKey(const Key('coach-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ozzie-line')), findsNothing);
    });

    testWidgets('Settings turns the tips off, and the choice is saved', (tester) async {
      await openApp(tester);
      await tab(tester, 'Settings');
      final tips = find.byKey(const Key('settings-ozzie-tips'));
      await tester.scrollUntilVisible(tips, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(tips);
      await tester.pumpAndSettle();
      await tester.tap(tips);
      await tester.pumpAndSettle();
      await tab(tester, 'Today');
      expect(find.byKey(const Key('ozzie-line')), findsNothing);
      expect((await SharedPreferences.getInstance()).getBool('ozzie_tips'), isFalse);
    });

    testWidgets('no tip without a connection', (tester) async {
      await openApp(tester, overrides: [gameProvider.overrideWith((ref) async => null)]);
      expect(find.byType(OzzieTip), findsOneWidget);
      expect(find.byType(OzzieView), findsNothing);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...demoOverrides(),
          todayDateProvider.overrideWithValue(_noon),
          ambientMotionProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(body: OzzieTip(advice: (game, _) => coachAdvice(game), onAsk: (_) {})),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ozzie-line')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
