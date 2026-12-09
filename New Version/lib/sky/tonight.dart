import 'dart:math' as math;

import 'observer_location.dart';
import 'observing_window.dart';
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
  TwilightSchedule? twilight,
  LunarPhase? moon,
});

const _step = Duration(minutes: 10);
const _minimumAltitude = 30.0;
const _toRad = math.pi / 180.0;

typedef LunarPhase = ({DateTime time, String label, double illumination});

/// Geocentric phase: illumination comes from Moon-to-Earth and Moon-to-Sun
/// geometry, independent of observer location. The signed ecliptic separation
/// determines waxing/waning and approximate phase names.
LunarPhase? lunarPhase(SkyFrame frame) {
  final sun = frame.sun();
  final moon = frame
      .solarSystem()
      .where((body) => body.id == 'moon')
      .firstOrNull;
  if (sun == null || moon == null) return null;
  final s = frame.equatorial(sun), m = frame.equatorial(moon);
  double eclipticLongitude(Equatorial eq) {
    final ra = eq.ra * _toRad, dec = eq.dec * _toRad;
    final tilt = (23.439291 - .0130042 * frame.centuries) * _toRad;
    return math.atan2(
          math.sin(ra) * math.cos(dec) * math.cos(tilt) +
              math.sin(dec) * math.sin(tilt),
          math.cos(ra) * math.cos(dec),
        ) /
        _toRad;
  }

  final angle = wrapDegrees(eclipticLongitude(m) - eclipticLongitude(s));
  final label = switch (angle) {
    < 6 || >= 354 => 'New Moon',
    < 84 => 'Waxing crescent',
    < 96 => 'First quarter',
    < 174 => 'Waxing gibbous',
    < 186 => 'Full Moon',
    < 264 => 'Waning gibbous',
    < 276 => 'Last quarter',
    _ => 'Waning crescent',
  };
  final separationCos = _angularCos(
    Horizon(s.ra, s.dec),
    Horizon(m.ra, m.dec),
  ).clamp(-1.0, 1.0);
  final sunAu = sun.distanceAu!;
  final moonAu = moon.distanceAu!;
  final lunarSun = math.sqrt(
    sunAu * sunAu + moonAu * moonAu - 2 * sunAu * moonAu * separationCos,
  );
  final phaseCos = (moonAu - sunAu * separationCos) / lunarSun;
  return (
    time: frame.instant,
    label: label,
    illumination: ((1 + phaseCos) / 2).clamp(0.0, 1.0),
  );
}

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
  final twilight = twilightSchedule(
    start,
    location.latitude,
    location.longitude,
  );
  final dark = twilight?.darkPeriods.firstOrNull;
  final midpoint = dark == null
      ? start
      : dark.start.add(dark.end.difference(dark.start) ~/ 2);
  final moon = lunarPhase(
    SkyFrame(midpoint, location.latitude, location.longitude),
  );
  if (twilight == null || moon == null || dark == null) {
    return (
      darkStart: null,
      darkEnd: null,
      targets: const [],
      ephemerisAvailable: twilight != null && moon != null,
      twilight: twilight,
      moon: moon,
    );
  }
  final samples =
      <
        ({SkyFrame frame, Horizon sun, Horizon moon, List<SkyObject> planets})
      >[];
  for (
    var instant = dark.start;
    !instant.isAfter(dark.end);
    instant = instant.add(_step)
  ) {
    final frame = SkyFrame(instant, location.latitude, location.longitude);
    final bodies = frame.solarSystem();
    final sun = frame.sun();
    final lunar = bodies.where((body) => body.id == 'moon').firstOrNull;
    if (sun == null || lunar == null) continue;
    final sunPosition = frame.position(sun);
    // Refined boundaries are accurate to ~1 s; don't rank samples on the
    // bright side of the crossover due to rounding or an exact threshold.
    if (sunPosition.alt >= astronomicalDarkSunAltitude) continue;
    samples.add((
      frame: frame,
      sun: sunPosition,
      moon: frame.position(lunar),
      planets: bodies
          .where((body) => body.id != 'sun' && body.id != 'moon')
          .toList(growable: false),
    ));
  }
  final targets = <TonightTarget>[];
  for (final object in [
    ...catalog.take(400),
    ...?samples.firstOrNull?.planets,
  ]) {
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
    darkStart: dark.start,
    darkEnd: dark.end,
    targets: List.unmodifiable(targets),
    ephemerisAvailable: true,
    twilight: twilight,
    moon: moon,
  );
}
