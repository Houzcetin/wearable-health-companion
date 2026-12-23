import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/big_value.dart';
import '../../core/widgets/connect_prompt.dart';
import '../../data/auth_repository.dart';
import '../../data/daily_metrics.dart';
import '../../data/heart_rate_repository.dart';
import '../../data/providers.dart';
import '../trends/domain/trends.dart';
import 'widgets/heart_rate_chart.dart';
import 'widgets/time_ago.dart';
import 'widgets/vital_row.dart';

/// A reading older than this is called the last one, with a hint to sync.
const staleAfter = Duration(hours: 1);

/// Today's heart rate: the newest reading and the day's ten-minute averages.
class HeartRateScreen extends ConsumerStatefulWidget {
  const HeartRateScreen({super.key});
  @override
  ConsumerState<HeartRateScreen> createState() => _HeartRateScreenState();
}

class _HeartRateScreenState extends ConsumerState<HeartRateScreen> {
  @override
  void initState() {
    super.initState();
    // Today may have read it a while ago.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final heart = ref.read(heartRateProvider);
      if (heart.isLoading) return;
      final fetchedAt = heart.value?.fetchedAt;
      if (heart.hasError ||
          (fetchedAt != null &&
              ref.read(nowProvider)().difference(fetchedAt) > const Duration(minutes: 1))) {
        _refresh();
      }
    });
  }

  void _refresh() => ref.invalidate(heartRateFetchProvider);

  @override
  Widget build(BuildContext context) {
    final heart = ref.watch(heartRateProvider);
    final connection = ref.watch(connectionProvider);
    final connected = connection.value?.isActive == true;
    // Without this, a failed refresh would silently keep the old reading.
    ref.listen(heartRateProvider, (_, next) {
      if (next.hasError && !next.isLoading && next.value != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_message(next.error))));
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('Heart rate'),
        actions: [
          if (connected)
            IconButton(
              tooltip: 'Refresh',
              onPressed: heart.isLoading ? null : _refresh,
              icon: heart.isLoading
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
            children: connection.isLoading && !connection.hasValue
                ? _loading
                : !connected
                ? [ConnectPrompt(status: connection.value?.status)]
                : _content(heart),
          ),
        ))],
      ),
    );
  }

  static const _loading = [
    Padding(
      padding: EdgeInsets.all(AppSpace.xxl),
      child: Center(child: CircularProgressIndicator()),
    ),
    Text('Reading your heart rate…', textAlign: TextAlign.center),
  ];

  String _message(Object? error) => error is UserFacingException
      ? error.message : heartRateErrorMessage(0, null);

  List<Widget> _content(AsyncValue<HeartRateDay?> heart) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final day = heart.value;
    if (day == null && heart.isLoading) return _loading;
    final daily = ref.watch(todayDataProvider).value;
    return [
      if (daily?.rows.any((row) => row.isDemo) == true) ...[
        const DemoDataChip(),
        const SizedBox(height: AppSpace.s),
      ],
      if (day == null && heart.hasError) ...[
        Text(_message(heart.error)),
        const SizedBox(height: AppSpace.m),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(onPressed: _refresh, child: const Text('Retry')),
        ),
      ] else ...[
        _LatestCard(latest: day?.latest),
        if (day != null && day.points.isNotEmpty) ...[
          const SizedBox(height: AppSpace.m),
          _DayCard(day: day),
        ],
      ],
      if (daily != null) ...[
        const SizedBox(height: AppSpace.m),
        VitalCard(rows: [
          for (final metric in const [TrendMetric.heart, TrendMetric.hrv])
            DailyVitalRow(metric: metric, rows: daily.rows, today: civilDate(daily.today)),
        ]),
      ],
      const SizedBox(height: AppSpace.m),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Read from Google Health on request. Not saved by Nazir. For wellness '
          'only, not a medical reading.',
          style: theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 13),
        ),
      ),
    ];
  }
}

class _LatestCard extends StatelessWidget {
  const _LatestCard({required this.latest});
  final HeartRatePoint? latest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final latest = this.latest;
    return EveryMinute(builder: (context, now) {
      final stale = latest == null || now.difference(latest.at) > staleAfter;
      return AppCard(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(stale ? 'LAST READING' : 'LATEST READING', style: AppType.label(color: muted)),
          const SizedBox(height: AppSpace.xs),
          BigValue(latest == null ? '—' : '${latest.bpm} bpm', size: 72),
          const SizedBox(height: AppSpace.xs),
          Text(
            latest == null
                ? 'No readings today or yesterday'
                : '${timeAgo(latest.at, now)} · ${clockTime(latest.at, now)}',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted, fontSize: 15),
          ),
          if (stale) ...[
            const SizedBox(height: AppSpace.m),
            Container(
              padding: const EdgeInsets.all(AppSpace.m),
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outline),
                borderRadius: BorderRadius.circular(AppRadius.inset),
              ),
              child: const Text(
                'Open the Google Health app to sync your Fitbit, then refresh here.'),
            ),
          ],
        ],
      ));
    });
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day});
  final HeartRateDay day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget stat(String label, int? value) => Expanded(child: MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BigValue(value == null ? '—' : '$value', size: 30),
          Text(label, style: theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 13)),
        ],
      ),
    ));
    return AppCard(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Text('Today', style: theme.textTheme.titleMedium),
          const SizedBox(width: AppSpace.s),
          Expanded(child: Text('10-minute averages', textAlign: TextAlign.right,
            style: theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 13))),
        ]),
        const SizedBox(height: AppSpace.l),
        HeartRateChart(day: day),
        const SizedBox(height: AppSpace.m),
        Divider(height: 1, color: theme.colorScheme.outlineVariant),
        const SizedBox(height: AppSpace.m),
        Row(children: [
          stat('Lowest', day.low),
          stat('Average', day.average),
          stat('Highest', day.high),
        ]),
      ],
    ));
  }
}
