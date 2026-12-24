import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/play/domain/habits.dart';
import 'daily_metrics.dart';
import 'health_repository.dart';
import 'providers.dart';

/// A habit to add: which one and how many days a week keep its chain.
typedef NewHabit = ({HabitKey key, int daysPerWeek});

/// Habits and one-tap check-ins. Bracelet habits are judged from synced days.
abstract class HabitRepository {
  Future<List<Habit>> fetchHabits(String userId);

  /// Dates each one-tap habit was done on, from [from] on, by habit id.
  Future<Map<String, Set<DateTime>>> fetchChecks(String userId, DateTime from);

  /// Adds [habits], starting on [today].
  Future<void> addHabits(String userId, List<NewHabit> habits, DateTime today);

  Future<void> updateHabit(Habit habit);
  Future<void> removeHabit(String habitId);

  /// Marks a one-tap habit done or not done on [date].
  Future<void> setCheck(String userId, String habitId, DateTime date, {required bool done});
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

class SupabaseHabitRepository implements HabitRepository {
  SupabaseHabitRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<List<Habit>> fetchHabits(String userId) async {
    final rows = await _client
        .from('habits')
        .select('id,key,days_per_week,cue,action,started_on')
        .eq('user_id', userId)
        .order('created_at');
    return [for (final row in rows) ?Habit.fromJson(Map<String, dynamic>.from(row))];
  }

  @override
  Future<Map<String, Set<DateTime>>> fetchChecks(String userId, DateTime from) async {
    // The API returns at most 1,000 rows at a time.
    const page = 1000;
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += page) {
      final batch = await _client
          .from('habit_checks')
          .select('habit_id,date')
          .eq('user_id', userId)
          .gte('date', _isoDate(from))
          .order('date', ascending: true)
          .order('habit_id', ascending: true)
          .range(offset, offset + page - 1);
      rows.addAll(batch);
      if (batch.length < page) break;
    }
    final checks = <String, Set<DateTime>>{};
    for (final row in rows) {
      final date = DateTime.tryParse('${row['date']}');
      final id = row['habit_id'];
      if (date == null || id is! String) continue;
      checks.putIfAbsent(id, () => {}).add(civilDate(date));
    }
    return checks;
  }

  @override
  Future<void> addHabits(String userId, List<NewHabit> habits, DateTime today) async {
    if (habits.isEmpty) return;
    await _client.from('habits').insert([
      for (final habit in habits)
        {
          'user_id': userId,
          'key': habit.key.code,
          'days_per_week': habit.daysPerWeek,
          'started_on': _isoDate(today),
        },
    ]);
  }

  @override
  Future<void> updateHabit(Habit habit) => _client
      .from('habits')
      .update({
        'days_per_week': habit.daysPerWeek,
        'cue': _text(habit.cue),
        'action': _text(habit.action),
      })
      .eq('id', habit.id);

  @override
  Future<void> removeHabit(String habitId) => _client.from('habits').delete().eq('id', habitId);

  @override
  Future<void> setCheck(String userId, String habitId, DateTime date, {required bool done}) async {
    final day = _isoDate(date);
    if (done) {
      await _client.from('habit_checks').upsert(
        {'habit_id': habitId, 'user_id': userId, 'date': day},
        onConflict: 'habit_id,date',
        ignoreDuplicates: true,
      );
    } else {
      await _client.from('habit_checks').delete().eq('habit_id', habitId).eq('date', day);
    }
  }
}

/// Keeps habits in memory: demo mode, tests and builds without a backend.
class InMemoryHabitRepository implements HabitRepository {
  InMemoryHabitRepository({List<Habit> habits = const [], Map<String, Set<DateTime>> checks = const {}})
    : _habits = [...habits],
      _checks = {for (final e in checks.entries) e.key: {...e.value}};

  /// Demo mode: two bracelet habits and two one-tap habits, with weeks of history.
  factory InMemoryHabitRepository.demo(DateTime today) {
    final day = civilDate(today);
    DateTime ago(int days) => DateTime.utc(day.year, day.month, day.day - days);
    final screensMissed = {4, 11, 12, 19};
    return InMemoryHabitRepository(
      habits: [
        Habit(id: 'demo-sleep', key: HabitKey.sleep7h, startedOn: ago(34), daysPerWeek: 6),
        Habit(id: 'demo-steps', key: HabitKey.steps7000, startedOn: ago(30)),
        Habit(
          id: 'demo-screens',
          key: HabitKey.screensOff,
          startedOn: ago(26),
          cue: 'brush my teeth',
          action: 'put my phone on the charger',
        ),
        Habit(id: 'demo-daylight', key: HabitKey.daylight, startedOn: ago(12)),
      ],
      checks: {
        'demo-screens': {for (var d = 1; d <= 26; d++) if (!screensMissed.contains(d)) ago(d)},
        'demo-daylight': {for (var d = 0; d <= 12; d++) if (d != 6) ago(d)},
      },
    );
  }

  final List<Habit> _habits;
  final Map<String, Set<DateTime>> _checks;
  var _next = 0;

  @override
  Future<List<Habit>> fetchHabits(String userId) async => [..._habits];

  @override
  Future<Map<String, Set<DateTime>>> fetchChecks(String userId, DateTime from) async => {
    for (final e in _checks.entries) e.key: {...e.value.where((d) => !d.isBefore(civilDate(from)))},
  };

  @override
  Future<void> addHabits(String userId, List<NewHabit> habits, DateTime today) async {
    for (final habit in habits) {
      if (_habits.length >= maxHabits) throw StateError('habit_limit');
      if (_habits.any((h) => h.key == habit.key)) continue;
      _habits.add(Habit(
        id: 'local-${_next++}',
        key: habit.key,
        startedOn: civilDate(today),
        daysPerWeek: habit.daysPerWeek,
      ));
    }
  }

  @override
  Future<void> updateHabit(Habit habit) async {
    final i = _habits.indexWhere((h) => h.id == habit.id);
    if (i >= 0) {
      _habits[i] = Habit(
        id: habit.id,
        key: habit.key,
        startedOn: _habits[i].startedOn,
        daysPerWeek: habit.daysPerWeek,
        cue: _text(habit.cue),
        action: _text(habit.action),
      );
    }
  }

  @override
  Future<void> removeHabit(String habitId) async {
    _habits.removeWhere((h) => h.id == habitId);
    _checks.remove(habitId);
  }

  @override
  Future<void> setCheck(String userId, String habitId, DateTime date, {required bool done}) async {
    final set = _checks.putIfAbsent(habitId, () => {});
    done ? set.add(civilDate(date)) : set.remove(civilDate(date));
  }
}

final habitRepositoryProvider = Provider<HabitRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  return client == null ? InMemoryHabitRepository() : SupabaseHabitRepository(client);
});

/// Synced days from [from] to [to], a year at a time: the API returns at most
/// 1,000 rows.
Future<List<DailyMetrics>> _fetchDays(
  HealthRepository repository, String userId, DateTime from, DateTime to,
) async {
  final years = <Future<List<DailyMetrics>>>[];
  for (var start = from; !start.isAfter(to); start = start.add(const Duration(days: 365))) {
    final end = start.add(const Duration(days: 364));
    years.add(repository.fetchRange(userId, start, end.isAfter(to) ? to : end));
  }
  return [for (final rows in await Future.wait(years)) ...rows];
}

/// The user's habits worked out for today. Null before health consent.
final habitBoardProvider = FutureProvider<HabitBoard?>((ref) async {
  final today = civilDate(ref.watch(todayDateProvider));
  final userId = ref.watch(currentUserProvider.select((user) => user?.id));
  if (!ref.watch(backendConfiguredProvider) || userId == null) return null;
  final profile = await ref.watch(profileProvider.future);
  if (profile?.hasHealthConsent != true) return null;
  final repository = ref.watch(habitRepositoryProvider);
  final habits = await repository.fetchHabits(userId);
  if (habits.isEmpty) return HabitBoard(today: today);

  final from = habits.map((h) => civilDate(h.startedOn)).reduce((a, b) => a.isBefore(b) ? a : b);
  final needsRows = habits.any((h) => h.spec.source == HabitSource.bracelet);
  // The usual wake time looks at the two weeks before the start too.
  final rowsFrom = DateTime.utc(from.year, from.month, from.day - 14);
  final (checks, rows) = await (
    repository.fetchChecks(userId, from),
    needsRows
        ? _fetchDays(ref.watch(healthRepositoryProvider), userId, rowsFrom, today)
        : Future.value(const <DailyMetrics>[]),
  ).wait;
  return HabitBoard(
    today: today,
    tracks: [
      for (final habit in habits)
        trackHabit(habit, today: today, rows: rows, checks: checks[habit.id] ?? const {}),
    ],
  );
});
