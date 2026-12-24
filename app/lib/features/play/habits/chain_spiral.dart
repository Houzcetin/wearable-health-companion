import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/habits.dart';
import '../ozzie/ozzie_view.dart' show ambientMotionProvider;
import '../track/track_style.dart';
import 'habit_style.dart';

/// One trip round the habit: [chainRound] link slots on a spiral, from the
/// middle outwards. Done days are links (bright for the current chain), a
/// freeze is ice blue, a miss is a broken dashed link and today waits as a
/// pulsing outline. The chain unwinds on first show, and today's link drops in
/// when it is done.
class ChainSpiral extends ConsumerStatefulWidget {
  const ChainSpiral({
    super.key,
    required this.days,
    required this.streak,
    required this.best,
    required this.semanticLabel,
    this.size = 320,
  });

  /// This round's days, oldest first; the last is today.
  final List<HabitDay> days;
  final int streak, best;
  final String semanticLabel;
  final double size;

  @override
  ConsumerState<ChainSpiral> createState() => _ChainSpiralState();
}

class _ChainSpiralState extends ConsumerState<ChainSpiral> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final AnimationController _forge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  bool _still = false;

  bool get _todayDone => widget.days.isNotEmpty && widget.days.last.status == HabitDayStatus.done;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still == _still && (_intro.isAnimating || _intro.isCompleted)) return;
    _still = still;
    if (still) {
      _intro.value = 1;
      _forge.value = 1;
      _pulse.stop();
      _pulse.value = 0;
    } else {
      if (!_intro.isCompleted) _intro.forward();
      _syncPulse();
    }
  }

  /// Today's empty link breathes while it waits; nothing loops otherwise.
  void _syncPulse() {
    final open = widget.days.isNotEmpty && widget.days.last.status == HabitDayStatus.open;
    if (open && !_still && ref.read(ambientMotionProvider)) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void didUpdateWidget(ChainSpiral old) {
    super.didUpdateWidget(old);
    final wasDone = old.days.isNotEmpty && old.days.last.status == HabitDayStatus.done;
    if (!wasDone && _todayDone && old.days.length == widget.days.length) {
      HapticFeedback.mediumImpact();
      if (!_still) _forge.forward(from: 0);
    }
    _syncPulse();
  }

  @override
  void dispose() {
    _intro.dispose();
    _forge.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return Semantics(
      image: true,
      label: widget.semanticLabel,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _forge, _pulse]),
          builder: (context, _) {
            final forge = _forge.value;
            // The number swells as the link lands, then settles.
            final bump = forge >= 1 ? 1.0 : 1 + 0.25 * math.sin(forge * math.pi);
            return Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size.square(size),
                  painter: _SpiralPainter(
                    days: widget.days,
                    intro: _intro.value,
                    forge: forge,
                    pulse: _pulse.value,
                  ),
                ),
                Transform.scale(
                  scale: bump,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${widget.streak}', style: TrackType.display(size * 0.17, color: ChainColors.volt)),
                      const SizedBox(height: 2),
                      Text('DAY CHAIN', style: TrackType.label(size: 12, color: ChainColors.text)),
                      Text('best ${widget.best}', style: TrackType.mono(size: 11, weight: 500, color: ChainColors.muted)),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Where each slot sits on the spiral and which way it points, for one size.
class _Slot {
  const _Slot(this.center, this.angle);
  final Offset center;
  final double angle;
}

final _slotCache = <double, List<_Slot>>{};

List<_Slot> _slots(double size) => _slotCache.putIfAbsent(size, () {
  final c = size / 2;
  final r0 = size * 0.1875, r1 = size * 0.4625;
  const turns = 2.15, samples = 2400;
  const theta = turns * 2 * math.pi;
  final points = <Offset>[];
  final lengths = <double>[];
  var length = 0.0;
  for (var k = 0; k <= samples; k++) {
    final t = theta * k / samples;
    final r = r0 + (r1 - r0) * t / theta;
    final a = t - math.pi / 2;
    final p = Offset(c + r * math.cos(a), c + r * math.sin(a));
    if (points.isNotEmpty) length += (p - points.last).distance;
    points.add(p);
    lengths.add(length);
  }
  final slots = <_Slot>[];
  var j = 0;
  for (var i = 0; i < chainRound; i++) {
    final target = length * i / (chainRound - 1);
    while (j < samples - 1 && lengths[j + 1] < target) {
      j++;
    }
    final a = points[j], b = points[j + 1];
    slots.add(_Slot(a, math.atan2(b.dy - a.dy, b.dx - a.dx)));
  }
  return slots;
});

class _SpiralPainter extends CustomPainter {
  _SpiralPainter({required this.days, required this.intro, required this.forge, required this.pulse});

  final List<HabitDay> days;
  final double intro, forge, pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final slots = _slots(size.width);
    final unit = size.width / 320;
    final rx = 13 * unit, ry = 7.5 * unit;
    var lastMiss = -1;
    for (var i = 0; i < days.length; i++) {
      if (days[i].status == HabitDayStatus.missed) lastMiss = i;
    }
    final todayDone = days.isNotEmpty && days.last.status == HabitDayStatus.done;

    for (var i = 0; i < chainRound; i++) {
      final slot = slots[i];
      final day = i < days.length ? days[i] : null;
      final isToday = i == days.length - 1;
      // Each link pops in 14 ms after the one before it.
      final appear = ((intro * 1500 - i * 14) / 500).clamp(0.0, 1.0);
      final introScale = Curves.easeOutBack.transform(appear);
      canvas.save();
      canvas.translate(slot.center.dx, slot.center.dy);
      canvas.rotate(slot.angle);
      if (day == null) {
        canvas.drawCircle(Offset.zero, 2.2 * unit, Paint()..color = ChainColors.slot);
      } else if (isToday && todayDone && forge < 1) {
        _forged(canvas, rx, ry, unit);
      } else {
        if (appear < 1) {
          canvas.scale(introScale);
          canvas.rotate((1 - appear) * -0.7);
        }
        final opacity = appear;
        switch (day.status) {
          case HabitDayStatus.done || HabitDayStatus.freeze:
            final color = day.status == HabitDayStatus.freeze
                ? ChainColors.freeze
                : i > lastMiss
                ? ChainColors.volt
                : ChainColors.earlier;
            _link(canvas, i, rx, ry, unit, color.withValues(alpha: opacity));
          case HabitDayStatus.missed:
            _dashedOval(
              canvas,
              Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2.4 * unit
                ..color = ChainColors.missed.withValues(alpha: 0.85 * opacity),
              dash: 5 * unit,
              gap: 9 * unit,
            );
          case HabitDayStatus.open:
            _dashedOval(
              canvas,
              Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 2.4 * unit
                ..color = ChainColors.volt.withValues(alpha: (1 - 0.7 * pulse) * opacity),
              dash: 4 * unit,
              gap: 4 * unit,
            );
          default:
            canvas.drawCircle(Offset.zero, 3 * unit, Paint()..color = ChainColors.rest.withValues(alpha: opacity));
        }
      }
      canvas.restore();
    }
  }

  /// Links alternate face-on (an open oval) and edge-on (a bar), like a chain.
  void _link(Canvas canvas, int i, double rx, double ry, double unit, Color color) {
    if (i.isEven) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4 * unit
          ..color = color,
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 25 * unit, height: 5.2 * unit),
          Radius.circular(2.6 * unit),
        ),
        Paint()..color = color,
      );
    }
  }

  /// Today's link landing: it falls in large and spinning, overshoots and
  /// settles, with a glow and a ring that spreads out.
  void _forged(Canvas canvas, double rx, double ry, double unit) {
    final t = forge;
    final wave = Curves.easeOut.transform(t);
    canvas.drawCircle(
      Offset.zero,
      14 * unit * (0.4 + 2.8 * wave),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * unit
        ..color = ChainColors.volt.withValues(alpha: 0.9 * (1 - wave)),
    );
    final scale = t < 0.55
        ? ui.lerpDouble(2.6, 0.85, Curves.easeIn.transform(t / 0.55))!
        : ui.lerpDouble(0.85, 1, Curves.easeOut.transform((t - 0.55) / 0.45))!;
    canvas.save();
    canvas.rotate((1 - Curves.easeOut.transform(math.min(1, t / 0.55))) * math.pi / 2);
    canvas.scale(scale);
    final rect = Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2);
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * unit
        ..color = ChainColors.volt.withValues(alpha: 0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * unit),
    );
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.8 * unit
        ..color = ChainColors.volt.withValues(alpha: math.min(1, t * 2)),
    );
    canvas.restore();
  }

  void _dashedOval(Canvas canvas, Rect rect, Paint paint, {required double dash, required double gap}) {
    final path = Path()..addOval(rect);
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SpiralPainter old) =>
      old.days != days || old.intro != intro || old.forge != forge || old.pulse != pulse;
}

/// Press and hold to finish a one-tap habit: the button fills over 0.7 s, so a
/// stray tap never counts. Moving the finger (to scroll) lets go. Screen readers
/// activate it with a double tap.
class HoldToForgeButton extends StatefulWidget {
  const HoldToForgeButton({super.key, required this.label, required this.onForged, this.busy = false});
  final String label;
  final VoidCallback onForged;
  final bool busy;

  @override
  State<HoldToForgeButton> createState() => _HoldToForgeButtonState();
}

class _HoldToForgeButtonState extends State<HoldToForgeButton> with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    reverseDuration: const Duration(milliseconds: 200),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        HapticFeedback.heavyImpact();
        widget.onForged();
      }
    });

  @override
  void didUpdateWidget(HoldToForgeButton old) {
    super.didUpdateWidget(old);
    if (old.busy && !widget.busy) _fill.value = 0;
  }

  @override
  void dispose() {
    _fill.dispose();
    super.dispose();
  }

  /// Where the finger went down; null once it lifts or starts to scroll.
  Offset? _heldAt;

  void _down(PointerDownEvent event) {
    if (widget.busy) return;
    _heldAt = event.position;
    HapticFeedback.selectionClick();
    _fill.forward();
  }

  void _move(PointerMoveEvent event) {
    final from = _heldAt;
    if (from != null && (event.position - from).distance > kTouchSlop) _up();
  }

  void _up() {
    _heldAt = null;
    if (!_fill.isCompleted) _fill.reverse();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    hint: 'Press and hold',
    onTap: widget.busy ? null : widget.onForged,
    excludeSemantics: true,
    child: Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _up(),
      child: AnimatedBuilder(
        animation: _fill,
        builder: (context, _) {
          final filled = _fill.value > 0.6 || widget.busy;
          return Container(
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(31),
              border: Border.all(color: ChainColors.volt, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                FractionallySizedBox(
                  widthFactor: widget.busy ? 1 : _fill.value,
                  heightFactor: 1,
                  child: const ColoredBox(color: ChainColors.volt),
                ),
                Center(
                  child: Text(
                    widget.busy ? 'FORGING…' : widget.label.toUpperCase(),
                    style: TrackType.label(size: 17, color: filled ? ChainColors.night : ChainColors.volt),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
