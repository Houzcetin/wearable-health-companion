import 'package:intl/intl.dart';

import '../../today/domain/readiness.dart';
import '../../trends/domain/trends.dart';
import 'game.dart';

/// What Ozzie says on a tab. Tips are fixed sentences picked by rules: no
/// diagnosis, no medical claims, never guilt.
class OzzieAdvice {
  const OzzieAdvice(this.lines, {this.question});

  /// Sentences that all fit right now. A tab shows the next one each time it opens.
  final List<String> lines;

  /// A question for the coach. Tapping the tip puts it in the question box.
  final String? question;
}

/// Ozzie as this morning's body signals leave him. The worker's mood compares
/// with goals; readiness compares with the user's usual range. Readiness wins,
/// so Ozzie never says "race you" next to a card that says to take it easier.
GameState withReadiness(GameState game, Readiness? readiness) {
  if (readiness == null || readiness.offCount == 0) return game;
  final shortNight = readiness.signals.any(
    (signal) => signal.kind == ReadinessSignalKind.sleep && signal.off,
  );
  if (shortNight) {
    return game.copyWith(
      mood: OzzieMood.sleepy,
      // The worker's reason, when it saw the short night too, is just as true.
      moodReason: game.moodReason == 'short_sleep' ? null : 'less_sleep',
      takeItEasy: true,
    );
  }
  if (readiness.level == ReadinessLevel.easier) {
    return game.copyWith(mood: OzzieMood.sluggish, moodReason: 'strain', takeItEasy: true);
  }
  // Only the resting heart rate or HRV is off: a normal day, but no pushing.
  return game.mood == OzzieMood.energized
      ? game.copyWith(mood: OzzieMood.content, moodReason: 'steady', takeItEasy: true)
      : game.copyWith(takeItEasy: true);
}

/// The hour from which tips are about bedtime, and the hour the day starts.
const _eveningFrom = 21, _morningFrom = 4;

/// Tips for Today and Play, from the mood, the time of day and today's rings.
OzzieAdvice todayAdvice(GameState game, DateTime now) {
  if (now.hour >= _eveningFrom || now.hour < _morningFrom) {
    return OzzieAdvice(_bedtimeLines(game, now));
  }
  if (game.mood == OzzieMood.sleepy) {
    return const OzzieAdvice([
      "Short night. Let's keep it easy today.",
      'Recovery is training too. Early night?',
      'Slow and steady today. Rest counts too.',
    ]);
  }
  if (game.takeItEasy) {
    return OzzieAdvice([
      if (game.mood == OzzieMood.proud) 'Three rings yesterday! Easy pace today counts too.',
      if (game.mood != OzzieMood.proud) "Let's take today slow. An easy walk is plenty.",
      'Steady pace today. No need to push.',
    ]);
  }
  final rings = game.todayRings;
  if (rings != null && rings.closedCount == 3) {
    return const OzzieAdvice([
      'All three rings closed. Podium finish!',
      'Three out of three today. High five!',
    ]);
  }
  if (rings != null && rings.sleepClosed && rings.moveClosed) {
    return const OzzieAdvice([
      'Sleep and Move are closed. Only bedtime is left.',
      'Two rings down already. What a day!',
    ]);
  }
  if (rings != null && now.hour >= 12 && (rings.move ?? 0) >= 0.5 && rings.stepsLeft > 0) {
    final steps = NumberFormat.decimalPattern('en').format(rings.stepsLeft);
    return OzzieAdvice([
      'About $steps steps to close Move. Walk with me?',
      'Move is over halfway. One more walk?',
    ]);
  }
  final streak = game.streak >= 3 ? '${game.streak}-day streak. Nice rhythm!' : null;
  return OzzieAdvice([
    ...switch (game.mood) {
      OzzieMood.energized => const [
        'Fresh legs today. Race you!',
        'You slept well and moved well. Shall we go again?',
      ],
      OzzieMood.proud => const [
        'Three rings yesterday! Shall we do it again?',
        'Still smiling about yesterday. Podium finish!',
      ],
      OzzieMood.sluggish => const [
        'Legs feel heavy. Ten-minute walk with me?',
        'Quiet days happen. A short walk is a good start.',
      ],
      OzzieMood.content || OzzieMood.sleepy => game.moodReason == 'no_data'
          ? const ['Wear your watch tonight, then I can tell you more.']
          : const [
              'Easy pace today. That counts too.',
              'A walk outside today? I am in.',
            ],
    },
    ?streak,
  ]);
}

List<String> _bedtimeLines(GameState game, DateTime now) {
  const late = ['It is getting late. Sleep well!', 'Lights out soon? Rest is training too.'];
  final rings = game.todayRings;
  final target = rings?.bedtimeTarget.split(':').map(int.tryParse).toList();
  if (target == null || target.length < 2 || target[0] == null || target[1] == null) return late;
  // Minutes since noon, so a target after midnight is still ahead of 22:00.
  int sinceNoon(int hour, int minute) => ((hour + 12) % 24) * 60 + minute;
  // After midnight today's rings belong to the coming night.
  final ahead = now.hour >= _eveningFrom &&
      sinceNoon(now.hour, now.minute) < sinceNoon(target[0]!, target[1]!);
  return ahead
      ? ['In bed by ${rings!.bedtimeTarget} closes Wind-down.', 'Time to slow down. Early night?']
      : late;
}

/// A comment on the chart in view.
OzzieAdvice trendsAdvice(TrendsData data) {
  final average = data.average;
  if (average == null) return const OzzieAdvice(['Nothing here yet. I will watch this chart with you.']);
  if (data.learning) {
    return const OzzieAdvice(['A few more days of data and I can compare with your usual.']);
  }
  final sleep = data.metric == TrendMetric.sleep;
  final period = data.range.sentence.toLowerCase();
  if (data.isOutsideUsual(average)) {
    final above = average > data.usual!;
    return OzzieAdvice([
      switch (data.metric) {
        TrendMetric.sleep => above
            ? 'More sleep than usual $period. Good rest!'
            : 'Less sleep than usual $period. An earlier bedtime could help.',
        TrendMetric.steps => above
            ? 'More steps than usual $period. Strong pace!'
            : 'Fewer steps than usual $period. A short walk together?',
        _ => '${data.metric.label} is ${above ? 'above' : 'below'} your usual $period. '
            'The coach can look closer.',
      },
    ]);
  }
  final outside = data.outsideUsual.length;
  final unit = sleep ? 'night' : 'day';
  if (outside == 0) {
    return OzzieAdvice([
      'No ${unit}s outside your usual range $period. Nice and steady!',
      'Steady $unit after $unit $period. Good rhythm!',
    ]);
  }
  final count = '$outside $unit${outside == 1 ? '' : 's'}';
  return OzzieAdvice([
    '$count outside your usual range $period. '
        '${sleep ? 'Tap a bar to see the night.' : 'Curious? Ask the coach.'}',
  ]);
}

/// A first question for an empty coach chat.
OzzieAdvice coachAdvice(GameState game) => switch (game.mood) {
  OzzieMood.sleepy => const OzzieAdvice(
    ['Short night. Shall we ask what changed?'],
    question: 'How did last night compare with my usual sleep?',
  ),
  OzzieMood.sluggish => game.moodReason == 'strain'
      ? const OzzieAdvice(
          ['Today feels slower than usual. Shall we ask why?'],
          question: readinessQuestion,
        )
      : const OzzieAdvice(
          ['Quiet days lately. Shall we look at your steps?'],
          question: 'How have my steps changed this week?',
        ),
  OzzieMood.proud => const OzzieAdvice(
    ['Big day yesterday. Want to see how it compares?'],
    question: 'How did yesterday compare with my usual?',
  ),
  OzzieMood.energized || OzzieMood.content => const OzzieAdvice(
    ['Not sure where to start? Try this one.'],
    question: 'How was this week compared with my usual?',
  ),
};
