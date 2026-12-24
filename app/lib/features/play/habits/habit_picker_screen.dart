import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/habit_repository.dart';
import '../domain/habits.dart';
import 'habit_actions.dart';
import 'habit_style.dart';

/// The catalogue: bracelet habits first, then one-tap ones. Up to [maxHabits]
/// in all, counting the ones already added.
class HabitPickerScreen extends ConsumerStatefulWidget {
  const HabitPickerScreen({super.key});

  @override
  ConsumerState<HabitPickerScreen> createState() => _HabitPickerScreenState();
}

class _HabitPickerScreenState extends ConsumerState<HabitPickerScreen> {
  final _picked = <HabitKey>{};
  bool _saving = false;

  Future<void> _start() async {
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    final ok = await addHabits(context, ref, [
      for (final spec in habitCatalog)
        if (_picked.contains(spec.key)) (key: spec.key, daysPerWeek: spec.defaultDaysPerWeek),
    ]);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) router.go('/play/habits');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final board = ref.watch(habitBoardProvider).value;
    final added = board?.keys ?? const <HabitKey>{};
    final room = maxHabits - added.length;
    final total = added.length + _picked.length;

    Widget group(String title, HabitSource source) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
          child: Column(
            children: [
              for (final spec in habitCatalog.where((s) => s.source == source))
                _Option(
                  spec: spec,
                  added: added.contains(spec.key),
                  picked: _picked.contains(spec.key),
                  enabled: _picked.contains(spec.key) || _picked.length < room,
                  onChanged: (on) => setState(() => on ? _picked.add(spec.key) : _picked.remove(spec.key)),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.l),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Pick habits')),
      body: ListView(
        padding: AppSpace.page,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '$total OF $maxHabits PICKED',
                    style: AppType.label(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    added.isEmpty
                        ? 'Start with one to three. Bracelet habits tick themselves off, so you only tap the rest.'
                        : 'Bracelet habits tick themselves off, so you only tap the rest.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: AppSpace.m),
                  group('Checked by your bracelet', HabitSource.bracelet),
                  group('One tap a day', HabitSource.tap),
                  Text(
                    'You can set the days a week and tie each habit to something you already do '
                    'once it\'s added.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: ChainColors.panel,
            foregroundColor: ChainColors.volt,
            textStyle: AppType.label(size: 17),
          ),
          onPressed: _picked.isEmpty || _saving ? null : _start,
          child: Text(switch (_picked.length) {
            0 => 'PICK A HABIT',
            1 => 'START 1 HABIT',
            final n => 'START $n HABITS',
          }),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.spec,
    required this.added,
    required this.picked,
    required this.enabled,
    required this.onChanged,
  });
  final HabitSpec spec;
  final bool added, picked, enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = HabitPalette.of(context, spec.family);
    return CheckboxListTile(
      value: added || picked,
      onChanged: added || !enabled ? null : (on) => onChanged(on ?? false),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
      secondary: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: palette.tint, borderRadius: BorderRadius.circular(12)),
        child: Icon(spec.icon, size: 20, color: palette.fill),
      ),
      title: Text(spec.name, style: theme.textTheme.titleSmall),
      subtitle: Text(
        added
            ? 'Added'
            : spec.defaultDaysPerWeek == 7
            ? spec.why
            : '${spec.why}, ${spec.defaultDaysPerWeek} days a week',
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
