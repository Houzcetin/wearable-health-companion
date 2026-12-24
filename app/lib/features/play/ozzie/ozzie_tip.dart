import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../data/heart_rate_repository.dart';
import '../domain/game.dart';
import '../domain/ozzie_advice.dart';
import 'ozzie_provider.dart';
import 'ozzie_view.dart';

/// The user's Ozzie with a tip in a speech bubble. Takes no space while his
/// data is missing or tips are turned off in Settings.
class OzzieTip extends ConsumerWidget {
  const OzzieTip({super.key, required this.advice, this.onAsk});
  final OzzieAdvice Function(GameState game, DateTime now) advice;

  /// Called with the advice's question when the tip is tapped.
  final ValueChanged<String>? onAsk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final game = ref.watch(ozzieProvider);
    if (game == null || ref.watch(ozzieTipsProvider) != true) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.l),
      child: _Tip(game: game, advice: advice, now: ref.watch(nowProvider), onAsk: onAsk),
    );
  }
}

/// A small Ozzie without a tip, for an app bar. Hidden like [OzzieTip].
class OzzieAvatar extends ConsumerWidget {
  const OzzieAvatar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final game = ref.watch(ozzieProvider);
    if (game == null || ref.watch(ozzieTipsProvider) != true) return const SizedBox.shrink();
    return OzzieView(
      mood: game.mood,
      level: game.level,
      look: game.look,
      size: 40,
      semanticLabel: '${game.name}, your running buddy, ${game.mood.name}',
    );
  }
}

/// Ozzie hops, the bubble opens and the next line shows each time the tab is
/// opened. With Reduce Motion they just appear.
class _Tip extends StatefulWidget {
  const _Tip({required this.game, required this.advice, required this.now, this.onAsk});
  final GameState game;
  final OzzieAdvice Function(GameState game, DateTime now) advice;
  final DateTime Function() now;
  final ValueChanged<String>? onAsk;

  @override
  State<_Tip> createState() => _TipState();
}

class _TipState extends State<_Tip> with SingleTickerProviderStateMixin {
  late final AnimationController _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final Animation<double> _hop = TweenSequence([
    TweenSequenceItem(
      tween: Tween(begin: 0.0, end: -8.0).chain(CurveTween(curve: Curves.easeOut)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(begin: -8.0, end: 0.0).chain(CurveTween(curve: Curves.bounceOut)),
      weight: 70,
    ),
  ]).animate(_entry);
  late final Animation<double> _open = CurvedAnimation(
    parent: _entry,
    curve: const Interval(0.2, 0.7, curve: Curves.easeOutCubic),
  );

  bool _visible = false;
  late DateTime _openedAt = widget.now();
  // Starts on a different line each day.
  late int _turn = _openedAt.day - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The tabs behind the selected one have their tickers off, so tickers
    // coming on means this tab was just opened.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      _openedAt = widget.now();
      _turn++;
      if (MediaQuery.disableAnimationsOf(context)) {
        _entry.value = 1;
      } else {
        _entry.forward(from: 0);
      }
    }
    _visible = visible;
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final game = widget.game;
    final advice = widget.advice(game, _openedAt);
    final question = widget.onAsk == null ? null : advice.question;
    final bubble = CustomPaint(
      painter: _BubblePainter(fill: scheme.surfaceContainerLowest, line: scheme.outline),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          _BubblePainter.tail + AppSpace.l, AppSpace.m, AppSpace.l, AppSpace.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(game.name.toUpperCase(), style: AppType.label(size: 12, color: scheme.primary)),
            const SizedBox(height: 2),
            Text(
              advice.lines[_turn % advice.lines.length],
              key: const Key('ozzie-line'),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600, height: 1.3, letterSpacing: 0.1),
            ),
            if (question != null) ...[
              const SizedBox(height: AppSpace.xs),
              Text(
                question,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.primary, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
    );
    return Row(
      children: [
        AnimatedBuilder(
          animation: _hop,
          builder: (_, child) => Transform.translate(offset: Offset(0, _hop.value), child: child),
          child: OzzieView(
            mood: game.mood,
            level: game.level,
            look: game.look,
            size: 76,
            semanticLabel: '${game.name}, your running buddy, ${game.mood.name}',
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: FadeTransition(
            opacity: _open,
            child: ScaleTransition(
              scale: Tween(begin: 0.7, end: 1.0).animate(_open),
              alignment: Alignment.centerLeft,
              child: question == null
                  ? bubble
                  : Semantics(
                      button: true,
                      hint: 'Puts this question in the box',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onAsk!(question),
                        child: bubble,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A rounded bubble whose tail points left, at Ozzie.
class _BubblePainter extends CustomPainter {
  const _BubblePainter({required this.fill, required this.line});
  final Color fill, line;

  static const tail = 10.0;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final body = Path()
      ..addRRect(RRect.fromLTRBR(
        tail, 0, size.width, size.height, const Radius.circular(AppRadius.card)));
    final point = Path()
      ..moveTo(tail + 1, middle - 9)
      ..lineTo(0, middle)
      ..lineTo(tail + 1, middle + 9)
      ..close();
    final bubble = Path.combine(PathOperation.union, body, point);
    canvas.drawPath(bubble, Paint()..color = fill);
    canvas.drawPath(
      bubble,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) => old.fill != fill || old.line != line;
}
