import 'dart:math' as math;

import 'observer_location.dart';
import 'sky_math.dart';

typedef TonightTarget = ({
  SkyObject object,
  DateTime start,
  DateTime end,
  DateTime best,
  double altitude,
  double moonPenalty,
  double score,
});

typedef TonightPlan = ({
  DateTime? darkStart,
  DateTime? darkEnd,
  List<TonightTarget> targets,
  bool ephemerisAvailable,
});

const _step = Duration(minutes: 10);
const _minimumAltitude = 30.0;
const _toRad = math.pi / 180.0;

double _angularCos(Horizon a, Horizon b) {
  final aa = a.alt * _toRad, ba = b.alt * _toRad;
  return math.sin(aa) * math.sin(ba) +
      math.cos(aa) * math.cos(ba) * math.cos((a.az - b.az) * _toRad);
}

// Approximate illuminated fraction from apparent lunar elongation.
double _moonlight(Horizon sun, Horizon moon, Horizon target) {
  if (moon.alt <= 0) return 0;
  final illumination = (1 - _angularCos(sun, moon)) / 2;
  final separationFactor = (1 + _angularCos(moon, target)) / 2;
  return illumination *
      math.sin(moon.alt * _toRad) *
      (.3 + .7 * separationFactor);
}

/// Rank a bounded shortlist in the next continuous period of astronomical
/// darkness, sampling on a 10-minute grid for an intentionally rough estimate.
/// Not a weather, sky brightness, or naked-eye visibility prediction.
TonightPlan planTonight(
  DateTime start,
  ObserverLocation location,
  Iterable<SkyObject> catalog,
) {
  start = start.toUtc();
  final samples =
      <
        ({SkyFrame frame, Horizon sun, Horizon moon, List<SkyObject> planets})
      >[];
  for (var i = 0; i <= 144; i++) {
    final frame = SkyFrame(
      start.add(_step * i),
      location.latitude,
      location.longitude,
    );
    final bodies = frame.solarSystem();
    final sun = bodies.where((body) => body.id == 'sun').firstOrNull;
    final moon = bodies.where((body) => body.id == 'moon').firstOrNull;
    if (sun == null || moon == null) {
      return (
        darkStart: null,
        darkEnd: null,
        targets: const [],
        ephemerisAvailable: false,
      );
    }
    final sunPosition = frame.position(sun);
    if (sunPosition.alt >= astronomicalDarkSunAltitude) {
      if (samples.isNotEmpty) break;
      continue;
    }
    samples.add((
      frame: frame,
      sun: sunPosition,
      moon: frame.position(moon),
      planets: bodies
          .where((body) => body.id != 'sun' && body.id != 'moon')
          .toList(),
    ));
  }
  if (samples.isEmpty) {
    return (
      darkStart: null,
      darkEnd: null,
      targets: const [],
      ephemerisAvailable: true,
    );
  }
  final targets = <TonightTarget>[];
  for (final object in [...catalog.take(400), ...samples.first.planets]) {
    TonightTarget? best;
    DateTime? beginning;
    var bestScore = double.negativeInfinity;
    for (final s in samples) {
      final instant = s.frame.instant;
      final current = object.isPlanetary
          ? s.planets.where((planet) => planet.id == object.id).firstOrNull
          : object;
      final position = current == null
          ? null
          : s.frame.visiblePosition(current);
      if (position == null || position.alt < _minimumAltitude) {
        if (best != null) break;
        beginning = null;
        continue;
      }
      beginning ??= instant;
      final moonPenalty = _moonlight(s.sun, s.moon, position);
      final priority = object.isPlanetary
          ? 4.0
          : (5 - object.magnitude).clamp(-5.0, 6.0).toDouble();
      final score = position.alt + priority - moonPenalty * 32;
      if (best == null || score > bestScore) {
        bestScore = score;
        best = (
          object: object,
          start: beginning,
          end: instant,
          best: instant,
          altitude: position.alt,
          moonPenalty: moonPenalty,
          score: score,
        );
      } else {
        best = (
          object: best.object,
          start: best.start,
          end: instant,
          best: best.best,
          altitude: best.altitude,
          moonPenalty: best.moonPenalty,
          score: best.score,
        );
      }
    }
    if (best != null && best.end.difference(best.start) >= _step)
      targets.add(best);
  }
  targets.sort((a, b) {
    final result = b.score.compareTo(a.score);
    return result != 0 ? result : a.object.id.compareTo(b.object.id);
  });
  return (
    darkStart: samples.first.frame.instant,
    darkEnd: samples.last.frame.instant,
    targets: List.unmodifiable(targets),
    ephemerisAvailable: true,
  );
}
