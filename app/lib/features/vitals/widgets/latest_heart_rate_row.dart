import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../data/heart_rate_repository.dart';
import 'time_ago.dart';

/// Bottom row of Today's Heart card: the latest reading, opening Heart rate.
class LatestHeartRateRow extends ConsumerWidget {
  const LatestHeartRateRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final heart = ref.watch(heartRateProvider);
    final latest = heart.value?.latest;
    return Container(
      margin: const EdgeInsets.only(top: AppSpace.m),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: InkWell(
        key: const Key('latest-heart-rate'),
        onTap: () => context.go('/today/vitals/heart-rate'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Expanded(child: EveryMinute(builder: (_, now) => Text.rich(
              TextSpan(children: latest == null
                  ? [
                      const TextSpan(text: "Today's heart rate",
                        style: TextStyle(fontWeight: FontWeight.w600)),
                      if (heart.isLoading)
                        TextSpan(text: ' · Loading…', style: TextStyle(color: muted)),
                    ]
                  : [
                      TextSpan(text: 'Latest ${latest.bpm} bpm',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: ' · ${timeAgo(latest.at, now)}',
                        style: TextStyle(color: muted)),
                    ]),
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
            ))),
            Icon(Icons.chevron_right, size: 20, color: muted),
          ]),
        ),
      ),
    );
  }
}
