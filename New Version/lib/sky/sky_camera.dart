import 'dart:math' as math;
import 'dart:ui';

import 'sky_math.dart';

/// An orthonormal camera over the full celestial sphere. World axes are
/// east, north, and local up. No longitude seam or latitude clamp.
class SkyCamera {
  const SkyCamera._(this.forward, this.right, this.up, this.zoom);
  static const home = SkyCamera._(
    SkyDirection(0, .7071067811865476, .7071067811865476),
    SkyDirection(1, 0, 0),
    SkyDirection(0, -.7071067811865476, .7071067811865476),
    1,
  );
  static const minZoom = 1.0;
  static const maxZoom = 8.0;
  final SkyDirection forward, right, up;
  final double zoom;

  SkyCamera withZoom(double value) =>
      SkyCamera._(forward, right, up, value.clamp(minZoom, maxZoom));

  // 100-degree horizontal/vertical field across the shorter edge at 1×.
  double focalLength(Size size) => size.shortestSide * .41955 * zoom;

  SkyDirection ray(Offset p, Size size) {
    final d = p - size.center(Offset.zero);
    final focal = focalLength(size);
    return (forward + right * (d.dx / focal) + up * (-d.dy / focal)).unit;
  }

  double upAt(Offset p, Size size) {
    final d = p - size.center(Offset.zero);
    final focal = focalLength(size);
    return forward.z + right.z * d.dx / focal - up.z * d.dy / focal;
  }

  Offset? project(SkyDirection direction, Size size) {
    final depth = direction.dot(forward);
    if (depth <= .001) return null;
    final focal = focalLength(size);
    final center = size.center(Offset.zero);
    final x = direction.dot(right) * focal;
    final y = direction.dot(up) * focal;
    if (x.abs() > (center.dx + 12) * depth ||
        y.abs() > (center.dy + 12) * depth)
      return null;
    return Offset(center.dx + x / depth, center.dy - y / depth);
  }

  SkyCamera pan(
    Offset from,
    Offset to,
    Size size, {
    required double targetZoom,
  }) {
    if (size.isEmpty) return this;
    final next = withZoom(targetZoom);
    return next._rotateBetween(next.ray(to, size), ray(from, size));
  }

  SkyCamera look(SkyDirection target) => _rotateBetween(forward, target);

  SkyCamera _rotateBetween(SkyDirection from, SkyDirection to) {
    final axis = from.cross(to);
    final cosine = from.dot(to).clamp(-1.0, 1.0);
    final sine = axis.length;
    if (sine < 1e-10 && cosine >= 0) return this;
    final unitAxis = sine < 1e-10 ? right : axis * (1 / sine);
    SkyDirection turn(SkyDirection v) =>
        v * cosine +
        unitAxis.cross(v) * sine +
        unitAxis * (unitAxis.dot(v) * (1 - cosine));
    final f = turn(forward).unit;
    final moved = turn(right);
    final r = (moved - f * moved.dot(f)).unit;
    return SkyCamera._(f, r, r.cross(f), zoom);
  }

  SkyCamera alignScreenUp(SkyDirection target, double fraction) {
    final tangent = target - forward * target.dot(forward);
    if (tangent.length < 1e-8) return this;
    final goal = tangent.unit;
    final angle =
        math.atan2(forward.dot(up.cross(goal)), up.dot(goal)) * fraction;
    final nextUp =
        (up * math.cos(angle) + forward.cross(up) * math.sin(angle)).unit;
    return SkyCamera._(forward, forward.cross(nextUp).unit, nextUp, zoom);
  }

  SkyCamera easeToward(SkyDirection target, double fraction) {
    final cross = forward.cross(target);
    final dot = forward.dot(target).clamp(-1.0, 1.0);
    final angle = math.atan2(cross.length, dot);
    if (angle < .0006 || fraction >= 1) return look(target);
    final axis = cross.length < 1e-10 ? right : cross.unit;
    final step = angle * fraction;
    return look(
      (forward * math.cos(step) + axis.cross(forward) * math.sin(step)).unit,
    );
  }
}
