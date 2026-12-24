import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/connect_prompt.dart';
import '../../data/auth_repository.dart';
import '../../data/daily_metrics.dart';
import '../../data/device_repository.dart';
import '../../data/heart_rate_repository.dart';
import '../../data/providers.dart';
import '../trends/domain/trends.dart';
import 'widgets/time_ago.dart';
import 'widgets/vital_row.dart';

/// Everything synced from Google Health in one list. Rows open their history.
class VitalsScreen extends ConsumerStatefulWidget {
  const VitalsScreen({super.key});
  @override
  ConsumerState<VitalsScreen> createState() => _VitalsScreenState();
}

class _VitalsScreenState extends ConsumerState<VitalsScreen> {
  bool _refreshing = false;

  /// Syncs the daily values, then reads everything again.
  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    String? problem;
    try {
      final result = await ref.read(healthRepositoryProvider).requestSync();
      if (result.failed > 0) problem = 'Some data could not sync. Please try again.';
    } on UserFacingException catch (error) {
      problem = error.message;
    } catch (_) {
      problem = 'Could not sync. Check your connection and try again.';
    }
    if (!mounted) return;
    ref.invalidate(todayDateProvider);
    ref.invalidate(connectionProvider);
    ref.invalidate(heartRateFetchProvider);
    try {
      await ref.read(todayDataProvider.future);
    } catch (_) {
      // The screen shows the error with a retry.
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(todayDataProvider);
    final connected = data.value?.connection?.isActive == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vitals'),
        actions: [
          if (connected)
            IconButton(
              tooltip: 'Refresh',
              onPressed: _refreshing ? null : _refresh,
              icon: _refreshing
                  ? const SizedBox(width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.sync),
            ),
          const SizedBox(width: AppSpace.s),
        ],
      ),
      body: ListView(
        padding: AppSpace.page,
        children: [Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: data.when(
              // Keep the list in place while it refreshes.
              skipLoadingOnReload: true,
              data: _content,
              loading: () => const [Padding(
                padding: EdgeInsets.all(AppSpace.xxl),
                child: Center(child: CircularProgressIndicator()),
              )],
              error: (_, _) => [
                const Text('Could not load your vitals. Please try again.'),
                const SizedBox(height: AppSpace.m),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () => ref.invalidate(todayDataProvider),
                    child: const Text('Retry'),
                  ),
                ),
              ],
            ),
          ),
        ))],
      ),
    );
  }

  List<Widget> _content(TodayData data) {
    final demo = data.rows.any((row) => row.isDemo);
    final connected = data.connection?.isActive == true;
    if (!connected && !demo) return [ConnectPrompt(status: data.connection?.status)];
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final today = civilDate(data.today);
    // The tracker's own sync is what limits how recent the values are.
    final synced = ref.watch(pairedDeviceProvider).value?.lastSyncTime ??
        data.connection?.lastSyncedAt;
    VitalCard card(List<TrendMetric> metrics, {Widget? first}) => VitalCard(rows: [
      ?first,
      for (final metric in metrics)
        DailyVitalRow(metric: metric, rows: data.rows, today: today),
    ]);
    return [
      if (demo) ...[const DemoDataChip(), const SizedBox(height: AppSpace.s)],
      if (connected && synced != null)
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: AppSpace.s),
          child: EveryMinute(builder: (_, now) {
            final ago = timeAgo(synced, now);
            return Text('Last synced ${ago == 'Just now' ? 'just now' : ago}',
              style: theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 13));
          }),
        ),
      const SectionHeader('Heart'),
      card(
        const [TrendMetric.heart, TrendMetric.hrv, TrendMetric.spo2, TrendMetric.cardioFitness],
        first: connected ? const _HeartRateRow() : null,
      ),
      const SizedBox(height: AppSpace.m),
      const SectionHeader('Activity'),
      card(const [
        TrendMetric.steps, TrendMetric.activeZone, TrendMetric.active, TrendMetric.calories,
      ]),
      const SizedBox(height: AppSpace.m),
      const SectionHeader('Sleep'),
      card(const [TrendMetric.sleep]),
    ];
  }
}

class _HeartRateRow extends ConsumerWidget {
  const _HeartRateRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heart = ref.watch(heartRateProvider);
    final latest = heart.value?.latest;
    return EveryMinute(builder: (context, now) => VitalRow(
      key: const Key('vital-heart-rate'),
      title: 'Heart rate',
      subtitle: latest != null
          ? 'Latest · ${timeAgo(latest.at, now)}'
          : heart.isLoading
          ? 'Loading…'
          : heart.hasError
          ? 'Could not read it. Tap to try again.'
          : 'No readings today or yesterday',
      value: latest == null ? null : '${latest.bpm} bpm',
      onTap: () => context.go('/today/vitals/heart-rate'),
    ));
  }
}
