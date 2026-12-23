import 'dart:math' as math;
import 'dart:ui' show Color;

// Saved looks store each option's position in its enum (see OzzieLook.key), so
// only ever add new options at the end and never reorder or remove one.

enum OzzieSkin {
  peach('Peach', Color(0xFFE9B994), Color(0xFFD9A47D)),
  light('Light', Color(0xFFF6D7BD), Color(0xFFE6BF9F)),
  golden('Golden', Color(0xFFDCA06D), Color(0xFFC68A57)),
  tan('Tan', Color(0xFFC08552), Color(0xFFA87040)),
  brown('Brown', Color(0xFF8D5A3A), Color(0xFF774A2E)),
  deep('Deep', Color(0xFF5F3B28), Color(0xFF4D2E1E));

  const OzzieSkin(this.label, this.color, this.shade);
  final String label;
  final Color color, shade;
}

enum OzzieHair {
  short('Short'),
  curly('Curly'),
  long('Long'),
  bun('Bun'),
  spiky('Spiky'),
  none('Bald');

  const OzzieHair(this.label);
  final String label;
}

enum OzzieHairColor {
  espresso('Dark brown', Color(0xFF2B1D14)),
  black('Black', Color(0xFF15161A)),
  chestnut('Chestnut', Color(0xFF6B3F22)),
  ginger('Ginger', Color(0xFFB9572A)),
  blond('Blond', Color(0xFFDDB35C)),
  silver('Silver', Color(0xFFA9AFB8)),
  blue('Blue', Color(0xFF3F6BD8)),
  pink('Pink', Color(0xFFD9669B));

  const OzzieHairColor(this.label, this.color);
  final String label;
  final Color color;
}

enum OzzieEyewear {
  none('None'),
  glasses('Glasses'),
  sunglasses('Sunglasses');

  const OzzieEyewear(this.label);
  final String label;
}

enum OzzieFacialHair {
  none('None'),
  moustache('Moustache'),
  beard('Beard');

  const OzzieFacialHair(this.label);
  final String label;
}

enum OzzieHeadwear {
  band('Headband'),
  cap('Cap'),
  none('None');

  const OzzieHeadwear(this.label);
  final String label;
}

/// Colours for the headwear, shirt and shoes. [shade] is for parts further
/// back, [muted] for a slow day.
enum OzzieGearColor {
  green('Green', Color(0xFF2F6F62), Color(0xFF245A4F), Color(0xFF5E8178)),
  red('Red', Color(0xFFC2534D), Color(0xFFA2403B), Color(0xFFAD7E7A)),
  gold('Gold', Color(0xFFE0A030), Color(0xFFC88A1E), Color(0xFFB9A27A)),
  blue('Blue', Color(0xFF2F62C9), Color(0xFF234DA3), Color(0xFF7387AE)),
  purple('Purple', Color(0xFF7C56B8), Color(0xFF644299), Color(0xFF8F80A6)),
  pink('Pink', Color(0xFFDB6C9A), Color(0xFFBC527F), Color(0xFFB88C9E)),
  lime('Lime', Color(0xFFB9D430), Color(0xFF9AB31F), Color(0xFFA6B17A)),
  black('Black', Color(0xFF2A2C33), Color(0xFF1B1C21), Color(0xFF5B5D64));

  const OzzieGearColor(this.label, this.color, this.shade, this.muted);
  final String label;
  final Color color, shade, muted;
}

/// How the user dressed Ozzie. Saved as [key] in public.characters.avatar_key.
class OzzieLook {
  const OzzieLook({
    this.skin = OzzieSkin.peach,
    this.hair = OzzieHair.short,
    this.hairColor = OzzieHairColor.espresso,
    this.eyewear = OzzieEyewear.none,
    this.facialHair = OzzieFacialHair.none,
    this.headwear = OzzieHeadwear.band,
    this.headwearColor = OzzieGearColor.red,
    this.shirt = OzzieGearColor.green,
    this.shoes = OzzieGearColor.gold,
  });

  /// Reads a saved [key]. Anything unknown falls back to Ozzie's own look, so an
  /// older app still opens a look saved by a newer one.
  factory OzzieLook.parse(Object? key) {
    if (key is! String || !key.startsWith(_prefix)) return const OzzieLook();
    final digits = key.substring(_prefix.length);
    T pick<T>(int at, List<T> values, T fallback) {
      final index = at < digits.length ? int.tryParse(digits[at], radix: 36) : null;
      return index == null || index < 0 || index >= values.length ? fallback : values[index];
    }

    const own = OzzieLook();
    return OzzieLook(
      skin: pick(0, OzzieSkin.values, own.skin),
      hair: pick(1, OzzieHair.values, own.hair),
      hairColor: pick(2, OzzieHairColor.values, own.hairColor),
      eyewear: pick(3, OzzieEyewear.values, own.eyewear),
      facialHair: pick(4, OzzieFacialHair.values, own.facialHair),
      headwear: pick(5, OzzieHeadwear.values, own.headwear),
      headwearColor: pick(6, OzzieGearColor.values, own.headwearColor),
      shirt: pick(7, OzzieGearColor.values, own.shirt),
      shoes: pick(8, OzzieGearColor.values, own.shoes),
    );
  }

  factory OzzieLook.random(math.Random random) {
    T any<T>(List<T> values) => values[random.nextInt(values.length)];
    return OzzieLook(
      skin: any(OzzieSkin.values),
      hair: any(OzzieHair.values),
      hairColor: any(OzzieHairColor.values),
      eyewear: any(OzzieEyewear.values),
      facialHair: any(OzzieFacialHair.values),
      headwear: any(OzzieHeadwear.values),
      headwearColor: any(OzzieGearColor.values),
      shirt: any(OzzieGearColor.values),
      shoes: any(OzzieGearColor.values),
    );
  }

  static const _prefix = 'v1:';

  final OzzieSkin skin;
  final OzzieHair hair;
  final OzzieHairColor hairColor;
  final OzzieEyewear eyewear;
  final OzzieFacialHair facialHair;
  final OzzieHeadwear headwear;
  final OzzieGearColor headwearColor, shirt, shoes;

  List<Enum> get _parts =>
      [skin, hair, hairColor, eyewear, facialHair, headwear, headwearColor, shirt, shoes];

  /// One base-36 digit per part. The database allows at most 32 characters.
  String get key => this == const OzzieLook()
      ? 'default'
      : '$_prefix${_parts.map((part) => part.index.toRadixString(36)).join()}';

  OzzieLook copyWith({
    OzzieSkin? skin,
    OzzieHair? hair,
    OzzieHairColor? hairColor,
    OzzieEyewear? eyewear,
    OzzieFacialHair? facialHair,
    OzzieHeadwear? headwear,
    OzzieGearColor? headwearColor,
    OzzieGearColor? shirt,
    OzzieGearColor? shoes,
  }) => OzzieLook(
    skin: skin ?? this.skin,
    hair: hair ?? this.hair,
    hairColor: hairColor ?? this.hairColor,
    eyewear: eyewear ?? this.eyewear,
    facialHair: facialHair ?? this.facialHair,
    headwear: headwear ?? this.headwear,
    headwearColor: headwearColor ?? this.headwearColor,
    shirt: shirt ?? this.shirt,
    shoes: shoes ?? this.shoes,
  );

  @override
  bool operator ==(Object other) {
    if (other is! OzzieLook) return false;
    final mine = _parts, theirs = other._parts;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != theirs[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_parts);
}
