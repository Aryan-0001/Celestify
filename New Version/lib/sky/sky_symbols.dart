import 'dart:ui';

import 'sky_math.dart';

/// Screen-space chart symbols, not measured sizes, angles, or visible colors.
enum SkySymbol {
  star,
  solarSystem,
  galaxy,
  nebula,
  emissionNebula,
  reflectionNebula,
  planetaryNebula,
  remnant,
  otherDeepSky;

  static SkySymbol of(SkyObject object) {
    if (object.isPlanetary) return solarSystem;
    return switch (object.deepSkyType) {
      null || 'Double star' => star,
      'Galaxy' || 'Galaxy pair' || 'Galaxy triplet' || 'Galaxy group' => galaxy,
      'Reflection nebula' => reflectionNebula,
      'Planetary nebula' => planetaryNebula,
      'Emission nebula' || 'H II region' => emissionNebula,
      'Supernova remnant' => remnant,
      'Nebula' || 'Cluster with nebula' => nebula,
      _ => otherDeepSky,
    };
  }

  bool get isNebular => switch (this) {
    nebula ||
    emissionNebula ||
    reflectionNebula ||
    planetaryNebula ||
    remnant => true,
    _ => false,
  };

  Color get color => switch (this) {
    galaxy => const Color(0xff9cc9ff),
    emissionNebula => const Color(0xffff9ba9),
    reflectionNebula => const Color(0xff76d7f1),
    planetaryNebula => const Color(0xffa6ebc3),
    remnant => const Color(0xffffca8a),
    nebula => const Color(0xffc7acfb),
    _ => const Color(0xffaebfdc),
  };

  double get labelClearance => isNebular || this == galaxy ? 7.0 : 4.0;

  static final Path _cloud = Path()
    ..moveTo(-5.9, 1.5)
    ..quadraticBezierTo(-7.2, -1.9, -3.5, -2.8)
    ..quadraticBezierTo(-2.0, -5.8, .8, -4.0)
    ..quadraticBezierTo(3.8, -5.2, 4.6, -2.2)
    ..quadraticBezierTo(7.4, -.3, 5.4, 2.1)
    ..quadraticBezierTo(4.6, 4.5, 1.2, 3.4)
    ..quadraticBezierTo(-2.4, 5.6, -5.9, 1.5)
    ..close();

  void paintDeepSky(Canvas canvas, Offset center, Paint fill, Paint stroke) {
    fill.color = color.withAlpha(75);
    stroke.color = color;
    if (isNebular) {
      final region = _cloud.shift(center);
      canvas.drawPath(region, fill);
      canvas.drawPath(region, stroke);
    } else if (this == galaxy) {
      final ellipse = Rect.fromCenter(center: center, width: 12, height: 6);
      canvas.drawOval(ellipse, fill);
      canvas.drawOval(ellipse, stroke);
    } else if (this == star) {
      canvas.drawCircle(center, 2.6, stroke);
    } else {
      canvas.drawRect(
        Rect.fromCenter(center: center, width: 5, height: 5),
        stroke,
      );
    }
  }
}
