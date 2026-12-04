import 'dart:math' as math;
import 'dart:ui';

import 'sky_math.dart';

const nearbySkyLimit = 8;
const _overlapPixels = 3.0;

typedef NearbySkyObject = ({SkyObject object, double distanceSquared});

/// A tight group of already plotted markers, sorted by on-chart distance.
/// Keep one extra match so a view can tell the user when results are capped.
List<NearbySkyObject> findNearbySkyObjects({
  required SkyObject selected,
  required Horizon position,
  required Iterable<(SkyObject, Horizon)> plotted,
  required double radius,
}) {
  if (position.alt < 0 || radius <= 0) return const [];
  final origin = _polarOffset(position, radius);
  final maxAltitudeDelta = _overlapPixels * 90 / radius;
  final maxDistanceSquared = _overlapPixels * _overlapPixels;
  final found = <NearbySkyObject>[];
  for (final (object, other) in plotted) {
    if (object.id == selected.id ||
        other.alt < 0 ||
        (other.alt - position.alt).abs() > maxAltitudeDelta) {
      continue;
    }
    // The difference of the two radii cannot exceed the projected gap.
    // The altitude check skips most points before doing trigonometry.
    final distance = (_polarOffset(other, radius) - origin).distanceSquared;
    if (distance > maxDistanceSquared) continue;
    final i = found.indexWhere(
      (hit) =>
          distance < hit.distanceSquared ||
          (distance == hit.distanceSquared &&
              object.id.compareTo(hit.object.id) < 0),
    );
    if (i < 0 && found.length > nearbySkyLimit) continue;
    found.insert(i < 0 ? found.length : i, (
      object: object,
      distanceSquared: distance,
    ));
    if (found.length > nearbySkyLimit + 1) found.removeLast();
  }
  return found;
}

Iterable<SkyObject> overlappingSkyObjectsAtZoom(
  List<NearbySkyObject> nearby,
  double zoom,
) {
  final maxLocalGap = _overlapPixels / math.max(1, zoom);
  return nearby
      .takeWhile((hit) => hit.distanceSquared <= maxLocalGap * maxLocalGap)
      .map((hit) => hit.object);
}

Offset _polarOffset(Horizon p, double radius) {
  final azimuth = p.az * math.pi / 180;
  final distance = radius * (90 - p.alt) / 90;
  return Offset(distance * math.sin(azimuth), -distance * math.cos(azimuth));
}
