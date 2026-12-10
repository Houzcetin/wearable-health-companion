import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_card.dart';
import '../../../data/profile_repository.dart';
import '../../../data/providers.dart';

/// Optional sex for comparing cardio fitness with norms on Today.
class SexTile extends ConsumerWidget {
  const SexTile({super.key, required this.enabled});
  final bool enabled;

  static const explanation =
      'Only used to compare your cardio fitness (VO2 max) with norms for your '
      'age and sex.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sex = ref.watch(profileProvider).value?.sex;
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        key: const Key('sex-tile'),
        leading: const Icon(Icons.person_outline),
        title: Text(sex == null ? 'Sex' : 'Sex: ${sex.label}'),
        subtitle: const Text(explanation),
        trailing: const Icon(Icons.chevron_right),
        enabled: enabled,
        onTap: enabled ? () => _edit(context, ref, sex) : null,
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Sex? current) async {
    final result = await showDialog<_SexChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sex'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(explanation),
            const SizedBox(height: 12),
            RadioGroup<Sex>(
              groupValue: current,
              onChanged: (sex) => Navigator.of(context).pop(_SexChoice(sex)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final sex in Sex.values)
                    RadioListTile<Sex>(
                      key: Key('sex-${sex.name}'),
                      value: sex,
                      title: Text(sex.label),
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(const _SexChoice(null)),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (result == null || result.sex == current || !context.mounted) return;
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(profileRepositoryProvider).setSex(userId, result.sex);
      ref.invalidate(profileProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(result.sex == null ? 'Sex removed.' : 'Sex saved.'),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save your sex. Please try again.'),
        ),
      );
    }
  }
}

class _SexChoice {
  const _SexChoice(this.sex);
  final Sex? sex;
}
