import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme.dart';
import '../../../data/heart_rate_repository.dart';

/// The day's ten-minute averages from midnight to midnight. Hours without
/// readings stay empty instead of being joined by a line.
class HeartRateChart extends StatelessWidget {
  const HeartRateChart({super.key, required this.day});
  final HeartRateDay day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = MetricColors.of(context).heart;
    // Each average is drawn at the middle of its ten minutes.
    double x(HeartRatePoint point) => point.at.difference(day.dayStart).inSeconds / 60 + 5;
    final runs = day.runs;
    final values = day.points.map((point) => point.bpm);
    final minY = math.min(40, values.reduce(math.min) ~/ 20 * 20).toDouble();
    final maxY = math.max(160, (values.reduce(math.max) / 20).ceil() * 20).toDouble();
    final length = day.dayEnd.difference(day.dayStart).inMinutes.toDouble();
    final small = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final last = day.points.last;
    String time(HeartRatePoint point) => DateFormat('HH:mm').format(point.at.toLocal());
    return Semantics(
      key: const Key('heart-rate-chart'),
      label: 'Heart rate today in 10-minute averages, from ${time(day.points.first)} to '
          '${time(last)}. Lowest ${day.low}, average ${day.average}, highest ${day.high} bpm.',
      child: ExcludeSemantics(child: SizedBox(
        height: 200,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: length,
            minY: minY,
            maxY: maxY,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: 40,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: scheme.outlineVariant, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 32,
                interval: 40,
                getTitlesWidget: (value, _) => value % 40 == 0
                    ? Text('${value.round()}', style: small) : const SizedBox.shrink(),
              )),
              bottomTitles: AxisTitles(sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: 360,
                getTitlesWidget: (value, meta) => value % 360 == 0
                    ? SideTitleWidget(
                        meta: meta,
                        fitInside: SideTitleFitInsideData.fromTitleMeta(
                          meta, distanceFromEdge: 0),
                        child: Text('${(value ~/ 60).toString().padLeft(2, '0')}:00',
                          style: small),
                      )
                    : const SizedBox.shrink(),
              )),
            ),
            lineBarsData: [
              for (final run in runs)
                LineChartBarData(
                  spots: [for (final point in run) FlSpot(x(point), point.bpm.toDouble())],
                  color: color,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  isStrokeJoinRound: true,
                  dotData: FlDotData(
                    // The newest average, and readings with a gap on both sides.
                    checkToShowDot: (spot, _) => spot.x == x(last) || run.length == 1,
                    getDotPainter: (spot, _, _, _) => spot.x == x(last)
                        ? FlDotCirclePainter(radius: 6, color: AppColors.volt,
                            strokeWidth: 2, strokeColor: AppColors.ink)
                        : FlDotCirclePainter(radius: 2, color: color, strokeWidth: 0),
                  ),
                ),
            ],
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => scheme.inverseSurface,
                getTooltipItems: (spots) => [
                  for (final spot in spots)
                    LineTooltipItem(
                      '${time(runs[spot.barIndex][spot.spotIndex])} · ${spot.y.round()} bpm',
                      TextStyle(color: scheme.onInverseSurface),
                    ),
                ],
              ),
            ),
          ),
          duration: Duration.zero,
        ),
      )),
    );
  }
}
