import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../data/habit_repository.dart';
import '../domain/habits.dart';
import '../track/track_style.dart';
import 'chain_spiral.dart';
import 'habit_actions.dart';
import 'habit_style.dart';

/// Habits at night: the chosen habit's chain on the spiral, what today needs,
/// and every habit to switch between.
class HabitsScreen extends ConsumerStatefulWidget {
  const HabitsScreen({super.key, this.initialHabitId});
  final String? initialHabitId;

  @override
  ConsumerState<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends ConsumerState<HabitsScreen> {
  late String? _selected = widget.initialHabitId;
  bool _busy = false;

  Future<void> _set(HabitTrack track, {required bool done}) async {
    setState(() => _busy = true);
    await setHabitCheck(context, ref, track, track.today.date, done: done);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(habitBoardProvider);
    final board = async.value;
    final tracks = board?.tracks ?? const <HabitTrack>[];
    final track = tracks.where((t) => t.habit.id == _selected).firstOrNull ?? tracks.firstOrNull;

    return Theme(
      data: Theme.of(context).copyWith(brightness: Brightness.dark),
      child: Scaffold(
        backgroundColor: ChainColors.night,
        appBar: AppBar(
          backgroundColor: ChainColors.night,
          foregroundColor: Colors.white,
          title: Text('Habits', style: TrackType.body(size: 17, weight: FontWeight.w700, color: Colors.white)),
          actions: [
            if (track != null)
              IconButton(
                tooltip: 'Calendar',
                icon: const Icon(Icons.calendar_month_outlined),
                onPressed: () => context.go('/play/habits/${track.habit.id}'),
              ),
            if (board != null && !board.isFull)
              IconButton(
                tooltip: 'Add habits',
                icon: const Icon(Icons.add),
                onPressed: () => context.go('/play/habits/new'),
              ),
          ],
        ),
        body: switch (async) {
          AsyncError() when board == null => _Message(
            text: 'Could not load your habits.',
            action: 'Try again',
            onPressed: () => ref.invalidate(habitBoardProvider),
          ),
          _ when board == null => const Center(child: CircularProgressIndicator(color: ChainColors.volt)),
          _ when track == null => _Message(
            text: 'No habits yet. Pick one or two to start a chain.',
            action: 'Pick habits',
            onPressed: () => context.go('/play/habits/new'),
          ),
          _ => _Body(
            board: board,
            track: track,
            busy: _busy,
            onSelect: (t) => setState(() => _selected = t.habit.id),
            onSet: _set,
          ),
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.board,
    required this.track,
    required this.busy,
    required this.onSelect,
    required this.onSet,
  });
  final HabitBoard board;
  final HabitTrack track;
  final bool busy;
  final ValueChanged<HabitTrack> onSelect;
  final Future<void> Function(HabitTrack track, {required bool done}) onSet;

  @override
  Widget build(BuildContext context) {
    final round = track.roundDays;
    final link = round.length;
    final date = DateFormat('EEE d MMM').format(board.today).toUpperCase();
    final cue = track.habit.cue, action = track.habit.action;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(date, style: TrackType.label(size: 13, color: ChainColors.muted)),
                          const SizedBox(height: 2),
                          Semantics(
                            header: true,
                            child: Text('KEEP THE CHAIN', style: TrackType.display(38, color: ChainColors.text)),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      track.round == 0 ? 'link $link\nof $chainRound' : 'round ${track.round + 1}\nlink $link',
                      textAlign: TextAlign.right,
                      style: TrackType.mono(size: 12, weight: 500, color: ChainColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: LayoutBuilder(
                    builder: (context, constraints) => ChainSpiral(
                      key: ValueKey(track.habit.id),
                      size: constraints.maxWidth.clamp(260.0, 340.0),
                      days: round,
                      streak: track.streak,
                      best: track.best,
                      semanticLabel: '${track.spec.name}: ${chainLabel(track.streak)}, '
                          'best ${track.best}. Link $link of $chainRound.',
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const _Legend(),
                const SizedBox(height: 16),
                _TodayPanel(track: track, today: board.today, busy: busy, onSet: onSet),
                if (cue != null && action != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'After I $cue, I\'ll $action.',
                    textAlign: TextAlign.center,
                    style: TrackType.body(size: 14, color: ChainColors.muted),
                  ),
                ],
                const SizedBox(height: 20),
                Semantics(
                  header: true,
                  child: Text('TODAY', style: TrackType.label(size: 13, color: ChainColors.muted)),
                ),
                const SizedBox(height: 6),
                for (final t in board.tracks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: _HabitRow(track: t, selected: t.habit.id == track.habit.id, onTap: () => onSelect(t)),
                  ),
                const SizedBox(height: 12),
                Text(
                  track.habit.daysPerWeek == 7
                      ? 'One missed day a week is forgiven with a freeze. A second one breaks the chain.'
                      : '${track.habit.daysPerWeek} days a week keep this chain. A week that falls one short uses its freeze.',
                  style: TrackType.body(size: 13, color: ChainColors.muted),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: ChainColors.volt),
                    onPressed: () => context.go('/play/habits/${track.habit.id}'),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: const Text('Calendar and plan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget item(String label, Color color, {bool dashed = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 9,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: color, width: dashed ? 1.5 : 2.5),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: TrackType.body(size: 12, color: ChainColors.muted)),
      ],
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 14,
      runSpacing: 4,
      children: [
        item('this chain', ChainColors.volt),
        item('earlier', ChainColors.earlier),
        item('freeze', ChainColors.freeze),
        item('missed', ChainColors.missed, dashed: true),
      ],
    );
  }
}

class _TodayPanel extends StatelessWidget {
  const _TodayPanel({required this.track, required this.today, required this.busy, required this.onSet});
  final HabitTrack track;
  final DateTime today;
  final bool busy;
  final Future<void> Function(HabitTrack track, {required bool done}) onSet;

  @override
  Widget build(BuildContext context) {
    final day = track.today;
    final tap = track.spec.source == HabitSource.tap;
    if (tap && !track.doneToday) {
      return HoldToForgeButton(
        label: 'Hold to forge today\'s link',
        busy: busy,
        onForged: () => onSet(track, done: true),
      );
    }
    if (track.doneToday) {
      return _Panel(
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(color: ChainColors.volt, shape: BoxShape.circle),
              child: const Icon(Icons.check, size: 20, color: ChainColors.night),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tap ? 'Done today.' : '${day.detail ?? 'Done'}. Your bracelet logged it.',
                style: TrackType.body(size: 14, color: ChainColors.text),
              ),
            ),
            if (tap && canEditTap(track, today, today))
              TextButton(
                style: TextButton.styleFrom(foregroundColor: ChainColors.muted, minimumSize: const Size(48, 44)),
                onPressed: busy ? null : () => onSet(track, done: false),
                child: const Text('Undo'),
              ),
          ],
        ),
      );
    }
    final progress = day.progress;
    final goal = switch (track.habit.key) {
      HabitKey.sleep7h || HabitKey.bedBy2330 || HabitKey.steadyWake => 'Short of the goal, so no link today.',
      _ => 'The link forges itself when you reach the goal.',
    };
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            progress == null ? 'Waiting for today\'s sync from your bracelet.' : '${day.detail}. $goal',
            style: TrackType.body(size: 14, color: ChainColors.text),
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 8,
                color: ChainColors.progress,
                backgroundColor: ChainColors.track,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 62),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(color: ChainColors.panel, borderRadius: BorderRadius.circular(18)),
    alignment: Alignment.centerLeft,
    child: child,
  );
}

class _HabitRow extends StatelessWidget {
  const _HabitRow({required this.track, required this.selected, required this.onTap});
  final HabitTrack track;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bracelet = track.spec.source == HabitSource.bracelet;
    final status = track.doneToday
        ? 'done today'
        : bracelet
        ? 'not reached yet'
        : 'not done yet';
    return Semantics(
      selected: selected,
      button: true,
      label: '${track.spec.name}, ${chainLabel(track.streak)}, $status',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: selected ? ChainColors.volt : ChainColors.line, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(track.spec.icon, size: 22, color: ChainColors.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.spec.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TrackType.body(size: 15, weight: FontWeight.w600, color: ChainColors.text),
                        ),
                        Text(
                          '${bracelet ? 'Bracelet' : 'One tap'} · ${chainLabel(track.streak)}',
                          style: TrackType.body(size: 12, color: ChainColors.muted),
                        ),
                      ],
                    ),
                  ),
                  _Status(track: track),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.track});
  final HabitTrack track;

  @override
  Widget build(BuildContext context) {
    if (track.doneToday) {
      return Container(
        width: 26,
        height: 26,
        decoration: const BoxDecoration(color: ChainColors.volt, shape: BoxShape.circle),
        child: const Icon(Icons.check, size: 17, color: ChainColors.night),
      );
    }
    final progress = track.today.progress;
    if (track.spec.source == HabitSource.bracelet && progress != null) {
      return SizedBox.square(
        dimension: 26,
        child: CircularProgressIndicator(
          value: progress.clamp(0.0, 1.0),
          strokeWidth: 3.5,
          color: ChainColors.progress,
          backgroundColor: ChainColors.track,
        ),
      );
    }
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ChainColors.volt.withValues(alpha: 0.7), width: 2),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.action, required this.onPressed});
  final String text, action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: TrackType.body(size: 16, color: ChainColors.text)),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ChainColors.volt, foregroundColor: ChainColors.night),
            onPressed: onPressed,
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}
