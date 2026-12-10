import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../domain/cardio_fitness.dart';

/// Under the Cardio fitness card: six steps from Very poor to Superior with
/// the reading's class filled in, what it means for the person's age and sex,
/// and the score that reaches the next class.
class FitnessScale extends StatelessWidget {
  const FitnessScale({
    super.key,
    required this.fitnessClass,
    required this.color,
  });
  final FitnessClass fitnessClass;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final cls = fitnessClass;
    final summary = '${cls.label} for ${cls.group}';
    final next = cls.nextAt == null
        ? 'The top class for your age and sex'
        : '${cls.nextLabel} from ${_score(cls.nextAt!)} ml/kg/min';
    return Semantics(
      container: true,
      label: '$summary, ${cls.index + 1} of ${fitnessClasses.length}. $next',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpace.m),
          Row(
            children: [
              for (var i = 0; i < fitnessClasses.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: Container(
                    key: i == cls.index
                        ? const Key('fitness-scale-current')
                        : null,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == cls.index
                          ? color
                          : color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(fitnessClasses.first, style: _small(theme, muted)),
              const Spacer(),
              Text(fitnessClasses.last, style: _small(theme, muted)),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            summary,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(next, style: _small(theme, muted)?.copyWith(fontSize: 13)),
        ],
      ),
    );
  }

  static TextStyle? _small(ThemeData theme, Color muted) =>
      theme.textTheme.bodySmall?.copyWith(color: muted, fontSize: 11);

  static String _score(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
}
