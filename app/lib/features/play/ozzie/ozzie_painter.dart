import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/game.dart';
import '../domain/ozzie_look.dart';
import 'svg_path.dart';

const _ink = Color(0xFF1B1C1B);
const _mouth = Color(0xFF8A3A34);
const _cheek = Color(0xFFE57E77);
const _ribbon = Color(0xFFC2534D);
const _shorts = Color(0xFF3B3A45);
const _gold = Color(0xFFE0A030);
const _night = Color(0xFF4F5BC4);
const _nightDeep = Color(0xFF3A45A0);

/// Draws Ozzie in one of his five moods at [seconds] into his idle animation.
/// The drawing uses a 120 x 150 design box, scaled to fit.
class OzziePainter extends CustomPainter {
  OzziePainter({
    required this.mood,
    required this.seconds,
    required this.level,
    this.look = const OzzieLook(),
  });

  final OzzieMood mood;
  final double seconds;
  final int level;
  final OzzieLook look;

  late Canvas _canvas;

  Color get _skin => look.skin.color;
  Color get _skinShade => look.skin.shade;
  Color get _hair => look.hairColor.color;
  Color get _shirt => look.shirt.color;

  @override
  void paint(Canvas canvas, Size size) {
    _canvas = canvas;
    final scale = math.min(size.width / 120, size.height / 150);
    canvas.save();
    canvas.translate((size.width - 120 * scale) / 2, (size.height - 150 * scale) / 2);
    canvas.scale(scale);
    switch (mood) {
      case OzzieMood.energized:
        _energized();
      case OzzieMood.content:
        _content();
      case OzzieMood.sleepy:
        _sleepy();
      case OzzieMood.sluggish:
        _sluggish();
      case OzzieMood.proud:
        _proud();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(OzziePainter old) =>
      old.mood != mood || old.seconds != seconds || old.level != level || old.look != look;

  // 0 → 1 → 0 once per [period] seconds, eased.
  double _wave(double period, [double offset = 0]) {
    final phase = ((seconds + offset) % period) / period;
    return 0.5 - 0.5 * math.cos(2 * math.pi * phase);
  }

  double _phase(double period, [double offset = 0]) => ((seconds + offset) % period) / period;

  // ---- drawing helpers -------------------------------------------------------

  void _fill(String d, Color color) => _canvas.drawPath(svgPath(d), Paint()..color = color);

  void _stroke(String d, Color color, double width) => _canvas.drawPath(
    svgPath(d),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  void _circle(double x, double y, double r, Color color) =>
      _canvas.drawCircle(Offset(x, y), r, Paint()..color = color);

  void _oval(double x, double y, double rx, double ry, Color color) => _canvas.drawOval(
    Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
    Paint()..color = color,
  );

  void _rotated(double degrees, double x, double y, void Function() draw) {
    _canvas.save();
    _canvas.translate(x, y);
    _canvas.rotate(degrees * math.pi / 180);
    _canvas.translate(-x, -y);
    draw();
    _canvas.restore();
  }

  void _shifted(double dx, double dy, void Function() draw) {
    _canvas.save();
    _canvas.translate(dx, dy);
    draw();
    _canvas.restore();
  }

  void _text(String text, double x, double y, double size, Color color, {double opacity = 1}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w700,
          color: color.withValues(alpha: opacity),
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(_canvas, Offset(x - painter.width / 2, y - painter.height / 2));
  }

  /// The race bib shows the user's level.
  void _bib(double x, double y) {
    _canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 18, 13), const Radius.circular(2)),
      Paint()..color = Colors.white,
    );
    _text('${level.clamp(1, 99)}', x + 9, y + 6.8, level > 9 ? 8 : 9, _ink);
  }

  void _standingLegs(Color shoes) {
    _stroke('M52 110v22M68 110v22', _skin, 7);
    _fill('M46 130h10q8 0 8 5v2H44v-4q0-3 2-3zM62 130h10q8 0 8 5v2H60v-4q0-3 2-3z', shoes);
  }

  /// The head from the front with hair and beard, ready for the eyes and mouth.
  /// [nightcap] leaves out the headwear and any hair a nightcap would cover.
  void _headFront({bool nightcap = false}) {
    final covered = nightcap || look.headwear == OzzieHeadwear.cap;
    if (look.hair == OzzieHair.long) {
      _fill('M36 28c-8 14-7 32-5 45q7 4 15 0c-3-10-3-28 0-45z', _hair);
      _fill('M84 28c8 14 7 32 5 45q-7 4-15 0c3-10 3-28 0-45z', _hair);
    }
    if (look.hair == OzzieHair.bun && !covered) _circle(60, 9, 8.5, _hair);
    _circle(34, 42, 5, _skinShade);
    _circle(86, 42, 5, _skinShade);
    _circle(60, 40, 26, _skin);
    if (look.facialHair == OzzieFacialHair.beard) {
      _fill(
        'M34 44c0 15 10 25 26 25 16 0 26-10 26-25-3 6-7 6-12 4-4-2-9-2-14-2-5 0-10 0-14 2-5 2-9 2-12-4z',
        _hair,
      );
      _oval(60, 54.5, 10, 6, _skin);
    }
    _underHeadwear(covered ? 'M0 28H33q27-12 54 0H120V150H0z' : null, () {
      switch (look.hair) {
        case OzzieHair.short || OzzieHair.long || OzzieHair.bun:
          _fill(_frontHair, _hair);
        case OzzieHair.curly:
          _fill(_frontHair, _hair);
          for (final (x, y) in _curls) {
            _circle(x, y, 7.5, _hair);
          }
        case OzzieHair.spiky:
          _fill(_spikes, _hair);
        case OzzieHair.none:
          break;
      }
    });
    if (!nightcap) _headwearFront();
  }

  static const _frontHair =
      'M34 38c-2-18 12-28 26-28 16 0 28 10 26 28-8-8-18-10-26-6-10-4-20-2-26 6z';
  static const _curls = [(36.0, 33.0), (39.0, 23.0), (47.0, 15.0), (57.0, 11.0), (67.0, 12.0),
    (76.0, 17.0), (82.0, 25.0), (84.0, 34.0)];
  static const _spikes =
      'M34 38l-4-14 9 3-1-14 10 7 4-14 8 11 9-11 3 14 10-6-1 14 9-3-4 13c-8-8-18-10-26-6-10-4-20-2-26 6z';

  /// Draws hair, only inside [visible] (the area below a cap) when given.
  void _underHeadwear(String? visible, void Function() draw) {
    if (visible == null) return draw();
    _canvas.save();
    _canvas.clipPath(svgPath(visible));
    draw();
    _canvas.restore();
  }

  void _headwearFront() {
    final color = look.headwearColor;
    switch (look.headwear) {
      case OzzieHeadwear.band when mood == OzzieMood.sluggish:
        _stroke('M36 36q22-6 48-2', color.color, 5);
      case OzzieHeadwear.band:
        _stroke('M35 31q25-10 50 0', color.color, 5);
      case OzzieHeadwear.cap:
        _fill('M32 31c0-16 12-24 28-24 16 0 28 8 28 24q-28-10-56 0z', color.color);
        _fill('M31 31q29-14 58 0 1 5-5 4-24-8-48 0-6 1-5-4z', color.shade);
        _circle(60, 7, 2.2, color.shade);
      case OzzieHeadwear.none:
        break;
    }
  }

  void _moustache(double x, double y) => _shifted(x - 60, y - 50, () {
    _fill('M60 48c-4-3-11-2-14 3 5 1.5 10 1 14-1 4 2 9 2.5 14 1-3-5-10-6-14-3z', _hair);
  });

  /// Glasses over eyes centred on [left] and [right]; drawn after the eyes.
  void _eyewear(double left, double right, double y, double radius, String temples) {
    if (look.eyewear == OzzieEyewear.none) return;
    _stroke(temples, _ink, 1.8);
    if (look.eyewear == OzzieEyewear.sunglasses) {
      _stroke('M$left ${y - 3}H$right', _ink, 2.4);
      for (final x in [left, right]) {
        _oval(x, y, radius, radius * 0.9, _ink);
        _stroke('M${x - 3} ${y - 1}l2.5-2.5', Colors.white.withValues(alpha: 0.7), 1.4);
      }
      return;
    }
    _stroke('M${left + radius} ${y - 1}H${right - radius}', _ink, 1.8);
    for (final x in [left, right]) {
      _canvas.drawCircle(
        Offset(x, y),
        radius,
        Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
  }

  /// What sits over the front-facing eyes and mouth: moustache and glasses.
  void _faceExtras() {
    if (look.facialHair == OzzieFacialHair.moustache) _moustache(60, 49.5);
    // Nobody sleeps in sunglasses.
    if (mood == OzzieMood.sleepy && look.eyewear == OzzieEyewear.sunglasses) return;
    _eyewear(51, 69, 43, 7.2, 'M44 42l-8-2M76 42l8-2');
  }

  void _cheeks(double y, double opacity) {
    if (look.facialHair == OzzieFacialHair.beard) return;
    _circle(44, y, 3.6, _cheek.withValues(alpha: opacity));
    _circle(76, y, 3.6, _cheek.withValues(alpha: opacity));
  }

  // ---- moods -----------------------------------------------------------------

  /// Sprinting to the right, seen three-quarter, leaning in.
  void _energized() {
    const period = 0.5;
    final w = _wave(period);
    final drift = _phase(period);
    _shifted(10 - 24 * drift, 0, () {
      _stroke('M8 70h16M4 86h14M10 102h12',
          const Color(0xFF9FC2B9).withValues(alpha: math.sin(drift * math.pi)), 3);
    });
    final puff = _phase(0.6);
    _circle(34 - 18 * puff, 138 - 4 * puff, 5 * (0.6 + 0.8 * puff),
        const Color(0xFFC9CEC9).withValues(alpha: 0.7 * (1 - puff)));

    _shifted(0, -4 * math.sin(_phase(period / 2) * math.pi), () {
      _rotated(10, 60, 106, () {
        _rotated(-40 + 85 * w, 60, 74, () => _stroke('M60 74v13l10-3', _skinShade, 7));
        _leg(35 - 75 * w, 75 - 60 * w, _skinShade, look.shoes.shade);
        _leg(-40 + 75 * w, 15 + 60 * w, _skin, look.shoes.color);
        _fill('M44 68q16-6 32 0l2 34H42z', _shirt);
        _bib(54, 78);
        _fill('M42 100h36v9q-9 3-18 0-9 3-18 0z', _shorts);
        _rotated(45 - 85 * w, 60, 74, () => _stroke('M60 74v13l10-3', _skin, 7));
        _canvas.drawRect(const Rect.fromLTWH(57, 60, 10, 10), Paint()..color = _skinShade);
        _headSide(w);
        _stroke('M63 35l8 3M87 35l-8 3', _hair, 2.6);
        _oval(68, 43, 3, 4, _ink);
        _oval(82, 43, 3, 4, _ink);
        _circle(69.2, 41.6, 1, Colors.white);
        _circle(83.2, 41.6, 1, Colors.white);
        _stroke('M89 45q4 2 0 5', _skinShade, 2);
        _fill('M68 52q8 8 16 0z', Colors.white);
        _stroke('M68 52q8 8 16 0z', _mouth, 1.5);
        if (look.facialHair == OzzieFacialHair.moustache) _moustache(76, 50);
        if (look.facialHair != OzzieFacialHair.beard) {
          _circle(86, 51, 3.4, _cheek.withValues(alpha: 0.5));
        }
        _eyewear(68, 82, 43, 6.2, 'M62 42l-11 0');
      });
    });
  }

  /// The head while running, turned to the right. [w] swings long hair.
  void _headSide(double w) {
    final cap = look.headwear == OzzieHeadwear.cap;
    if (look.hair == OzzieHair.long) {
      _rotated(12 * w, 44, 34, () {
        _fill('M46 18c-16 8-28 20-34 36q9 2 15-3-2 8-6 13 18-2 32-18z', _hair);
      });
    }
    if (look.hair == OzzieHair.bun && !cap) _circle(45, 14, 8.5, _hair);
    _circle(64, 40, 26, _skin);
    if (look.facialHair == OzzieFacialHair.beard) {
      _fill(
        'M46 46c-2 14 8 23 20 23 14 0 24-9 24.5-23-3 4-6 3-10 2-5-1-9-1-14 1-8 3-14 3-20.5-3z',
        _hair,
      );
      _oval(76, 54.5, 10.5, 5.5, _skin);
    }
    _underHeadwear(cap ? 'M0 27H120V150H0z' : null, () {
      switch (look.hair) {
        case OzzieHair.short || OzzieHair.long || OzzieHair.bun:
          _fill(_sideHair, _hair);
        case OzzieHair.curly:
          _fill(_sideHair, _hair);
          for (final (x, y) in _sideCurls) {
            _circle(x, y, 7.5, _hair);
          }
        case OzzieHair.spiky:
          _fill(_sideSpikes, _hair);
        case OzzieHair.none:
          break;
      }
    });
    _circle(50, 44, 5, _skinShade);
    final color = look.headwearColor;
    switch (look.headwear) {
      case OzzieHeadwear.band:
        _stroke('M40 31q24-12 50-3', color.color, 5);
        _stroke(
          _phase(0.25) < 0.5 ? 'M41 31l-13 1M41 33l-12 6' : 'M41 31l-13-3M41 33l-12 2',
          color.color,
          3.4,
        );
      case OzzieHeadwear.cap:
        _fill('M36 34c-2-18 10-27 27-27 16 0 27 8 28 22-18-6-36-4-55 5z', color.color);
        _fill('M62 28q20-5 42 1 2 4-3 4-20-4-38-1-4 0-1-4z', color.shade);
      case OzzieHeadwear.none:
        break;
    }
  }

  static const _sideHair =
      'M38 44c-6-22 8-36 28-34 14 2 24 12 24 22-8-6-18-8-28-4-8 2-16 8-24 16z';
  static const _sideCurls = [(41.0, 41.0), (39.0, 31.0), (44.0, 21.0), (52.0, 14.0), (62.0, 11.0),
    (72.0, 12.0), (80.0, 17.0), (86.0, 25.0)];
  static const _sideSpikes =
      'M38 46l-10-8 9-3-9-11 12 0-4-14 13 6 4-13 10 9 11-8 1 13 11-2-2 11 7 6c-8-6-20-8-29-4-8 2-16 8-24 18z';

  void _leg(double thigh, double shin, Color skin, Color shoe) {
    _rotated(thigh, 60, 106, () {
      _stroke('M60 106v13', skin, 7);
      _rotated(shin, 60, 119, () {
        _stroke('M60 119v13', skin, 7);
        _fill('M55 130h9q8 0 8 5v2H53v-4q0-3 2-3z', shoe);
      });
    });
  }

  /// Standing relaxed and waving.
  void _content() {
    final blink = _phase(4.5) > 0.95;
    _shifted(0, -3 * _wave(1.8), () {
      _standingLegs(look.shoes.color);
      _stroke('M44 72l-6 22', _skinShade, 7);
      _fill('M42 68q18-6 36 0l2 34H40z', _shirt);
      _bib(51, 78);
      _fill('M40 100h40v10q-10 3-20 0-10 3-20 0z', _shorts);
      _rotated(-25 * _wave(1), 76, 72, () => _stroke('M76 72l14-16 2-10', _skin, 7));
      _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 10), Paint()..color = _skinShade);
      _headFront();
      if (blink) {
        _stroke('M48 43h6M66 43h6', _ink, 2.2);
      } else {
        _oval(51, 43, 3.2, 4.2, _ink);
        _oval(69, 43, 3.2, 4.2, _ink);
      }
      _stroke('M53 52q7 6 14 0', _mouth, 2.2);
      _faceExtras();
      _cheeks(50, 0.4);
    });
  }

  /// Pyjamas and a nightcap, yawning.
  void _sleepy() {
    for (final (offset, x, y, size) in [(0.0, 90.0, 30.0, 14.0), (1.2, 98.0, 20.0, 10.0)]) {
      final p = _phase(2.4, offset);
      final opacity = p < 0.3 ? p / 0.3 : 1 - (p - 0.3) / 0.7;
      _text('z', x + 8 * p, y - 16 * p, size, _night, opacity: opacity);
    }
    final breath = _wave(3.6);
    _canvas.save();
    _canvas.translate(60, 137);
    _canvas.scale(1 + 0.02 * breath, 1 - 0.02 * breath);
    _canvas.translate(-60, -137);
    _stroke('M52 110v22M68 110v22', _skin, 7);
    _fill(
      'M45 130h12q6 0 6 4v3H43v-4q0-3 2-3zM61 130h12q6 0 6 4v3H59v-4q0-3 2-3z',
      const Color(0xFF9AA4F2),
    );
    _fill('M42 68q18-6 36 0l2 34H40z', _night);
    _fill('M40 100h40v10q-10 3-20 0-10 3-20 0z', _nightDeep);
    _stroke('M44 72l-6 22', _skinShade, 7);
    _stroke('M76 72l-4 14-12-28', _skin, 7);
    _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 10), Paint()..color = _skinShade);
    _headFront(nightcap: true);
    _fill('M33 28q27-14 54 0l-8-20q-12-8-30 4z', _night);
    _stroke('M49 12q20-12 34 10', _night, 10);
    _circle(88, 26, 5, Colors.white);
    _stroke('M33 28q27-12 54 0', Colors.white, 3);
    _stroke('M46 43q5 3 10 0M64 43q5 3 10 0', _ink, 2.4);
    _oval(60, 54, 4, 5 * (0.8 + 0.2 * breath), _mouth);
    _faceExtras();
    _canvas.restore();
  }

  /// Shoulders down, head low, band slipping.
  void _sluggish() {
    _standingLegsLow();
    _stroke('M44 76l-4 26', _skinShade, 7);
    _stroke('M76 76l4 26', _skin, 7);
    _fill('M42 72q18-4 36 0l2 32H40z', look.shirt.muted);
    _fill('M40 102h40v10q-10 3-20 0-10 3-20 0z', const Color(0xFF55535F));
    _rotated(8 + 2 * math.sin(seconds * 0.8), 60, 66, () {
      _shifted(0, 4, () {
        _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 10), Paint()..color = _skinShade);
        _headFront();
        _fill('M46.5 43a4.5 4.5 0 0 0 9 0zM64.5 43a4.5 4.5 0 0 0 9 0z', _ink);
        _stroke('M45 42h11M63 42h11', _skinShade, 2);
        _stroke('M54 54h12', _mouth, 2.4);
        _faceExtras();
      });
    });
  }

  void _standingLegsLow() {
    _stroke('M52 112v20M68 112v20', _skin, 7);
    _fill(
      'M46 130h10q8 0 8 5v2H44v-4q0-3 2-3zM62 130h10q8 0 8 5v2H60v-4q0-3 2-3z',
      look.shoes.muted,
    );
  }

  /// Arms up, gold medal, confetti.
  void _proud() {
    const confetti = [
      (18.0, 14.0, Color(0xFF4F5BC4), 0.0),
      (98.0, 10.0, Color(0xFFC2534D), 0.5),
      (10.0, 44.0, Color(0xFF2A7F57), 0.9),
      (104.0, 48.0, Color(0xFFE0A030), 1.2),
    ];
    for (final (x, y, color, offset) in confetti) {
      final p = _phase(1.6, offset);
      final opacity = p < 0.3 ? p / 0.3 : 1 - (p - 0.3) / 0.7;
      _rotated(200 * p, x + 2.5, y + 4 + 30 * p, () {
        _canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y + 30 * p, 5, 8),
            const Radius.circular(1),
          ),
          Paint()..color = color.withValues(alpha: opacity),
        );
      });
    }
    _shifted(0, -3 * _wave(1.8), () {
      _standingLegs(look.shoes.color);
      _stroke('M44 72L28 56l-4-12', _skinShade, 7);
      _stroke('M76 72l16-16 4-12', _skin, 7);
      _fill('M42 68q18-6 36 0l2 34H40z', _shirt);
      _fill('M40 100h40v10q-10 3-20 0-10 3-20 0z', _shorts);
      _stroke('M52 66l8 14 8-14', _ribbon, 3.4);
      _circle(60, 86, 7, _gold);
      _canvas.drawCircle(
        const Offset(60, 86),
        7,
        Paint()
          ..color = const Color(0xFFB37712)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      _canvas.drawRect(const Rect.fromLTWH(55, 60, 10, 8), Paint()..color = _skinShade);
      _headFront();
      _stroke('M46 44q5-6 10 0M64 44q5-6 10 0', _ink, 2.6);
      _fill('M50 50q10 13 20 0z', Colors.white);
      _stroke('M50 50q10 13 20 0z', _mouth, 1.5);
      _faceExtras();
      _cheeks(51, 0.55);
    });
  }
}
