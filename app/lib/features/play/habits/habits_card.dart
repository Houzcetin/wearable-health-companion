import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/habit_repository.dart';
import '../domain/habits.dart';
import 'habit_style.dart';

/// Play's habits card: each habit's chain and its last week, or an invitation
/// to pick some. Hidden while loading and without health consent.
class HabitsCard extends ConsumerWidget {
  const HabitsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(habitBoardProvider).value;
    if (board == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.m),
      child: AppCard(
        onTap: () => context.go(board.isEmpty ? '/play/habits/new' : '/play/habits'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Habits', style: AppType.label(color: muted))),
                if (!board.isEmpty) ...[
                  Text(
                    '${board.tracks.where((t) => t.doneToday).length}/${board.tracks.length} today',
                    style: AppType.mono(size: 12, color: muted),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Icon(Icons.chevron_right, size: 20, color: muted),
                ],
              ],
            ),
            const SizedBox(height: AppSpace.s),
            if (board.isEmpty) ...[
              Text('Keep a chain going', style: AppType.number(26, color: theme.colorScheme.onSurface)),
              const SizedBox(height: AppSpace.xs),
              Text(
                'Pick a habit or two. Sleep, bedtime and steps tick themselves off from your bracelet.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpace.m),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  onPressed: () => context.go('/play/habits/new'),
                  child: const Text('Pick habits'),
                ),
              ),
            ] else
              for (final track in board.tracks) _Row(track: track),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.track});
  final HabitTrack track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HabitPalette.of(context, track.spec.family);
    final week = track.days.length > 7 ? track.days.sublist(track.days.length - 7) : track.days;
    return Semantics(
      button: true,
      label: '${track.spec.name}, ${chainLabel(track.streak)}, ${track.doneToday ? 'done today' : 'not done yet today'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.inset),
        onTap: () => context.go('/play/habits?habit=${Uri.encodeQueryComponent(track.habit.id)}'),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Icon(track.spec.icon, size: 20, color: palette.fill),
              const SizedBox(width: AppSpace.m),
              Expanded(
                child: Text(
                  track.spec.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              for (final day in week) _Link(day: day, palette: palette, today: identical(day, track.today)),
              const SizedBox(width: AppSpace.s),
              SizedBox(
                width: 30,
                child: Text(
                  '${track.streak}',
                  textAlign: TextAlign.right,
                  style: AppType.number(22, color: track.streak > 0 ? palette.fill : theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One of the last seven days as a small link.
class _Link extends StatelessWidget {
  const _Link({required this.day, required this.palette, required this.today});
  final HabitDay day;
  final HabitPalette palette;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color? fill, Color border) = switch (day.status) {
      HabitDayStatus.done => (palette.fill, palette.fill),
      HabitDayStatus.freeze => (HabitPalette.freeze(context), HabitPalette.freeze(context)),
      HabitDayStatus.missed => (null, scheme.error.withValues(alpha: 0.6)),
      HabitDayStatus.open => (null, scheme.onSurface),
      _ => (null, scheme.outline),
    };
    return Container(
      width: 11,
      height: 8,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border, width: today ? 2 : 1.5),
      ),
    );
  }
}
