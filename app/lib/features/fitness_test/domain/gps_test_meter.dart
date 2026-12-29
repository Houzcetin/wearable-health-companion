import 'dart:math' as math;

import '../../../data/fitness_test_repository.dart';

/// One position from the phone. Kept in memory only, never saved or sent.
class GpsFix {
  const GpsFix({
    required this.time,
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
  });

  /// When the phone was here, on the GPS clock. That can differ from the
  /// phone's own clock, so the two are never subtracted from each other.
  final DateTime time;
  final double latitude, longitude;

  /// Radius in metres the phone is likely within; infinity when unknown.
  final double accuracyM;
}

/// Metres between two positions (haversine).
double metresBetween(GpsFix a, GpsFix b) {
  const earthRadiusM = 6371008.8, degree = math.pi / 180;
  final dLat = (b.latitude - a.latitude) * degree;
  final dLon = (b.longitude - a.longitude) * degree;
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(a.latitude * degree) *
          math.cos(b.latitude * degree) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * earthRadiusM * math.asin(math.min(1, math.sqrt(h)));
}

enum GpsTestPhase { searching, ready, running, finished }

/// Why a finished test has no number.
enum GpsTestProblem {
  /// No usable position for too long, so the distance would be too short.
  weakSignal,

  /// The distance was not covered within [GpsTestMeter.maxTestSeconds].
  tooLong,
}

/// How a test ended: the metres (12-minute run) or seconds (the others) to
/// enter, or a [problem].
class GpsTestResult {
  const GpsTestResult.distance(int this.distanceM) : seconds = null, problem = null;
  const GpsTestResult.time(int this.seconds) : distanceM = null, problem = null;
  const GpsTestResult.failed(GpsTestProblem this.problem)
    : distanceM = null, seconds = null;
  final int? distanceM, seconds;
  final GpsTestProblem? problem;
}

/// Measures one fitness test from GPS positions and ends it by itself: at 12
/// minutes, or when the distance is covered. The exact finish lies between two
/// positions, so it is interpolated.
///
/// `now` is the phone's clock. It only measures the time since a position
/// arrived; the test itself is timed on the positions' own clock.
class GpsTestMeter {
  GpsTestMeter(this.kind);
  final FitnessTestKind kind;

  /// Positions less certain than this are ignored.
  static const maxAccuracyM = 20.0;

  /// Faster than any runner: a jump in the signal, not movement.
  static const maxSpeedMps = 12.0;

  /// Distance counts in steps this long. Shorter ones are mostly GPS jitter,
  /// which would add up; longer ones would cut the corners of a track.
  static const minStepM = 10.0;

  /// Longer than this without a usable position counts as signal lost.
  static const maxGapSeconds = 10;

  /// More lost time than this makes the distance too uncertain.
  static const maxLostSeconds = 30;

  /// The longest time the test form takes.
  static const maxTestSeconds = 1800;

  /// How long to wait for a position after the 12 minutes are up.
  static const finishGraceSeconds = 20;

  static const runSeconds = 720;

  /// Metres to cover, or null for the 12-minute run.
  double? get targetM => switch (kind) {
    FitnessTestKind.run12min => null,
    FitnessTestKind.run2400m => 2400,
    FitnessTestKind.walk1600m => 1600,
  };

  GpsFix? _latest; // The newest position, usable or not: it keeps the time.
  DateTime? _latestArrival;
  bool _steady = false;

  DateTime? _startTime;
  late GpsFix _previous; // The last usable position.
  late GpsFix _anchor; // Where the last counted step ended.
  double _countedM = 0, _totalM = 0, _lostSeconds = 0;
  GpsTestResult? _result;

  GpsTestResult? get result => _result;

  /// Metres covered so far.
  double get distanceM => _totalM;

  /// The newest position's accuracy, or null before the first.
  double? get accuracyM => _latest?.accuracyM;

  GpsTestPhase phase(DateTime now) {
    if (_result != null) return GpsTestPhase.finished;
    if (_startTime != null) return GpsTestPhase.running;
    final arrival = _latestArrival;
    return arrival != null &&
            _steady &&
            _usable(_latest!) &&
            _secondsBetween(arrival, now) <= 5
        ? GpsTestPhase.ready
        : GpsTestPhase.searching;
  }

  /// Seconds since the start, up to the end of the test.
  int elapsedSeconds(DateTime now) => _startTime == null
      ? 0
      : math.max(0, _elapsed(now).floor());

  /// True while the running test has no usable position.
  bool signalLost(DateTime now) =>
      _startTime != null &&
      _result == null &&
      _secondsBetween(_previous.time, _timeAt(now)) > maxGapSeconds;

  /// Starts the test. Only when [phase] is ready.
  void start(DateTime now) {
    assert(phase(now) == GpsTestPhase.ready);
    _startTime = _timeAt(now);
    _previous = _anchor = _latest!;
  }

  /// Takes a position that reached the app at [now].
  void add(GpsFix fix, DateTime now) {
    if (_result != null) return;
    final before = _latest, beforeArrival = _latestArrival;
    if (before != null && !fix.time.isAfter(before.time)) return;
    // The first position can be an old, cached one. The clock is trusted once
    // two positions are as far apart as their arrivals.
    _steady = before != null &&
        (_secondsBetween(before.time, fix.time) - _secondsBetween(beforeArrival!, now))
                .abs() <
            2;
    _latest = fix;
    _latestArrival = now;
    if (_startTime != null) _measure(fix);
  }

  /// Ends a test that positions no longer end: call it about once a second.
  void tick(DateTime now) {
    if (_startTime == null || _result != null) return;
    final elapsed = _elapsed(now);
    if (targetM == null) {
      if (elapsed > runSeconds + finishGraceSeconds) {
        _result = const GpsTestResult.failed(GpsTestProblem.weakSignal);
      }
    } else if (elapsed > maxTestSeconds) {
      _result = const GpsTestResult.failed(GpsTestProblem.tooLong);
    }
  }

  void _measure(GpsFix fix) {
    if (!_usable(fix)) return;
    final seconds = _secondsBetween(_previous.time, fix.time);
    if (metresBetween(_previous, fix) / seconds > maxSpeedMps) return;

    final fromS = _secondsBetween(_startTime!, _previous.time);
    final toS = fromS + seconds;
    final fromM = _totalM;
    final step = metresBetween(_anchor, fix);
    _totalM = _countedM + step;
    if (step >= minStepM) {
      _countedM = _totalM;
      _anchor = fix;
    }
    _previous = fix;
    if (seconds > maxGapSeconds) _lostSeconds += seconds;

    final target = targetM;
    if (target == null) {
      if (toS < runSeconds) return;
      final share = (runSeconds - fromS) / seconds;
      final metres = fromM + (_totalM - fromM) * share;
      _finish(GpsTestResult.distance(metres.round()));
    } else if (_totalM >= target) {
      final share = (target - fromM) / (_totalM - fromM);
      final taken = fromS + seconds * share;
      _finish(
        taken > maxTestSeconds
            ? const GpsTestResult.failed(GpsTestProblem.tooLong)
            : GpsTestResult.time(taken.round()),
      );
    }
  }

  void _finish(GpsTestResult result) => _result = _lostSeconds > maxLostSeconds
      ? const GpsTestResult.failed(GpsTestProblem.weakSignal)
      : result;

  bool _usable(GpsFix fix) => fix.accuracyM > 0 && fix.accuracyM <= maxAccuracyM;

  /// [now] on the positions' clock.
  DateTime _timeAt(DateTime now) => _latest!.time.add(now.difference(_latestArrival!));

  double _elapsed(DateTime now) => _secondsBetween(_startTime!, _timeAt(now));
}

double _secondsBetween(DateTime from, DateTime to) =>
    to.difference(from).inMicroseconds / Duration.microsecondsPerSecond;
