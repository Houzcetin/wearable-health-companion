import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/daily_metrics.dart';
import '../../../data/habit_repository.dart';
import '../../../data/providers.dart';
import '../domain/habits.dart';

/// Marks a one-tap habit done or not on [date], then reloads the board.
/// Returns false, after saying so, when the write fails.
Future<bool> setHabitCheck(
  BuildContext context,
  WidgetRef ref,
  HabitTrack track,
  DateTime date, {
  required bool done,
}) => _save(context, ref, (repository, userId) =>
    repository.setCheck(userId, track.habit.id, date, done: done));

Future<bool> addHabits(BuildContext context, WidgetRef ref, List<NewHabit> habits) {
  final today = civilDate(ref.read(todayDateProvider));
  return _save(context, ref, (repository, userId) => repository.addHabits(userId, habits, today));
}

Future<bool> updateHabit(BuildContext context, WidgetRef ref, Habit habit) =>
    _save(context, ref, (repository, _) => repository.updateHabit(habit));

Future<bool> removeHabit(BuildContext context, WidgetRef ref, Habit habit) =>
    _save(context, ref, (repository, _) => repository.removeHabit(habit.id));

Future<bool> _save(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(HabitRepository repository, String userId) write,
) async {
  final userId = ref.read(currentUserProvider)?.id;
  if (userId == null) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The user may leave the screen while this saves, and [ref] stops working then.
  // The container still reloads the board, so Play shows the change.
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await write(ref.read(habitRepositoryProvider), userId);
  } catch (_) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Could not save that. Check your connection and try again.')),
    );
    return false;
  }
  container.invalidate(habitBoardProvider);
  try {
    await container.read(habitBoardProvider.future);
  } catch (_) {
    // The screen shows the load error with a retry.
  }
  return true;
}
