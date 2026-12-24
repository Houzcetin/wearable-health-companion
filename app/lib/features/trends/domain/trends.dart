import 'package:intl/intl.dart';

import '../../../data/daily_metrics.dart';
import '../../../data/health_repository.dart';
import '../../today/domain/usual.dart';

enum TrendRange {
  week(7, 'Week', 'This week'),
  month(30, 'Month', 'This month');
  const TrendRange(this.days, this.label, this.sentence);
  final int days;
  final String label, sentence;
  String get question => this == week
      ? 'Why was this week different from my usual?'
      : 'How did this month compare with the month before?';
}

enum TrendMetric {
  sleep('Sleep'),
  heart('Resting heart rate'),
  steps('Steps'),
  hrv('Heart rate variability'),
  spo2('Blood oxygen'),
  cardioFitness('Cardio fitness'),
  activeZone('Active zone minutes'),
  active('Active minutes'),
  calories('Calories burned');
  const TrendMetric(this.label);
  final String label;

  /// The metrics Trends offers; Vitals opens the others one at a time.
  static const onTrends = [sleep, heart, steps];

  static TrendMetric fromQuery(String? value) => switch (value) {
    'heart' || 'resting_hr' => heart,
    'steps' => steps,
    _ => sleep,
  };
  double? read(DailyMetrics row) => switch (this) {
    sleep => row.sleepMinutes?.toDouble(),
    heart => row.restingHr,
    steps => row.steps?.toDouble(),
    hrv => row.hrvMs,
    spo2 => row.spo2Avg,
    cardioFitness => row.vo2Max,
    activeZone => row.activeZoneMin?.toDouble(),
    active => row.activeMin?.toDouble(),
    calories => row.totalCalories,
  };
  MetricComparison comparison(List<DailyMetrics> rows, DateTime date) {
    final usual = calculateUsual(rows, date);
    return switch (this) {
      sleep => usual.sleep,
      heart => usual.restingHeartRate,
      steps => usual.steps,
      hrv => usual.hrv,
      spo2 || cardioFitness => compareWithUsual(rows, date, read, (_) => 1),
      activeZone || active => compareWithUsual(
        rows, date, read, (usual) => usual * 0.1 < 5 ? 5 : usual * 0.1),
      calories => compareWithUsual(rows, date, read, (usual) => usual * 0.1),
    };
  }
  double chartValue(double value) => this == sleep ? value / 60 : value;

  /// Where the chart's axis starts. Blood oxygen only varies by a few percent,
  /// so its axis starts at 80% (the chart says so).
  double get chartFloor => this == spo2 ? 80 : 0;

  String valueLabel(double value) => switch (this) {
    sleep => '${value.round() ~/ 60} h ${(value.round() % 60).toString().padLeft(2, '0')} min',
    heart => '${_decimal(value)} bpm',
    hrv => '${_decimal(value)} ms',
    spo2 => '${_decimal(value)}%',
    cardioFitness => '${_decimal(value)} ml/kg/min',
    steps => '${_whole(value)} steps',
    activeZone || active => '${_whole(value)} min',
    calories => '${_whole(value)} kcal',
  };
  String differenceLabel(double value) => switch (this) {
    sleep => '${value.abs().round()} min',
    // The unit would not fit next to the value.
    cardioFitness => _decimal(value.abs()),
    _ => valueLabel(value.abs()),
  };

  bool get _hasDecimals => switch (this) {
    heart || hrv || spo2 || cardioFitness => true,
    _ => false,
  };
}

String _decimal(double value) => NumberFormat('0.#', 'en').format(value);
String _whole(double value) => NumberFormat.decimalPattern('en').format(value.round());

class TrendDay {
  const TrendDay(this.date, this.value);
  final DateTime date;
  final double? value;
}

class TrendsData {
  const TrendsData({
    required this.metric,
    required this.range,
    required this.end,
    this.connection,
    this.rows = const [],
  });
  final TrendMetric metric;
  final TrendRange range;
  final DateTime end;
  final HealthConnection? connection;
  /// Includes the chart period and the 28 days before its last date.
  final List<DailyMetrics> rows;
  DateTime get start => civilDate(end).subtract(Duration(days: range.days - 1));
  List<TrendDay> get days {
    final byDate = {for (final row in rows) civilDate(row.date): row};
    return [
      for (var i = 0; i < range.days; i++)
        TrendDay(start.add(Duration(days: i)),
          byDate[start.add(Duration(days: i))] == null ? null :
            metric.read(byDate[start.add(Duration(days: i))]!)),
    ];
  }
  DailyMetrics? rowFor(DateTime date) {
    final key = civilDate(date);
    for (final row in rows) {
      if (civilDate(row.date) == key) return row;
    }
    return null;
  }

  int get missingDays => days.where((day) => day.value == null).length;
  double? get average {
    final values = days.map((day) => day.value).whereType<double>().toList();
    return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
  }
  MetricComparison get _baseline => metric.comparison(rows, end);
  double? get usual => _baseline.usual;

  /// Usual range (10th–90th percentile of the 28 days before [end], never
  /// narrower than usual ± the steady threshold).
  double? get usualLow => _baseline.low;
  double? get usualHigh => _baseline.high;

  /// True when [value] falls outside the usual range.
  bool isOutsideUsual(double value) {
    final low = usualLow, high = usualHigh;
    return low != null && high != null && (value < low || value > high);
  }

  /// Days outside the usual range, largest difference first.
  List<TrendDay> get outsideUsual {
    final baseline = usual;
    if (baseline == null) return const [];
    return days
        .where((day) => day.value != null && isOutsideUsual(day.value!))
        .toList()
      ..sort((a, b) =>
          (b.value! - baseline).abs().compareTo((a.value! - baseline).abs()));
  }
  bool get learning => range.days - missingDays < 7 || usual == null;
  bool get isDemo => rows.any((row) => row.isDemo);
  String get summary {
    final mean = average;
    final subject = switch (metric) {
      TrendMetric.sleep => ' of sleep',
      TrendMetric.heart => ' resting heart rate',
      TrendMetric.steps => '',
      TrendMetric.hrv => ' heart rate variability',
      TrendMetric.spo2 => ' blood oxygen',
      TrendMetric.cardioFitness => ' cardio fitness',
      TrendMetric.activeZone => ' in active zones',
      TrendMetric.active => ' of activity',
      TrendMetric.calories => ' burned',
    };
    var sentence = mean == null
        ? '${range.sentence} has no ${metric.label.toLowerCase()} data yet.'
        : '${range.sentence} you averaged ${metric.valueLabel(mean)}$subject';
    if (mean != null) {
      final baseline = usual;
      if (baseline == null) {
        sentence += '.';
      } else {
        final delta = mean - baseline;
        sentence += delta.abs() < (metric._hasDecimals ? 0.05 : 0.5)
            ? ', in line with typical.'
            : ', ${metric.differenceLabel(delta)} ${delta < 0 ? 'below' : 'above'} typical.';
      }
    }
    if (missingDays > 0) {
      sentence += ' $missingDays ${missingDays == 1 ? 'day' : 'days'} missing.';
    }
    return sentence;
  }
}
