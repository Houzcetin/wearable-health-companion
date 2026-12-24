import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../domain/game.dart';
import 'ozzie_provider.dart';
import 'ozzie_view.dart';

/// Ozzie in Settings: a way to his look, and the switch for his tips. Nothing
/// until his data has loaded.
class OzzieSettingsSection extends ConsumerWidget {
  const OzzieSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final game = ref.watch(ozzieProvider);
    if (game == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Your buddy'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              ListTile(
                key: const Key('settings-ozzie'),
                leading: OzzieView(
                  mood: game.mood, level: game.level, look: game.look, size: 40),
                title: Text(game.name),
                subtitle: Text('Lv ${game.level} · ${gearTitle(game.level)} · Change the look'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/play/ozzie'),
              ),
              const Divider(),
              SwitchListTile(
                key: const Key('settings-ozzie-tips'),
                title: Text('Tips from ${game.name}'),
                subtitle: const Text('On Today, Trends and Coach'),
                value: ref.watch(ozzieTipsProvider) ?? true,
                onChanged: (value) => ref.read(ozzieTipsProvider.notifier).set(value),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
