import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_companion/data/fitness_test_repository.dart';
import 'package:wearable_companion/features/fitness_test/domain/gps_test_meter.dart';

const _metresPerDegree = 6371008.8 * math.pi / 180;

/// The phone's clock when a run begins; the GPS clock is 90 seconds ahead.
final _phoneStart = DateTime.utc(2026, 11, 12, 8);
const _clockOffset = Duration(seconds: 90);

GpsFix _fixAt(double seconds, double x, double y, {double accuracy = 5}) => GpsFix(
  time: _phoneStart.add(_clockOffset).add(_s(seconds)),
  latitude: 41 + y / _metresPerDegree,
  longitude: 29 + x / (_metresPerDegree * math.cos(41 * math.pi / 180)),
  accuracyM: accuracy,
);

Duration _s(double seconds) => Duration(microseconds: (seconds * 1e6).round());
DateTime _phone(double seconds) => _phoneStart.add(_s(seconds));

/// A point [metres] along a 400 m track: two 84.39 m straights and two bends
/// with a radius of 36.8 m (the measured line).
(double, double) _track(double metres) {
  const straight = 84.39, radius = 36.8, bend = math.pi * radius;
  var m = metres % (2 * (straight + bend));
  if (m < straight) return (m, 0);
  m -= straight;
  if (m < bend) {
    final a = m / radius;
    return (straight + radius * math.sin(a), radius - radius * math.cos(a));
  }
  m -= bend;
  if (m < straight) return (straight - m, 2 * radius);
  final a = (m - straight) / radius;
  return (-radius * math.sin(a), radius + radius * math.cos(a));
}

/// Three still seconds, then a start at second 0 of the phone clock.
GpsTestMeter _started(FitnessTestKind kind) {
  final meter = GpsTestMeter(kind);
  for (var t = -3; t <= 0; t++) {
    meter.add(_fixAt(t.toDouble(), 0, 0), _phone(t.toDouble()));
  }
  return meter..start(_phone(0));
}

void main() {
  test('distance between positions', () {
    expect(metresBetween(_fixAt(0, 0, 0), _fixAt(0, 300, 400)), closeTo(500, 0.5));
  });

  group('before the start', () {
    test('ready after two accurate positions with a steady clock', () {
      final meter = GpsTestMeter(FitnessTestKind.run12min);
      expect(meter.phase(_phone(0)), GpsTestPhase.searching);
      // A cached position from five minutes ago, delivered now.
      meter.add(_fixAt(-300, 0, 0), _phone(0));
      expect(meter.phase(_phone(0)), GpsTestPhase.searching);
      meter.add(_fixAt(1, 0, 0), _phone(1));
      expect(meter.phase(_phone(1)), GpsTestPhase.searching);
      meter.add(_fixAt(2, 0, 0), _phone(2));
      expect(meter.phase(_phone(2)), GpsTestPhase.ready);
      expect(meter.phase(_phone(9)), GpsTestPhase.searching, reason: 'too old');
      meter.add(_fixAt(10, 0, 0, accuracy: 40), _phone(10));
      expect(meter.phase(_phone(10)), GpsTestPhase.searching, reason: 'inaccurate');
      expect([meter.elapsedSeconds(_phone(10)), meter.distanceM], [0, 0]);
    });
  });

  group('a steady run', () {
    test('12 minutes: the distance at exactly 720 seconds', () {
      final meter = _started(FitnessTestKind.run12min);
      // Positions every 0.7 s, so none falls on the finish.
      for (var t = 0.7; meter.result == null && t < 800; t += 0.7) {
        meter.add(_fixAt(t, 3.5 * t, 0), _phone(t));
      }
      expect(meter.result!.distanceM, closeTo(2520, 2));
      expect(meter.phase(_phone(730)), GpsTestPhase.finished);
    });

    test('2.4 km and 1.6 km: the time the distance was covered', () {
      for (final (kind, speed, seconds) in [
        (FitnessTestKind.run2400m, 3.7, 649),
        (FitnessTestKind.walk1600m, 1.9, 842),
      ]) {
        final meter = _started(kind);
        for (var t = 1.0; meter.result == null && t < 1800; t++) {
          meter.add(_fixAt(t, speed * t, 0), _phone(t));
        }
        expect(meter.result!.seconds, closeTo(seconds, 1), reason: '$kind');
      }
    });

    test('positions that arrive late still count at their own time', () {
      final meter = _started(FitnessTestKind.run12min);
      for (var t = 1.0; meter.result == null && t < 800; t++) {
        meter.add(_fixAt(t, 3 * t, 0), _phone(t + (t % 7)));
      }
      expect(meter.result!.distanceM, closeTo(2160, 2));
    });
  });

  test('a noisy run on a track stays within 2%', () {
    for (var seed = 0; seed < 20; seed++) {
      final random = math.Random(seed);
      double normal() =>
          math.sqrt(-2 * math.log(1 - random.nextDouble())) *
          math.cos(2 * math.pi * random.nextDouble());
      final meter = _started(FitnessTestKind.run12min);
      // GPS error drifts slowly (about 3 m) with a little noise on top.
      var driftX = 0.0, driftY = 0.0;
      for (var t = 1.0; meter.result == null && t < 800; t++) {
        driftX = 0.98 * driftX + 0.6 * normal();
        driftY = 0.98 * driftY + 0.6 * normal();
        final (x, y) = _track(3.4 * t);
        meter.add(
          _fixAt(t, x + driftX + 0.4 * normal(), y + driftY + 0.4 * normal()),
          _phone(t),
        );
      }
      expect(meter.result!.distanceM, closeTo(2448, 2448 * 0.02), reason: 'seed $seed');
    }
  });

  test('standing still adds next to nothing', () {
    final random = math.Random(1);
    final meter = _started(FitnessTestKind.run12min);
    for (var t = 1.0; t < 700; t++) {
      meter.add(
        _fixAt(t, 4 * random.nextDouble() - 2, 4 * random.nextDouble() - 2),
        _phone(t),
      );
    }
    expect(meter.distanceM, lessThan(10));
  });

  group('bad signal', () {
    test('a jump and inaccurate positions are ignored', () {
      final meter = _started(FitnessTestKind.run12min);
      for (var t = 1.0; meter.result == null && t < 800; t++) {
        final (dy, accuracy) = switch (t) {
          100 => (400.0, 5.0),
          200 || 201 || 202 => (60.0, 65.0),
          _ => (0.0, 5.0),
        };
        meter.add(_fixAt(t, 3 * t, dy, accuracy: accuracy), _phone(t));
      }
      expect(meter.result!.distanceM, closeTo(2160, 2));
    });

    GpsTestMeter runWithGap(double from, double to) {
      final meter = _started(FitnessTestKind.run12min);
      for (var t = 1.0; meter.result == null && t < 800; t++) {
        if (t > from && t < to) {
          meter.tick(_phone(t));
        } else {
          meter.add(_fixAt(t, 3 * t, 0), _phone(t));
        }
      }
      return meter;
    }

    test('a short gap is bridged, a long one gives no number', () {
      expect(runWithGap(300, 320).result!.distanceM, closeTo(2160, 2));
      expect(runWithGap(300, 340).result!.problem, GpsTestProblem.weakSignal);
    });

    test('signalLost shows while positions are missing', () {
      final meter = _started(FitnessTestKind.run12min)
        ..add(_fixAt(1, 3, 0), _phone(1));
      expect(meter.signalLost(_phone(8)), isFalse);
      expect(meter.signalLost(_phone(12)), isTrue);
      // Unusable positions do not bring the signal back.
      meter.add(_fixAt(13, 39, 0, accuracy: 80), _phone(13));
      expect(meter.signalLost(_phone(13)), isTrue);
      meter.add(_fixAt(14, 42, 0), _phone(14));
      expect(meter.signalLost(_phone(14)), isFalse);
    });

    test('no signal at the end of the 12 minutes ends the test', () {
      final meter = _started(FitnessTestKind.run12min);
      for (var t = 1.0; t < 715; t++) {
        meter.add(_fixAt(t, 3 * t, 0), _phone(t));
      }
      meter.tick(_phone(735));
      expect(meter.result, isNull);
      meter.tick(_phone(741));
      expect(meter.result!.problem, GpsTestProblem.weakSignal);
    });
  });

  test('a distance not covered in 30 minutes ends the test', () {
    final meter = _started(FitnessTestKind.walk1600m);
    for (var t = 1.0; t <= 1800; t++) {
      meter
        ..add(_fixAt(t, 0.5 * t, 0), _phone(t))
        ..tick(_phone(t));
    }
    expect(meter.result, isNull);
    meter.tick(_phone(1801));
    expect(meter.result!.problem, GpsTestProblem.tooLong);
  });
}
