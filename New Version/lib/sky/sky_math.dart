import 'dart:math' as math;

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
  }) : _catalogVector = null;

  SkyObject._catalog(
    this.id,
    this.name,
    this.alias,
    this.position,
    this.magnitude, {
    this.deepSkyType,
  }) : isPlanetary = false,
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
  final (double, double, double)? _catalogVector;
  bool get isDeepSky => deepSkyType != null;

  static SkyObject fromHyg(List<dynamic> row) => SkyObject._catalog(
    'hyg-${row[0]}',
    row[1] as String,
    (row[2] as String).isEmpty ? '' : 'HIP ${row[2]}',
    Equatorial((row[3] as num).toDouble(), (row[4] as num).toDouble()),
    (row[5] as num).toDouble(),
  );

  static SkyObject fromOpenNgc(List<dynamic> row) => SkyObject._catalog(
    'ngc-${row[0]}',
    row[1] as String,
    row[2] as String,
    Equatorial((row[3] as num).toDouble(), (row[4] as num).toDouble()),
    (row[5] as num?)?.toDouble() ?? double.infinity,
    deepSkyType: row[6] as String,
  );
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
    final n = dSin * _cosLat - dCosHCos * _sinLat;
    var u = dSin * _sinLat + dCosHCos * _cosLat;
    // Observer assumed at sea level on a spherical Earth. Correct parallax
    // in the radial direction; most important for the nearby Moon.
    if (distanceEarthRadii != null) u -= 1 / distanceEarthRadii;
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

  bool get _hasSolarSystem => instant.year >= 1800 && instant.year <= 2050;

  SkyObject _sunFromEarth((double, double, double) earth) => SkyObject(
    'sun',
    'Sun',
    '',
    _vectorToEq(-earth.$1, -earth.$2, -earth.$3),
    -26,
    isPlanetary: true,
  );

  /// The same approximate Sun as [solarSystem] without calculating planets.
  SkyObject? sun() => _hasSolarSystem
      ? _sunFromEarth(_orbits['Earth']!.vector(centuries))
      : null;

  List<SkyObject> solarSystem() {
    if (!_hasSolarSystem) return [];
    final earth = _orbits['Earth']!.vector(centuries);
    final list = <SkyObject>[_sunFromEarth(earth), _moon(julianDay(instant))];
    for (final entry in _orbits.entries) {
      if (entry.key == 'Earth') continue;
      final p = entry.value.vector(centuries);
      list.add(
        SkyObject(
          entry.key.toLowerCase(),
          entry.key,
          '',
          _vectorToEq(p.$1 - earth.$1, p.$2 - earth.$2, p.$3 - earth.$3),
          0,
          isPlanetary: true,
        ),
      );
    }
    return list;
  }
}

Equatorial _vectorToEq(
  double x,
  double y,
  double z, {
  double obliquity = 23.43928,
}) {
  final ep = _rad(obliquity);
  final q = y * math.cos(ep) - z * math.sin(ep);
  final r = y * math.sin(ep) + z * math.cos(ep);
  return Equatorial(
    wrapDegrees(_deg(math.atan2(q, x))),
    _deg(math.atan2(r, math.sqrt(x * x + q * q))),
  );
}

double _eccentric(double m, double e) {
  var v = m;
  for (int i = 0; i < 9; i++) {
    final step = (v - e * math.sin(v) - m) / (1 - e * math.cos(v));
    v -= step;
    if (step.abs() < 1e-13) break;
  }
  return v;
}

class _Orbit {
  const _Orbit(this.base, this.rate);
  final List<double> base, rate;
  (double, double, double) vector(double t) {
    double v(int index) => base[index] + rate[index] * t;
    final a = v(0), e = v(1), i = _rad(v(2)), node = _rad(v(5));
    final w = _rad(v(4) - v(5));
    final m = _rad(wrapDegrees(v(3) - v(4) + 180) - 180);
    final ecc = _eccentric(m, e);
    final x = a * (math.cos(ecc) - e),
        y = a * math.sqrt(1 - e * e) * math.sin(ecc);
    final u = x * math.cos(w) - y * math.sin(w),
        p = x * math.sin(w) + y * math.cos(w);
    return (
      u * math.cos(node) - p * math.cos(i) * math.sin(node),
      u * math.sin(node) + p * math.cos(i) * math.cos(node),
      p * math.sin(i),
    );
  }
}

// JPL Table 1: 1800 to 2050. Approximation: UTC for ephemeris time, EM
// barycenter for Earth center, no light-time or annual aberration correction.
// https://ssd.jpl.nasa.gov/planets/approx_pos.html
const _orbits = <String, _Orbit>{
  'Mercury': _Orbit(
    [.38709927, .20563593, 7.00497902, 252.25032350, 77.45779628, 48.33076593],
    [.00000037, .00001906, -.00594749, 149472.67411175, .16047689, -.12534081],
  ),
  'Venus': _Orbit(
    [.72333566, .00677672, 3.39467605, 181.97909950, 131.60246718, 76.67984255],
    [.00000390, -.00004107, -.00078890, 58517.81538729, .00268329, -.27769418],
  ),
  'Earth': _Orbit(
    [1.00000261, .01671123, -.00001531, 100.46457166, 102.93768193, 0],
    [.00000562, -.00004392, -.01294668, 35999.37244981, .32327364, 0],
  ),
  'Mars': _Orbit(
    [1.52371034, .09339410, 1.84969142, -4.55343205, -23.94362959, 49.55953891],
    [.00001847, .00007882, -.00813131, 19140.30268499, .44441088, -.29257343],
  ),
  'Jupiter': _Orbit(
    [5.20288700, .04838624, 1.30439695, 34.39644051, 14.72847983, 100.47390909],
    [-.00011607, -.00013253, -.00183714, 3034.74612775, .21252668, .20469106],
  ),
  'Saturn': _Orbit(
    [9.53667594, .05386179, 2.48599187, 49.95424423, 92.59887831, 113.66242448],
    [-.00125060, -.00050991, .00193609, 1222.49362201, -.41897216, -.28867794],
  ),
  'Uranus': _Orbit(
    [
      19.18916464,
      .04725744,
      .77263783,
      313.23810451,
      170.95427630,
      74.01692503,
    ],
    [-.00196176, -.00004397, -.00242939, 428.48202785, .40805281, .04240589],
  ),
  'Neptune': _Orbit(
    [
      30.06992276,
      .00859048,
      1.77004347,
      -55.12002969,
      44.96476227,
      131.78422574,
    ],
    [.00026291, .00005105, .00035372, 218.45945325, -.32241464, -.00508664],
  ),
};

// Low-precision lunar elements and dominant perturbations, Paul Schlyter,
// https://stjarnhimlen.se/comp/ppcomp.html (sections 4, 9 and 12).
SkyObject _moon(double jd) {
  final d = jd - 2451543.5;
  final node = wrapDegrees(125.1228 - .0529538083 * d);
  final w = wrapDegrees(318.0634 + .1643573223 * d);
  final m = wrapDegrees(115.3654 + 13.0649929509 * d);
  final ms = wrapDegrees(356.0470 + .9856002585 * d);
  final ls = ms + 282.9404 + 4.70935e-5 * d;
  final lm = m + w + node, elong = lm - ls, f = lm - node;
  final p = _Orbit(
    [60.2666, .0549, 5.1454, lm, w + node, node],
    [0, 0, 0, 0, 0, 0],
  ).vector(0);
  double sin(double v) => math.sin(_rad(v));
  double cos(double v) => math.cos(_rad(v));
  final xy = math.sqrt(p.$1 * p.$1 + p.$2 * p.$2);
  final lon =
      _deg(math.atan2(p.$2, p.$1)) -
      1.274 * sin(m - 2 * elong) +
      .658 * sin(2 * elong) -
      .186 * sin(ms) -
      .059 * sin(2 * m - 2 * elong) -
      .057 * sin(m - 2 * elong + ms) +
      .053 * sin(m + 2 * elong) +
      .046 * sin(2 * elong - ms) +
      .041 * sin(m - ms) -
      .035 * sin(elong) -
      .031 * sin(m + ms) -
      .015 * sin(2 * f - 2 * elong) +
      .011 * sin(m - 4 * elong);
  final lat =
      _deg(math.atan2(p.$3, xy)) -
      .173 * sin(f - 2 * elong) -
      .055 * sin(m - f - 2 * elong) -
      .046 * sin(m + f - 2 * elong) +
      .033 * sin(f + 2 * elong) +
      .017 * sin(2 * m + f);
  final radius =
      math.sqrt(xy * xy + p.$3 * p.$3) -
      .58 * cos(m - 2 * elong) -
      .46 * cos(2 * elong);
  final ep = 23.4393 - 3.563e-7 * d;
  return SkyObject(
    'moon',
    'Moon',
    'Luna',
    _vectorToEq(
      cos(lon) * cos(lat),
      sin(lon) * cos(lat),
      sin(lat),
      obliquity: ep,
    ),
    -12,
    isPlanetary: true,
    distanceEarthRadii: radius,
  );
}
