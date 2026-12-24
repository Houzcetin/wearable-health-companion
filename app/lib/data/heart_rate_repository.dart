import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_repository.dart';
import 'providers.dart';

class HeartRatePoint {
  const HeartRatePoint(this.at, this.bpm);
  factory HeartRatePoint.fromJson(Map<String, dynamic> json) => HeartRatePoint(
    DateTime.parse(json['at'] as String), (json['bpm'] as num).round());
  final DateTime at;
  final int bpm;
}

/// Today's heart rate from Google Health. It is as recent as the tracker's
/// last sync, so it is never called live. Kept in memory only.
class HeartRateDay {
  const HeartRateDay({
    required this.dayStart,
    required this.dayEnd,
    this.latest,
    this.points = const [],
    this.low,
    this.average,
    this.high,
    this.fetchedAt,
  });

  factory HeartRateDay.fromJson(Map<String, dynamic> json) => HeartRateDay(
    dayStart: DateTime.parse(json['day_start'] as String),
    dayEnd: DateTime.parse(json['day_end'] as String),
    latest: json['latest'] == null
        ? null
        : HeartRatePoint.fromJson(Map<String, dynamic>.from(json['latest'] as Map)),
    points: [
      for (final point in json['points'] as List)
        HeartRatePoint.fromJson(Map<String, dynamic>.from(point as Map)),
    ],
    low: (json['low'] as num?)?.round(),
    average: (json['average'] as num?)?.round(),
    high: (json['high'] as num?)?.round(),
  );

  /// Length of one average in [points].
  static const window = Duration(minutes: 10);

  final DateTime dayStart, dayEnd;

  /// The newest reading, from today or yesterday.
  final HeartRatePoint? latest;

  /// Ten-minute averages, oldest first, each with its window's start. Windows
  /// without readings are absent.
  final List<HeartRatePoint> points;

  /// Lowest and highest single readings today, so they can lie outside the
  /// averages in [points].
  final int? low, average, high;

  /// When the app read this, to refresh an old read when a screen opens.
  final DateTime? fetchedAt;

  HeartRateDay readAt(DateTime time) => HeartRateDay(
    dayStart: dayStart, dayEnd: dayEnd, latest: latest, points: points,
    low: low, average: average, high: high, fetchedAt: time,
  );

  /// [points] split where readings are missing, so a chart shows the gap.
  List<List<HeartRatePoint>> get runs {
    final runs = <List<HeartRatePoint>>[];
    for (final point in points) {
      if (runs.isEmpty || point.at.difference(runs.last.last.at) > window) runs.add([]);
      runs.last.add(point);
    }
    return runs;
  }
}

abstract class HeartRateRepository {
  Future<HeartRateDay?> fetchToday();
}

class SupabaseHeartRateRepository implements HeartRateRepository {
  SupabaseHeartRateRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<HeartRateDay?> fetchToday() async {
    try {
      final response = await _client.functions.invoke('heart-rate-today');
      return HeartRateDay.fromJson(Map<String, dynamic>.from(response.data as Map));
    } on FunctionException catch (error) {
      throw UserFacingException(heartRateErrorMessage(error.status, error.details));
    } catch (_) {
      throw UserFacingException(heartRateErrorMessage(0, null));
    }
  }
}

String heartRateErrorMessage(int status, Object? details) {
  if (status == 429) return 'Just checked. Try again in a few seconds.';
  final code = details is Map ? details['error'] : null;
  return switch (code) {
    'connection_inactive' || 'refresh_token_missing' || 'heart_rate_access' =>
      'Google Health did not allow this. Reconnect it in Settings.',
    _ => 'Could not read your heart rate. Please try again.',
  };
}

class NoHeartRateRepository implements HeartRateRepository {
  const NoHeartRateRepository();
  @override
  Future<HeartRateDay?> fetchToday() async => null;
}

/// Demo mode: an invented day up to a few minutes ago, with a walk around noon.
class DemoHeartRateRepository implements HeartRateRepository {
  DemoHeartRateRepository(this._clock);
  final DateTime Function() _clock;

  @override
  Future<HeartRateDay?> fetchToday() async {
    final now = _clock();
    final start = DateTime(now.year, now.month, now.day);
    final last = now.subtract(const Duration(minutes: 14));
    int bpm(DateTime at) {
      final hour = at.hour + at.minute / 60;
      final wave = 5 * math.sin(hour * 2.9) + 3 * math.sin(hour * 7.3);
      final walk = 52 * math.exp(-math.pow((hour - 12.7) / 0.35, 2));
      return ((hour < 7 ? 56 + wave / 2 : 74 + wave) + walk).round();
    }

    final points = [
      for (var at = start; at.isBefore(last); at = at.add(HeartRateDay.window))
        HeartRatePoint(at, bpm(at)),
    ];
    final values = [for (final point in points) point.bpm];
    return HeartRateDay(
      dayStart: start,
      dayEnd: DateTime(now.year, now.month, now.day + 1),
      latest: HeartRatePoint(last, bpm(last)),
      points: points,
      low: values.isEmpty ? null : values.reduce(math.min) - 3,
      average: values.isEmpty
          ? null
          : (values.reduce((a, b) => a + b) / values.length).round(),
      high: values.isEmpty ? null : values.reduce(math.max) + 6,
    );
  }
}

final heartRateRepositoryProvider = Provider<HeartRateRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null
      ? const NoHeartRateRepository()
      : SupabaseHeartRateRepository(client);
});

/// Overridable clock for "14 min ago".
final nowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// One read per user id, so an account change never shows the previous
/// person's reading. A failed refresh keeps the last reading. No automatic
/// retry: the server allows one read every 15 seconds.
final heartRateFetchProvider = FutureProvider.family<HeartRateDay?, String>(
  (ref, userId) async {
    final now = ref.watch(nowProvider);
    final day = await ref.watch(heartRateRepositoryProvider).fetchToday();
    return day?.readAt(now());
  },
  retry: (_, _) => null,
);

/// Today's heart rate, or null without an active Google Health connection.
final heartRateProvider = Provider<AsyncValue<HeartRateDay?>>((ref) {
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return const AsyncData(null);
  final active = ref.watch(connectionProvider.select((c) => c.value?.isActive == true));
  if (!active) return const AsyncData(null);
  return ref.watch(heartRateFetchProvider(userId));
});
