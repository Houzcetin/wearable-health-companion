import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/habit_repository.dart';
import '../domain/habits.dart';
import 'habit_actions.dart';
import 'habit_style.dart';

/// One habit by the month: the chain on a calendar, the numbers behind it,
/// and its plan (days a week, the cue).
class HabitDetailScreen extends ConsumerStatefulWidget {
  const HabitDetailScreen({super.key, required this.habitId});
  final String habitId;

  @override
  ConsumerState<HabitDetailScreen> createState() => _HabitDetailScreenState();
}

class _HabitDetailScreenState extends ConsumerState<HabitDetailScreen> {
  DateTime? _month, _picked, _popped;
  bool _busy = false;

  Future<void> _tap(HabitTrack track, DateTime date, DateTime today) async {
    setState(() => _picked = date);
    if (_busy || !canEditTap(track, date, today)) return;
    final done = track.on(date)?.status == HabitDayStatus.done;
    setState(() {
      _busy = true;
      _popped = date;
    });
    await setHabitCheck(context, ref, track, date, done: !done);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(habitBoardProvider);
    final board = async.value;
    final track = board?.byId(widget.habitId);
    return Scaffold(
      appBar: AppBar(
        // Long names ("Wake at a steady time") shrink to fit instead of cutting off.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(track?.spec.name ?? 'Habit', maxLines: 1),
        ),
      ),
      body: switch (async) {
        AsyncError() when board == null => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(habitBoardProvider),
            child: const Text('Could not load the habit. Try again'),
          ),
        ),
        _ when board == null => const Center(child: CircularProgressIndicator()),
        _ when track == null => const Center(child: Text('This habit was removed.')),
        _ => _content(context, board, track),
      },
    );
  }

  Widget _content(BuildContext context, HabitBoard board, HabitTrack track) {
    final today = board.today;
    final first = DateTime(track.days.first.date.year, track.days.first.date.month);
    final last = DateTime(today.year, today.month);
    var month = _month ?? last;
    if (month.isBefore(first)) month = first;
    if (month.isAfter(last)) month = last;
    final theme = Theme.of(context);
    final palette = HabitPalette.of(context, track.spec.family);
    final picked = _picked ?? today;

    Widget stat(String value, String label, {Color? color}) => Expanded(
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: AppType.number(30, color: color ?? theme.colorScheme.onSurface)),
            const SizedBox(height: 3),
            Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );

    return ListView(
      padding: AppSpace.page,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    stat('${track.streak}', 'day chain', color: palette.fill),
                    const SizedBox(width: AppSpace.s),
                    stat('${track.best}', 'best chain'),
                    const SizedBox(width: AppSpace.s),
                    stat('${(track.strength * 100).round()}%', 'habit strength'),
                  ],
                ),
                const SizedBox(height: AppSpace.l),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          DateFormat('MMMM y').format(month).toUpperCase(),
                          style: AppType.label(size: 14, color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Previous month',
                      onPressed: month.isAfter(first)
                          ? () => setState(() => _month = DateTime(month.year, month.month - 1))
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Next month',
                      onPressed: month.isBefore(last)
                          ? () => setState(() => _month = DateTime(month.year, month.month + 1))
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                _MonthGrid(
                  key: ValueKey(month),
                  month: month,
                  track: track,
                  today: today,
                  picked: picked,
                  popped: _popped,
                  onTap: (date) => _tap(track, date, today),
                ),
                const SizedBox(height: AppSpace.m),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Text(_describe(track, picked, today), style: theme.textTheme.bodyMedium),
                ),
                const SizedBox(height: AppSpace.s),
                Wrap(
                  spacing: AppSpace.m,
                  runSpacing: AppSpace.xs,
                  children: [
                    _Key(color: palette.fill, label: 'done'),
                    _Key(color: HabitPalette.freeze(context), label: 'freeze'),
                    if (track.spec.source == HabitSource.bracelet)
                      _Key(color: palette.tint, label: 'part of the goal', partial: true),
                    Text(
                      track.spec.source == HabitSource.tap
                          ? 'Tap today or the 2 days before to change them.'
                          : 'Filled in from your bracelet.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.xl),
                _Plan(key: ValueKey(track.habit.id), habit: track.habit),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String _describe(HabitTrack track, DateTime date, DateTime today) {
  final day = track.on(date);
  final name = DateFormat('EEE d MMM').format(date);
  final tap = track.spec.source == HabitSource.tap;
  final measured = day?.detail == null ? '' : ' ${day!.detail}.';
  return switch (day?.status) {
    null when date.isAfter(today) => '$name: still to come.',
    null => '$name: before you started this habit.',
    HabitDayStatus.done => '$name: done.$measured',
    HabitDayStatus.freeze => '$name: missed, and the week\'s freeze kept the chain.$measured',
    HabitDayStatus.missed => '$name: missed. The chain started again after this.$measured'
        '${tap && canEditTap(track, date, today) ? ' Tap the day if you forgot to log it.' : ''}',
    HabitDayStatus.rest => '$name: a rest day. The week\'s target still held.$measured',
    HabitDayStatus.noData => '$name: nothing from your bracelet, so it doesn\'t count either way.',
    HabitDayStatus.open => tap
        ? '$name: not done yet. Tap the day to mark it.'
        : '$name: not reached yet.$measured',
    _ => name,
  };
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.label, this.partial = false});
  final Color color;
  final String label;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: partial ? theme.colorScheme.surface : color,
            border: partial ? Border(bottom: BorderSide(color: color, width: 5)) : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

/// A month, Monday first. Days in a row of links join into one bar, so a
/// chain reads as a chain. Cells pop in one after another.
class _MonthGrid extends StatefulWidget {
  const _MonthGrid({
    super.key,
    required this.month,
    required this.track,
    required this.today,
    required this.picked,
    required this.popped,
    required this.onTap,
  });
  final DateTime month, today, picked;
  final DateTime? popped;
  final HabitTrack track;
  final ValueChanged<DateTime> onTap;

  @override
  State<_MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<_MonthGrid> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
    } else if (!_in.isAnimating && !_in.isCompleted) {
      _in.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final month = widget.month;
    final lead = month.weekday - 1;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final rows = ((lead + days) / 7).ceil();
    bool links(DateTime date) =>
        date.month == month.month && (widget.track.on(date)?.status.links ?? false);

    return Column(
      children: [
        Row(
          children: [
            for (final d in const ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'])
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    d,
                    textAlign: TextAlign.center,
                    style: AppType.label(size: 12, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        AnimatedBuilder(
          animation: _in,
          builder: (context, _) => Column(
            children: [
              for (var r = 0; r < rows; r++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      for (var c = 0; c < 7; c++)
                        Expanded(child: _cell(context, r * 7 + c - lead + 1, c, days, links)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(BuildContext context, int n, int column, int days, bool Function(DateTime) links) {
    if (n < 1 || n > days) return const SizedBox(height: 42);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = HabitPalette.of(context, widget.track.spec.family);
    final date = DateTime.utc(widget.month.year, widget.month.month, n);
    final day = widget.track.on(date);
    final status = day?.status;
    final isToday = date == widget.today;
    final joinLeft = column > 0 && links(date) && links(DateTime.utc(date.year, date.month, n - 1));
    final joinRight = column < 6 && links(date) && links(DateTime.utc(date.year, date.month, n + 1));

    var background = scheme.surface;
    var foreground = scheme.onSurface;
    var fill = 0.0;
    Border? border;
    switch (status) {
      case HabitDayStatus.done:
        background = palette.fill;
        foreground = palette.onFill;
      case HabitDayStatus.freeze:
        background = HabitPalette.freeze(context);
      case HabitDayStatus.missed || HabitDayStatus.open:
        fill = (day?.progress ?? 0).clamp(0.0, 1.0);
        if (status == HabitDayStatus.missed) {
          foreground = scheme.onSurfaceVariant;
          border = Border.all(color: scheme.error.withValues(alpha: 0.55), width: 1.5);
        }
      case HabitDayStatus.rest || HabitDayStatus.noData:
        background = scheme.surfaceContainer;
        foreground = scheme.onSurfaceVariant;
      default:
        background = Colors.transparent;
        foreground = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    }
    const r = Radius.circular(12);
    final appear = ((_in.value * 900 - (n + widget.month.weekday) * 12) / 450).clamp(0.0, 1.0);
    final popped = widget.popped == date;
    final label = '${DateFormat('EEEE d MMMM').format(date)}: ${switch (status) {
      HabitDayStatus.done => 'done',
      HabitDayStatus.freeze => 'streak freeze',
      HabitDayStatus.missed => 'missed',
      HabitDayStatus.rest => 'rest day',
      HabitDayStatus.noData => 'no data',
      HabitDayStatus.open => 'not done yet',
      _ => date.isAfter(widget.today) ? 'upcoming' : 'before you started',
    }}';

    return Semantics(
      button: true,
      selected: widget.picked == date,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onTap(date),
        child: Opacity(
          opacity: appear,
          child: Transform.scale(
            scale: 0.5 + 0.5 * Curves.easeOutBack.transform(appear),
            child: TweenAnimationBuilder<double>(
              key: ValueKey('${date.day}-$popped-${status?.name}'),
              tween: Tween(begin: popped ? 1.3 : 1, end: 1),
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 450),
              curve: Curves.elasticOut,
              builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
              child: Container(
                height: 42,
                margin: EdgeInsets.only(left: joinLeft ? 0 : 3, right: joinRight ? 0 : 3),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.horizontal(
                    left: joinLeft ? Radius.zero : r,
                    right: joinRight ? Radius.zero : r,
                  ),
                  border: isToday ? Border.all(color: scheme.onSurface, width: 2.5) : border,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (fill > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 42 * fill,
                        child: ColoredBox(color: palette.tint),
                      ),
                    Text('$n', style: AppType.mono(size: 13, weight: FontWeight.w700, color: foreground)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Days a week, "After I…, I'll…", and removing the habit.
class _Plan extends ConsumerStatefulWidget {
  const _Plan({super.key, required this.habit});
  final Habit habit;

  @override
  ConsumerState<_Plan> createState() => _PlanState();
}

class _PlanState extends ConsumerState<_Plan> {
  late final _cue = TextEditingController(text: widget.habit.cue);
  late final _action = TextEditingController(text: widget.habit.action);

  @override
  void dispose() {
    _cue.dispose();
    _action.dispose();
    super.dispose();
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${widget.habit.spec.name}?'),
        content: const Text('Its chain and history go too. You can add it again later, starting from zero.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final router = GoRouter.of(context);
    if (await removeHabit(context, ref, widget.habit)) router.go('/play/habits');
  }

  Future<void> _save() async {
    final saved = await updateHabit(
      context,
      ref,
      Habit(
        id: widget.habit.id,
        key: widget.habit.key,
        startedOn: widget.habit.startedOn,
        daysPerWeek: widget.habit.daysPerWeek,
        cue: _cue.text,
        action: _action.text,
      ),
    );
    if (saved && mounted) {
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan saved.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final habit = widget.habit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Make it stick'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Days that keep the chain', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpace.s),
              Wrap(
                spacing: AppSpace.s,
                runSpacing: AppSpace.s,
                children: [
                  for (final n in const [7, 6, 5, 4, 3])
                    ChoiceChip(
                      label: Text(n == 7 ? 'Every day' : '$n a week'),
                      selected: habit.daysPerWeek == n,
                      onSelected: (_) => updateHabit(context, ref, habit.copyWith(daysPerWeek: n)),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.s),
              Text(
                habit.daysPerWeek == 7
                    ? 'Every day counts. A freeze still covers one missed day a week.'
                    : 'Any ${habit.daysPerWeek} days a week keep the chain, so a late night out doesn\'t break it.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpace.l),
              Text('Tie it to something you already do', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpace.s),
              TextField(
                controller: _cue,
                maxLength: 60,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'After I…', hintText: 'brush my teeth'),
              ),
              TextField(
                controller: _action,
                maxLength: 60,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'I\'ll…', hintText: 'put my phone on the charger'),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(onPressed: _save, child: const Text('Save plan')),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.l),
        Text(
          'Started ${DateFormat('d MMMM y').format(habit.startedOn)}. '
          '${habit.spec.source == HabitSource.bracelet ? 'Your bracelet ticks it off.' : 'You tick it off once a day.'}',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpace.s),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            onPressed: _remove,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remove habit'),
          ),
        ),
      ],
    );
  }
}
