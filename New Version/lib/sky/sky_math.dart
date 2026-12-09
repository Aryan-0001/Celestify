import 'dart:math' as math;

import 'solar_lunar_series.dart';
import 'solar_planet_series.dart';

const _degrees = math.pi / 180;
double _rad(double degrees) => degrees * _degrees;
double _deg(double radians) => radians / _degrees;
double wrapDegrees(double value) => (value % 360 + 360) % 360;
double julianDay(DateTime instant) =>
    2440587.5 + instant.microsecondsSinceEpoch / 86400000000.0;

class Equatorial {
  const Equatorial(this.ra, this.dec);
  final double ra;
  final double dec;
}

class Horizon {
  const Horizon(this.az, this.alt);
  final double az;
  final double alt;
}

/// Local east, north and up; the direction of a sky object is a unit vector.
class SkyDirection {
  const SkyDirection(this.x, this.y, this.z);
  factory SkyDirection.fromHorizon(Horizon p) {
    final az = _rad(p.az), alt = _rad(p.alt);
    final horizontal = math.cos(alt);
    return SkyDirection(
      math.sin(az) * horizontal,
      math.cos(az) * horizontal,
      math.sin(alt),
    );
  }
  final double x, y, z;
  double dot(SkyDirection v) => x * v.x + y * v.y + z * v.z;
  SkyDirection cross(SkyDirection v) =>
      SkyDirection(y * v.z - z * v.y, z * v.x - x * v.z, x * v.y - y * v.x);
  SkyDirection operator +(SkyDirection v) =>
      SkyDirection(x + v.x, y + v.y, z + v.z);
  SkyDirection operator -(SkyDirection v) =>
      SkyDirection(x - v.x, y - v.y, z - v.z);
  SkyDirection operator *(double factor) =>
      SkyDirection(x * factor, y * factor, z * factor);
  double get length => math.sqrt(dot(this));
  SkyDirection get unit => this * (1 / length);
}

enum SkyLight {
  daylight,
  civilTwilight,
  nauticalTwilight,
  astronomicalTwilight,
  night,
}

const astronomicalDarkSunAltitude = -18.0;

SkyLight skyLight(double sunAltitude) {
  if (sunAltitude >= 0) return SkyLight.daylight;
  if (sunAltitude >= -6) return SkyLight.civilTwilight;
  if (sunAltitude >= -12) return SkyLight.nauticalTwilight;
  if (sunAltitude >= astronomicalDarkSunAltitude) {
    return SkyLight.astronomicalTwilight;
  }
  return SkyLight.night;
}

class SkyObject {
  const SkyObject(
    this.id,
    this.name,
    this.alias,
    this.position,
    this.magnitude, {
    this.isPlanetary = false,
    this.distanceEarthRadii,
    this.deepSkyType,
    this.distancePc,
    this.majorArcmin,
    this.minorArcmin,
    double? apparentMagnitude,
  }) : _apparentMagnitude = apparentMagnitude,
       _catalogVector = null;

  SkyObject._catalog(
    this.id,
    this.name,
    this.alias,
    this.position,
    this.magnitude, {
    this.deepSkyType,
    this.distancePc,
    this.majorArcmin,
    this.minorArcmin,
  }) : _apparentMagnitude = null,
       isPlanetary = false,
       distanceEarthRadii = null,
       _catalogVector = _unitVector(position);

  static (double, double, double) _unitVector(Equatorial position) {
    final a = _rad(position.ra);
    final d = _rad(position.dec);
    final cosD = math.cos(d);
    return (math.cos(a) * cosD, math.sin(a) * cosD, math.sin(d));
  }

  final String id;
  final String name;
  final String alias;
  final Equatorial position;

  /// Catalog magnitude for stars, rendering priority only for moving bodies.
  final double magnitude;
  final bool isPlanetary;
  final double? distanceEarthRadii;
  final String? deepSkyType;
  final double? distancePc;
  final double? majorArcmin, minorArcmin;
  final double? _apparentMagnitude;

  /// Modeled Earth-center range; no observer-location dependence.
  double? get distanceAu => distanceEarthRadii == null
      ? null
      : distanceEarthRadii! * _earthEquatorialRadiusKm / _kmPerAu;

  /// Modeled equatorial diameter at the Earth-center distance, excluding rings.
  double? get angularDiameterArcsec {
    final radius = _solarRadiiKm[id], distance = distanceEarthRadii;
    if (!isPlanetary || radius == null || distance == null) return null;
    return 7200 *
        _deg(math.asin(radius / (_earthEquatorialRadiusKm * distance)));
  }

  double? get apparentMagnitude => isPlanetary
      ? _apparentMagnitude
      : (magnitude.isFinite ? magnitude : null);
  final (double, double, double)? _catalogVector;
  bool get isDeepSky => deepSkyType != null;

  static SkyObject fromHyg(List<dynamic> row) => SkyObject._catalog(
    'hyg-${row[0]}',
    row[1] as String,
    (row[2] as String).isEmpty ? '' : 'HIP ${row[2]}',
    Equatorial((row[3] as num).toDouble(), (row[4] as num).toDouble()),
    (row[5] as num).toDouble(),
    distancePc: _optionalNumber(row, 6),
  );

  static SkyObject fromOpenNgc(List<dynamic> row) => SkyObject._catalog(
    'ngc-${row[0]}',
    row[1] as String,
    row[2] as String,
    Equatorial((row[3] as num).toDouble(), (row[4] as num).toDouble()),
    (row[5] as num?)?.toDouble() ?? double.infinity,
    deepSkyType: row[6] as String,
    majorArcmin: _optionalNumber(row, 7),
    minorArcmin: _optionalNumber(row, 8),
  );

  static double? _optionalNumber(List<dynamic> row, int index) =>
      row.length > index ? (row[index] as num?)?.toDouble() : null;
}

class SkyFrame {
  SkyFrame(this.instant, double latitude, double longitude)
    : _latitude = _rad(latitude),
      centuries = (julianDay(instant) - 2451545) / 36525,
      sidereal = wrapDegrees(_gmst(julianDay(instant)) + longitude) {
    final t = centuries;
    _ze = _rad((2306.2181 * t + .30188 * t * t + .017998 * t * t * t) / 3600);
    _z = _rad((2306.2181 * t + 1.09468 * t * t + .018203 * t * t * t) / 3600);
    _theta = _rad(
      (2004.3109 * t - .42665 * t * t - .041833 * t * t * t) / 3600,
    );
    _sinTheta = math.sin(_theta);
    _cosTheta = math.cos(_theta);
    _sinLat = math.sin(_latitude);
    _cosLat = math.cos(_latitude);
  }

  final DateTime instant;
  final double _latitude;
  final double centuries;
  final double sidereal;
  late final double _ze, _z, _theta, _sinTheta, _cosTheta, _sinLat, _cosLat;
  late final _observerRadius =
      1 / math.sqrt(1 - _earthEccentricitySquared * _sinLat * _sinLat);
  late final _observerNorth =
      -_observerRadius * _earthEccentricitySquared * _sinLat * _cosLat;
  late final _observerUp =
      _observerRadius * (1 - _earthEccentricitySquared * _sinLat * _sinLat);

  late final double _sinZe = math.sin(_ze);
  late final double _cosZe = math.cos(_ze);
  late final double _cosHourZero = math.cos(_rad(sidereal) - _z);
  late final double _sinHourZero = math.sin(_rad(sidereal) - _z);

  static double _gmst(double jd) {
    final d = jd - 2451545.0;
    final t = d / 36525.0;
    return 280.46061837 +
        360.98564736629 * d +
        .000387933 * t * t -
        t * t * t / 38710000;
  }

  // Mean equator/equinox of date from J2000 (IAU 1976). No apparent refraction.
  Equatorial ofDate(Equatorial j2000) {
    final a = _rad(j2000.ra) + _ze;
    final d = _rad(j2000.dec);
    final dCos = math.cos(d);
    final dSin = math.sin(d);
    final aCosDCos = math.cos(a) * dCos;
    final x = math.sin(a) * dCos;
    final y = aCosDCos * _cosTheta - dSin * _sinTheta;
    final z = aCosDCos * _sinTheta + dSin * _cosTheta;
    return Equatorial(
      wrapDegrees(_deg(math.atan2(x, y) + _z)),
      _deg(math.atan2(z, math.sqrt(x * x + y * y))),
    );
  }

  Horizon local(Equatorial equatorial, {double? distanceEarthRadii}) {
    final h = _rad(sidereal - equatorial.ra);
    final d = _rad(equatorial.dec);
    final dCos = math.cos(d);
    final dSin = math.sin(d);
    final dCosHCos = dCos * math.cos(h);
    final e = -dCos * math.sin(h);
    var n = dSin * _cosLat - dCosHCos * _sinLat;
    var u = dSin * _sinLat + dCosHCos * _cosLat;
    // WGS84 sea-level geodetic observer. Subtract the observer from the
    // geocentric vector before dividing by its norm (lunar parallax ~1°).
    if (distanceEarthRadii != null) {
      n -= _observerNorth / distanceEarthRadii;
      u -= _observerUp / distanceEarthRadii;
    }
    return _horizon(e, n, u);
  }

  static Horizon _horizon(double e, double n, double u) => Horizon(
    wrapDegrees(_deg(math.atan2(e, n))),
    _deg(math.atan2(u, math.sqrt(e * e + n * n))),
  );

  Equatorial equatorial(SkyObject object) =>
      object.isPlanetary && object.id == 'moon'
      ? object.position
      : ofDate(object.position);

  Horizon position(SkyObject object) =>
      local(equatorial(object), distanceEarthRadii: object.distanceEarthRadii);

  /// Rotate fixed J2000 catalog vectors directly into the local frame,
  /// without doing per-object inverse trig on every sky frame.
  SkyDirection direction(SkyObject object) {
    if (object._catalogVector case (final x, final y, final z)) {
      final precessionX = x * _cosZe - y * _sinZe;
      final equatorialX = precessionX * _cosTheta - z * _sinTheta;
      final equatorialY = x * _sinZe + y * _cosZe;
      final equatorialZ = precessionX * _sinTheta + z * _cosTheta;
      final meridian = equatorialX * _cosHourZero + equatorialY * _sinHourZero;
      return SkyDirection(
        equatorialY * _cosHourZero - equatorialX * _sinHourZero,
        equatorialZ * _cosLat - meridian * _sinLat,
        equatorialZ * _sinLat + meridian * _cosLat,
      );
    }
    return SkyDirection.fromHorizon(position(object));
  }

  /// Above-horizon helper for observing algorithms, not a map restriction.
  Horizon? visiblePosition(SkyObject object) {
    final vector = direction(object);
    if (vector.z < -1e-10) return null;
    if (vector.z > 1e-10 && vector.z < 1 - 1e-12) {
      return _horizon(vector.x, vector.y, vector.z);
    }
    final p = position(object);
    return p.alt >= 0 ? p : null;
  }

  bool get _hasSolarSystem =>
      instant.toUtc().year >= 1800 && instant.toUtc().year <= 2050;

  late final double _ttDays =
      julianDay(instant) - 2451545 + _deltaT(instant) / 86400;
  late final _earth = heliocentricPlanet('earth', _ttDays);

  late final SkyObject? _sun = _hasSolarSystem ? _makeSun() : null;

  SkyObject _makeSun() {
    final vector = _earth.scale(-1);
    final range = vector.length;
    return SkyObject(
      'sun',
      'Sun',
      '',
      _equatorialVector(vector),
      -26,
      isPlanetary: true,
      distanceEarthRadii: _toEarthRadii(range),
      apparentMagnitude: -26.76 + _distanceMagnitude(range),
    );
  }

  /// The same approximate Sun as [solarSystem] without calculating planets.
  SkyObject? sun() => _sun;

  SkyObject _makeMoon(SkyObject sun) {
    final (position, radiusEarthRadii) = _lunarGeometry(_ttDays);
    final moonRange = radiusEarthRadii * _earthEquatorialRadiusKm / _kmPerAu;
    final moonToEarth = _equatorialCartesian(position, -moonRange);
    final moonToSun = _equatorialCartesian(
      ofDate(sun.position),
      sun.distanceAu!,
    ).minus(moonToEarth.scale(-1));
    final phase = _angle(moonToEarth, moonToSun);
    // Krisciunas & Schaefer 1991, Eq. 9; avoid near-new extrapolation.
    final phase2 = phase * phase;
    final magnitude = phase > 170
        ? null
        : -12.73 +
              .026 * phase +
              4e-9 * phase2 * phase2 +
              _distanceMagnitude(
                moonToSun.length * moonRange * _kmPerAu / 385000.6,
              );
    return SkyObject(
      'moon',
      'Moon',
      'Luna',
      position,
      -12,
      isPlanetary: true,
      distanceEarthRadii: radiusEarthRadii,
      apparentMagnitude: magnitude,
    );
  }

  SkyObject _makePlanet(String id) {
    var planet = heliocentricPlanet(id, _ttDays);
    // Iterate for retarded target position while holding Earth at reception.
    // For this chart the remaining barycentric light-time terms are negligible.
    for (var i = 0; i < 2; i++) {
      final lightDays = planet.minus(_earth).length / 173.1446326846693;
      planet = heliocentricPlanet(id, _ttDays - lightDays);
    }
    final fromEarth = planet.minus(_earth);
    final distance = fromEarth.length;
    final phase = _angle(fromEarth, planet);
    final brightness = _planetMagnitude(id, phase, planet, fromEarth, _ttDays);
    return SkyObject(
      id,
      id[0].toUpperCase() + id.substring(1),
      '',
      _equatorialVector(fromEarth),
      0,
      isPlanetary: true,
      distanceEarthRadii: _toEarthRadii(distance),
      apparentMagnitude: brightness,
    );
  }

  late final List<SkyObject> _solarSystem = List.unmodifiable([
    if (_sun case final sun?) ...[
      sun,
      _makeMoon(sun),
      for (final id in solarPlanetIds) _makePlanet(id),
    ],
  ]);

  List<SkyObject> solarSystem() => _solarSystem;
}

// Astronomical unit and Sun radius: IAU 2012 B2 / IAU 2015 B3.
// WGS84 sea-level Earth figure; planetary equatorial radii from NASA/JPL.
const _kmPerAu = 149597870.7;
const _earthEquatorialRadiusKm = 6378.137;
const _earthEccentricitySquared = .0066943799901413165;
const _solarRadiiKm = {
  'sun': 695700.0,
  'moon': 1738.1,
  'mercury': 2440.53,
  'venus': 6051.8,
  'mars': 3396.19,
  'jupiter': 71492.0,
  'saturn': 60268.0,
  'uranus': 25559.0,
  'neptune': 24764.0,
};

double _toEarthRadii(double au) => au * _kmPerAu / _earthEquatorialRadiusKm;
double _distanceMagnitude(double distanceProduct) =>
    5 * math.log(distanceProduct) / math.ln10;
double _angle(_Vector a, _Vector b) =>
    _deg(math.acos((a.dot(b) / (a.length * b.length)).clamp(-1, 1)));

typedef _Vector = (double, double, double);

extension on _Vector {
  double get length => math.sqrt(dot(this));
  double dot(_Vector other) => $1 * other.$1 + $2 * other.$2 + $3 * other.$3;
  _Vector minus(_Vector other) => ($1 - other.$1, $2 - other.$2, $3 - other.$3);
  _Vector scale(double factor) => ($1 * factor, $2 * factor, $3 * factor);
}

_Vector _equatorialCartesian(Equatorial position, double range) {
  final a = _rad(position.ra), d = _rad(position.dec), xy = range * math.cos(d);
  return (xy * math.cos(a), xy * math.sin(a), range * math.sin(d));
}

Equatorial _equatorialVector(_Vector vector) {
  final (x, y, z) = vector;
  return Equatorial(
    wrapDegrees(_deg(math.atan2(y, x))),
    _deg(math.atan2(z, math.sqrt(x * x + y * y))),
  );
}

double _polynomial(double x, List<double> coefficients) {
  var value = 0.0;
  for (var i = coefficients.length - 1; i >= 0; i--) {
    value = value * x + coefficients[i];
  }
  return value;
}

// Espenak and Meeus, https://eclipse.gsfc.nasa.gov/SEcat5/deltatpoly.html.
// The chart treats its UTC-like timestamp as UT1; these polynomials estimate
// the terrestrial-time offset. Modern IERS corrections are not fetched.
double _deltaT(DateTime instant) {
  final utc = instant.toUtc();
  final epoch = DateTime.utc(utc.year);
  final y =
      utc.year +
      utc.difference(epoch).inMicroseconds /
          DateTime.utc(utc.year + 1).difference(epoch).inMicroseconds;
  if (y < 1860) {
    return _polynomial(y - 1800, const [
      13.72,
      -.332447,
      .0068612,
      .0041116,
      -.00037436,
      .0000121272,
      -.0000001699,
      .000000000875,
    ]);
  }
  if (y < 1900) {
    return _polynomial(y - 1860, const [
      7.62,
      .5737,
      -.251754,
      .01680668,
      -.0004473624,
      1 / 233174,
    ]);
  }
  if (y < 1920) {
    return _polynomial(y - 1900, const [
      -2.79,
      1.494119,
      -.0598939,
      .0061966,
      -.000197,
    ]);
  }
  if (y < 1941) {
    return _polynomial(y - 1920, const [21.20, .84493, -.076100, .0020936]);
  }
  if (y < 1961) {
    return _polynomial(y - 1950, const [29.07, .407, -1 / 233, 1 / 2547]);
  }
  if (y < 1986) {
    return _polynomial(y - 1975, const [45.45, 1.067, -1 / 260, -1 / 718]);
  }
  if (y < 2005) {
    return _polynomial(y - 2000, const [
      63.86,
      .3345,
      -.060374,
      .0017275,
      .000651814,
      .00002373599,
    ]);
  }
  if (y < 2050) return _polynomial(y - 2000, const [62.92, .32217, .005589]);
  final u = (y - 1820) / 100;
  return -20 + 32 * u * u - .5628 * (2150 - y);
}

// Mallama & Hilton 2018. Observer-independent visual estimate: does not
// account for extinction, eclipses, or rotational and seasonal terms of Mars.
double? _planetMagnitude(
  String id,
  double phase,
  _Vector planet,
  _Vector fromEarth,
  double ttDays,
) {
  final distanceTerm = _distanceMagnitude(planet.length * fromEarth.length);
  final phase2 = phase * phase;
  final centuries = ttDays / 36525;
  final double? intrinsic = switch (id) {
    'mercury' when phase >= 2.1 && phase <= 169.5 => _polynomial(phase, const [
      -.613,
      .063280,
      -.0016336,
      .000033644,
      -.00000034265,
      .0000000016893,
      -.0000000000030334,
    ]),
    'venus' when phase <= 163.7 => _polynomial(phase, const [
      -4.384,
      -.001044,
      .0003687,
      -.000002814,
      .000000008938,
    ]),
    'venus' when phase < 179 => _polynomial(phase, const [
      236.05828,
      -2.81914,
      .00839034,
    ]),
    'mars' =>
      phase <= 50
          ? -1.601 + .02267 * phase - .0001302 * phase2
          : -.367 - .02573 * phase + .0003445 * phase2,
    'jupiter' => -9.395 - .00037 * phase + .000616 * phase2,
    'saturn' when phase <= 6.5 => _saturnMagnitude(
      phase,
      planet,
      fromEarth,
      centuries,
    ),
    'uranus' => -7.110 - .00084 * _uranusSubLatitude(planet, fromEarth),
    'neptune' =>
      ttDays > 0 ? -7.00 : -6.89 - .0054 * (ttDays / 365.25 + 20).clamp(0, 20),
    _ => null,
  };
  return intrinsic == null ? null : intrinsic + distanceTerm;
}

double _ringLatitude(_Vector vector, _Vector pole) =>
    _deg(math.asin((vector.dot(pole) / vector.length).clamp(-1, 1)));

double _saturnMagnitude(
  double phase,
  _Vector planet,
  _Vector fromEarth,
  double t,
) {
  // IAU rotational pole, equatorial J2000 axes. Both vectors are reversed
  // relative to the directions from Saturn, which does not change β.
  final pole = _equatorialCartesian(
    Equatorial(40.589 - .036 * t, 83.537 - .004 * t),
    1,
  );
  final product = _ringLatitude(planet, pole) * _ringLatitude(fromEarth, pole);
  final sinTilt = product > 0 ? math.sin(_rad(math.sqrt(product))) : 0.0;
  return -8.914 -
      1.825 * sinTilt +
      .026 * phase -
      .378 * sinTilt * math.exp(-2.25 * phase);
}

double _uranusSubLatitude(_Vector planet, _Vector fromEarth) {
  final pole = _equatorialCartesian(const Equatorial(257.311, -15.175), 1);
  return (_ringLatitude(planet, pole).abs() +
          _ringLatitude(fromEarth, pole).abs()) /
      2;
}

// IAU 2006 mean obliquity, arcseconds, for ecliptic-to-equatorial of date.
(Equatorial, double) _lunarGeometry(double ttDays) {
  final (lon, lat, distance) = lunarEcliptic(ttDays);
  final obliquity = _rad(
    _polynomial(ttDays / 36525, const [
          84381.406,
          -46.836769,
          -.0001831,
          .00200340,
          -.000000576,
          -.0000000434,
        ]) /
        3600,
  );
  final x = math.cos(lat) * math.cos(lon);
  final y = math.cos(lat) * math.sin(lon);
  final z = math.sin(lat);
  return (
    _equatorialVector((
      x,
      y * math.cos(obliquity) - z * math.sin(obliquity),
      y * math.sin(obliquity) + z * math.cos(obliquity),
    )),
    distance,
  );
}
