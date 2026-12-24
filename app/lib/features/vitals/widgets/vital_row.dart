import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_value.dart';
import '../../../data/daily_metrics.dart';
import '../../today/domain/cardio_fitness.dart';
import '../../today/domain/usual.dart';
import '../../trends/domain/trends.dart';

/// A card of rows with a line between them.
class VitalCard extends StatelessWidget {
  const VitalCard({super.key, required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: Column(children: [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0)
          Divider(height: 1, indent: AppSpace.l, endIndent: AppSpace.l,
            color: Theme.of(context).colorScheme.outlineVariant),
        rows[i],
      ],
    ]),
  );
}

class VitalRow extends StatelessWidget {
  const VitalRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
  });
  final String title, subtitle;

  /// Such as "61 bpm", or null when there is nothing to show.
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.l, AppSpace.m, 10, AppSpace.m),
        child: Row(children: [
          Expanded(flex: 3, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(
                color: muted, fontSize: 13)),
            ],
          )),
          const SizedBox(width: AppSpace.s),
          Expanded(flex: 2, child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: BigValue(value ?? '—', size: 30),
            ),
          )),
          const SizedBox(width: AppSpace.xs),
          Icon(Icons.chevron_right, size: 20, color: muted),
        ]),
      ),
    );
  }
}

/// The row of a daily metric for [today], opening its history.
class DailyVitalRow extends StatelessWidget {
  const DailyVitalRow({
    super.key,
    required this.metric,
    required this.rows,
    required this.today,
  });
  final TrendMetric metric;
  final List<DailyMetrics> rows;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final (value, subtitle) = describeVital(metric, rows, today);
    return VitalRow(
      key: Key('vital-${metric.name}'),
      title: metric.label,
      subtitle: subtitle,
      value: value,
      onTap: () => context.go('/today/vitals/${metric.name}'),
    );
  }
}

/// The value and status line of [metric] on [today]. Nothing is filled in from
/// earlier days, except cardio fitness: it changes slowly and shows its date.
(String?, String) describeVital(
  TrendMetric metric, List<DailyMetrics> rows, DateTime today,
) {
  const nothingYet = 'Nothing from your Fitbit yet';
  if (metric == TrendMetric.cardioFitness) {
    final fitness = latestCardioFitness(rows, today);
    if (fitness == null) return (null, nothingYet);
    final days = civilDate(today).difference(civilDate(fitness.date)).inDays;
    return (
      metric.valueLabel(fitness.value),
      'Latest score · '
          '${days == 0 ? 'today' : days == 1 ? 'yesterday' : '$days days ago'}',
    );
  }
  final usual = metric.comparison(rows, today);
  final value = usual.today;
  if (value == null) {
    return (null, rows.any((row) => metric.read(row) != null)
        ? 'No reading for today yet' : nothingYet);
  }
  final number = NumberFormat.decimalPattern('en');
  final range = usual.low == null
      ? '' : '${number.format(usual.low!.round())}–${number.format(usual.high!.round())}';
  // A range of hours and minutes is too long for this line.
  final suffix = metric == TrendMetric.sleep ? '' : ' ($range)';
  final text = switch (metric) {
    // These add up during the day, so a low number is not "below usual" yet.
    TrendMetric.calories => 'So far today',
    // Its range differs by fractions of a percent; the history shows it.
    TrendMetric.spo2 => switch (usual.status) {
      UsualStatus.steady => 'In your usual range',
      UsualStatus.changed =>
        '${usual.delta! > 0 ? 'Above' : 'Below'} your usual range',
      _ => 'Last night',
    },
    TrendMetric.steps || TrendMetric.activeZone || TrendMetric.active => switch (usual.status) {
      UsualStatus.steady => 'In your usual range',
      UsualStatus.changed when usual.delta! > 0 => 'Above your usual range ($range)',
      UsualStatus.changed => 'So far today · usually $range',
      _ => 'So far today',
    },
    _ => switch (usual.status) {
      UsualStatus.steady => 'In your usual range$suffix',
      UsualStatus.changed =>
        '${usual.delta! > 0 ? 'Above' : 'Below'} your usual range$suffix',
      _ => 'Learning your usual range (${usual.sampleDays} of 7 days)',
    },
  };
  return (metric.valueLabel(value), text);
}
