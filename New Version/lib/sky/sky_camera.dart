import 'dart:math' as math;
import 'dart:ui';

import 'sky_math.dart';

/// An orthonormal camera over the full celestial sphere. World axes are
/// east, north, and local up. Manual panning uses yaw and pitch without roll.
class SkyCamera {
  const SkyCamera._(this.forward, this.right, this.up, this.zoom);
  static const home = SkyCamera._(
    SkyDirection(0, 1, 0),
    SkyDirection(1, 0, 0),
    SkyDirection(0, 0, 1),
    1,
  );
  static const minZoom = 1.0;
  // Symbol close-ups begin beyond the old viewing range. At the maximum,
  // the map is still an angular chart, not a simulated magnifying telescope.
  static const detailZoom = 8.0;
  static const maxZoom = 64.0;
  final SkyDirection forward, right, up;
  final double zoom;

  SkyCamera withZoom(double value) =>
      SkyCamera._(forward, right, up, value.clamp(minZoom, maxZoom));

  // Rectilinear perspective: 80° across the shorter edge on a square map,
  // with a 100° cap across the longer edge on very wide/tall displays.
  double focalLength(Size size) =>
      math.max(size.shortestSide * .59588, size.longestSide * .41955) * zoom;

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
    final nextZoom = targetZoom.clamp(minZoom, maxZoom);
    if (from == to && nextZoom == zoom) return this;
    final center = size.center(Offset.zero);
    final a = from - center, b = to - center;
    final before = focalLength(size);
    final after = before * nextZoom / zoom;

    // Read each drag axis independently: a horizontal drag changes only
    // heading, even when it starts off center, and cannot tilt the horizon.
    final yaw = _heading + math.atan2(a.dx, before) - math.atan2(b.dx, after);
    final pitch =
        (_pitch + math.atan2(-a.dy, before) - math.atan2(-b.dy, after)).clamp(
          -math.pi / 2,
          math.pi / 2,
        );
    return _level(yaw, pitch, nextZoom);
  }

  double get _heading => math.atan2(-right.y, right.x);
  double get _pitch => math.atan2(
    forward.z,
    math.sqrt(forward.x * forward.x + forward.y * forward.y),
  );

  /// Center a target without accumulating the roll of the shortest-arc turn.
  /// At zenith/nadir heading is undefined, so preserve the last map heading.
  SkyCamera lookLevel(SkyDirection target) {
    final horizontal = math.sqrt(target.x * target.x + target.y * target.y);
    return _level(
      horizontal < 1e-10 ? _heading : math.atan2(target.x, target.y),
      math.atan2(target.z, horizontal),
      zoom,
    );
  }

  static SkyCamera _level(double yaw, double pitch, double zoom) {
    final sinYaw = math.sin(yaw), cosYaw = math.cos(yaw);
    final cosPitch = math.cos(pitch);
    final f = SkyDirection(
      sinYaw * cosPitch,
      cosYaw * cosPitch,
      math.sin(pitch),
    );
    final r = SkyDirection(cosYaw, -sinYaw, 0);
    return SkyCamera._(f, r, r.cross(f), zoom);
  }

  // Shortest-arc transport is for compass follow; physical screen roll is
  // applied separately and can continue through either pole.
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
