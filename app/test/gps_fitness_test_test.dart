import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/core/theme.dart';
import 'package:wearable_companion/data/fitness_test_repository.dart';
import 'package:wearable_companion/data/heart_rate_repository.dart' show nowProvider;
import 'package:wearable_companion/data/providers.dart';
import 'package:wearable_companion/features/fitness_test/data/gps_source.dart';
import 'package:wearable_companion/features/fitness_test/domain/gps_test_meter.dart';
import 'package:wearable_companion/features/fitness_test/fitness_test_screens.dart';

import 'support/fake_repositories.dart';

class _FakeGps implements GpsSource {
  _FakeGps({this.supported = true, this.access = GpsAccess.granted});
  @override
  final bool supported;
  GpsAccess access;
  final opened = <GpsAccess>[];
  int requests = 0, cancels = 0;
  StreamController<GpsFix>? _controller;
  bool get listening => _controller?.hasListener ?? false;

  @override
  Future<GpsAccess> requestAccess() async {
    requests++;
    return access;
  }

  @override
  Stream<GpsFix> get fixes =>
      (_controller = StreamController<GpsFix>(onCancel: () => cancels++)).stream;

  @override
  Future<void> openSettings(GpsAccess access) async => opened.add(access);
}

void main() {
  late _FakeGps gps;
  late InMemoryFitnessTestRepository repository;
  late DateTime now;
  late double metres;
  late int alerts;

  Future<void> open(
    WidgetTester tester,
    FitnessTestKind kind, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    now = DateTime(2026, 11, 12, 8);
    metres = 0;
    alerts = 0;
    repository = InMemoryFitnessTestRepository();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final auth = FakeAuthRepository();
    addTearDown(auth.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendConfiguredProvider.overrideWithValue(true),
          authRepositoryProvider.overrideWithValue(auth),
          profileRepositoryProvider.overrideWithValue(
            FakeProfileRepository(birthYear: 1996),
          ),
          fitnessTestRepositoryProvider.overrideWithValue(repository),
          todayDateProvider.overrideWithValue(testToday),
          nowProvider.overrideWithValue(() => now),
          gpsSourceProvider.overrideWithValue(gps),
          testFinishAlertProvider.overrideWithValue(() async => alerts++),
        ],
        child: MaterialApp(
          theme: buildTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Consumer(
            builder: (context, ref, _) {
              ref.watch(profileProvider);
              return Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => FitnessTestScreen(kind: kind),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  /// [seconds] seconds with one position each, moving at [speed] m/s.
  Future<void> move(WidgetTester tester, int seconds, double speed) async {
    for (var i = 0; i < seconds && gps.listening; i++) {
      now = now.add(const Duration(seconds: 1));
      metres += speed;
      gps._controller!.add(GpsFix(
        time: now,
        latitude: 41 + metres / (6371008.8 * math.pi / 180),
        longitude: 29,
        accuracyM: 4.2,
      ));
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
  }

  Future<void> measure(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('fitness-test-gps')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  FilledButton button(WidgetTester tester, String key) =>
      tester.widget<FilledButton>(find.byKey(Key(key)));
  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  setUp(() => gps = _FakeGps());

  testWidgets('a 12-minute run is measured, filled in and saved', (tester) async {
    await open(tester, FitnessTestKind.run12min);
    expect(gps.requests, 0, reason: 'no permission prompt before the choice');
    expect(find.textContaining('Your route is never saved'), findsOneWidget);
    await measure(tester);
    expect(find.text('Waiting for GPS…'), findsOneWidget);
    expect(button(tester, 'gps-start').onPressed, isNull);

    await move(tester, 3, 0);
    expect(find.text('GPS is accurate to 5 m'), findsOneWidget);
    await tester.tap(find.byKey(const Key('gps-start')));
    await tester.pump();
    expect(text(tester, 'gps-left'), '12:00');

    await move(tester, 100, 3);
    expect(text(tester, 'gps-left'), '10:20');
    expect(text(tester, 'gps-done'), '300 m so far');

    await move(tester, 700, 3);
    await tester.pumpAndSettle();
    expect(gps.listening, isFalse, reason: 'GPS stops with the test');
    expect(alerts, 1);
    expect(find.text('Measured with GPS'), findsOneWidget);
    expect(find.text('2,160 m', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Man'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-see-result')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitness-test-save')));
    await tester.pumpAndSettle();
    final saved = (await repository.fetchTests('u')).single;
    expect([saved.distanceM, saved.vo2Max], [2160, 37.0]);
    expect(saved.toInsert('u').keys, unorderedEquals([
      'user_id', 'kind', 'tested_on', 'sex', 'vo2_max', 'distance_m', 'age',
    ]), reason: 'no position is saved');
  });

  testWidgets('the walk fills in the time and asks for the heart rate', (tester) async {
    await open(tester, FitnessTestKind.walk1600m);
    await measure(tester);
    await move(tester, 3, 0);
    await tester.tap(find.byKey(const Key('gps-start')));
    await tester.pump();
    await move(tester, 200, 2);
    expect(text(tester, 'gps-left'), '1,200');
    expect(text(tester, 'gps-done'), '3:20 min so far');
    await move(tester, 700, 2);
    await tester.pumpAndSettle();
    expect(find.text('13:20 min', findRichText: true), findsOneWidget);
    expect(find.textContaining('Now set your heart rate'), findsOneWidget);
  });

  testWidgets('leaving a running test asks first', (tester) async {
    await open(tester, FitnessTestKind.run2400m);
    await measure(tester);
    await move(tester, 3, 0);
    await tester.tap(find.byKey(const Key('gps-start')));
    await tester.pump();
    await move(tester, 20, 3);

    await tester.tap(find.byKey(const Key('gps-stop')));
    await tester.pumpAndSettle();
    expect(find.text('Stop the test?'), findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await tester.pumpAndSettle();
    expect(gps.listening, isTrue);

    await tester.tap(find.byKey(const Key('fitness-test-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gps-confirm-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fitness-test-gps')), findsOneWidget);
    expect([gps.listening, gps.cancels, alerts], [false, 1, 0]);
  });

  testWidgets('a lost signal gives no number and offers both ways on', (tester) async {
    await open(tester, FitnessTestKind.run12min);
    await measure(tester);
    await move(tester, 3, 0);
    await tester.tap(find.byKey(const Key('gps-start')));
    await tester.pump();
    await move(tester, 60, 3);
    for (var i = 0; i < 15; i++) {
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('GPS signal lost'), findsOneWidget);
    now = now.add(const Duration(minutes: 12));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('The GPS signal was too weak'), findsOneWidget);
    expect(gps.listening, isFalse);

    await tester.tap(find.byKey(const Key('gps-try-again')));
    await tester.pump();
    await tester.pump();
    expect(gps.listening, isTrue);
    await tester.tap(find.byKey(const Key('gps-manual')));
    await tester.pumpAndSettle();
    expect(find.text('Your result'), findsOneWidget);
    expect(find.text('Measured with GPS'), findsNothing);
    expect(gps.listening, isFalse);
  });

  testWidgets('blocked access opens settings and checks again on return', (tester) async {
    gps.access = GpsAccess.blocked;
    await open(tester, FitnessTestKind.run12min);
    await measure(tester);
    expect(find.text('Nazir may not use your location'), findsOneWidget);
    void resume() {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    resume(); // The permission dialog closing: no second question.
    await tester.pump();
    expect(gps.requests, 1);
    await tester.tap(find.byKey(const Key('gps-fix-access')));
    expect(gps.opened, [GpsAccess.blocked]);
    gps.access = GpsAccess.granted;
    resume();
    await tester.pump();
    await tester.pump();
    expect(gps.requests, 2);
    expect(find.text('Waiting for GPS…'), findsOneWidget);
  });

  testWidgets('every access problem has its own words', (tester) async {
    for (final (access, title, action) in [
      (GpsAccess.off, 'Location is off', 'Open settings'),
      (GpsAccess.approximate, 'Precise location is off', 'Open settings'),
      (GpsAccess.denied, 'Nazir may not use your location', 'Try again'),
      (GpsAccess.unavailable, 'No GPS signal from this phone', 'Try again'),
    ]) {
      gps = _FakeGps(access: access);
      await tester.pumpWidget(const SizedBox());
      await open(tester, FitnessTestKind.run12min);
      await measure(tester);
      expect(find.text(title), findsOneWidget);
      expect(find.text(action), findsOneWidget);
    }
  });

  testWidgets('without GPS the guide only takes a result by hand', (tester) async {
    gps = _FakeGps(supported: false);
    await open(tester, FitnessTestKind.run12min);
    expect(find.byKey(const Key('fitness-test-gps')), findsNothing);
    expect(find.textContaining('Start your watch or running app'), findsOneWidget);
    expect(button(tester, 'fitness-test-done').onPressed, isNotNull);
  });

  testWidgets('fits large text', (tester) async {
    await open(tester, FitnessTestKind.run2400m, textScale: 2);
    await measure(tester);
    await move(tester, 3, 0);
    await tester.tap(find.byKey(const Key('gps-start')));
    await tester.pump();
    await move(tester, 5, 3);
    expect(tester.takeException(), isNull);
  });
}
