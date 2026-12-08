import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'sky_camera.dart';
import 'sky_math.dart';

/// Pick just one schematic close-up near the center. Panning empty sky at
/// high zoom cannot suddenly turn an object near a viewport edge into a disk.
String? skyDetailObjectId(
  Iterable<(String, Offset)> projected,
  Size size, {
  String? selectedId,
}) {
  final center = size.center(Offset.zero);
  final limit = math.pow(size.shortestSide * .08, 2).toDouble();
  var best = limit;
  String? closest;
  for (final (id, pixel) in projected) {
    final distance = (pixel - center).distanceSquared;
    if (distance > limit) continue;
    if (id == selectedId) return id;
    if (distance < best || (closest == null && distance == best)) {
      best = distance;
      closest = id;
    }
  }
  return closest;
}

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
      'Nebula' || 'Dark nebula' || 'Cluster with nebula' => nebula,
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

  /// Half the largest natural marker dimension in logical chart pixels.
  double get defaultRadius => switch (this) {
    star => 2.6,
    solarSystem => 3.4,
    galaxy => 6.0,
    _ when isNebular => _cloudRadius,
    _ => 2.5,
  };

  /// Enlarge every marker modestly as the camera zooms. Beyond the detail
  /// threshold the centered marker alone expands to 96% of the shorter
  /// viewport edge at max zoom. This is schematic, not physical magnification.
  double plotRadius(
    Size viewport,
    double zoom, {
    bool detail = false,
    double? baseRadius,
  }) {
    final clamped = zoom.clamp(SkyCamera.minZoom, SkyCamera.maxZoom);
    final natural =
        (baseRadius ?? defaultRadius) *
        (1 + .65 * math.log(clamped) / math.log(SkyCamera.detailZoom));
    if (!detail || clamped <= SkyCamera.detailZoom) return natural;
    final progress =
        math.log(clamped / SkyCamera.detailZoom) /
        math.log(SkyCamera.maxZoom / SkyCamera.detailZoom);
    final maximum = math.max(natural, viewport.shortestSide * .48);
    return natural + (maximum - natural) * progress * progress;
  }

  static final double _cloudRadius =
      math.max(_cloud.getBounds().width, _cloud.getBounds().height) / 2;

  static final Path _cloud = Path()
    ..moveTo(-5.9, 1.5)
    ..quadraticBezierTo(-7.2, -1.9, -3.5, -2.8)
    ..quadraticBezierTo(-2.0, -5.8, .8, -4.0)
    ..quadraticBezierTo(3.8, -5.2, 4.6, -2.2)
    ..quadraticBezierTo(7.4, -.3, 5.4, 2.1)
    ..quadraticBezierTo(4.6, 4.5, 1.2, 3.4)
    ..quadraticBezierTo(-2.4, 5.6, -5.9, 1.5)
    ..close();

  void paintDeepSky(
    Canvas canvas,
    Offset center,
    Paint fill,
    Paint stroke, {
    double scale = 1,
    bool closeUp = false,
  }) {
    fill.color = color.withAlpha(closeUp ? 98 : 75);
    stroke.color = color;
    if (isNebular) {
      final region = scale == 1
          ? _cloud.shift(center)
          : _cloud.transform(
              Float64List.fromList([
                scale,
                0,
                0,
                0,
                0,
                scale,
                0,
                0,
                0,
                0,
                1,
                0,
                center.dx,
                center.dy,
                0,
                1,
              ]),
            );
      canvas.drawPath(region, fill);
      canvas.drawPath(region, stroke);
    } else if (this == galaxy) {
      final ellipse = Rect.fromCenter(
        center: center,
        width: 12 * scale,
        height: 6 * scale,
      );
      canvas.drawOval(ellipse, fill);
      canvas.drawOval(ellipse, stroke);
    } else if (this == star || this == solarSystem) {
      if (closeUp) canvas.drawCircle(center, defaultRadius * scale, fill);
      canvas.drawCircle(center, defaultRadius * scale, stroke);
    } else {
      final square = Rect.fromCenter(
        center: center,
        width: 5 * scale,
        height: 5 * scale,
      );
      if (closeUp) canvas.drawRect(square, fill);
      canvas.drawRect(square, stroke);
    }
  }
}
