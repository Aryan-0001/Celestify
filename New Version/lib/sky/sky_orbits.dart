import 'dart:math' as math;

import 'package:satellite_observer/satellite_observer.dart' as sgp4;

import 'sky_math.dart';
import 'sky_orbits_samples.dart';

const _auKm = 149597870.7;
const _equatorialRadiusKm = 6378.137;
const _earthEccentricitySquared = .0066943799901413165;
const _radians = math.pi / 180;

enum SkyOrbitKind {
  satellite('Satellite'),
  asteroid('Asteroid'),
  comet('Comet');

  const SkyOrbitKind(this.label);
  final String label;
}

/// The geometric look direction and slant range from a sea-level observer.
/// Equatorial coordinates are topocentric, mean-of-date, in degrees.
class SkyOrbitPosition {
  const SkyOrbitPosition(this.horizon, this.equatorial, this.distanceKm);
  final Horizon horizon;
  final Equatorial equatorial;
  final double distanceKm;
}

/// A moving object with an explicitly time-limited offline data source.
class SkyOrbitTrack {
  SkyOrbitTrack._({
    required this.id,
    required this.name,
    required this.kind,
    required this.source,
    required this.sourceUrl,
    required this.epoch,
    required this.validFrom,
    required this.validThrough,
    this.tleText,
    sgp4.GpElements? elements,
    List<(double, double, double)>? samples,
  }) : _elements = elements,
       _samples = samples;

  static const issId = 'orbit-iss';
  static const hubbleId = 'orbit-hubble';
  static const issTleValidity = Duration(days: 3);
  static const issTleSourceUrl =
      'https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=TLE';
  static const minorBodySourceUrl = 'https://ssd.jpl.nasa.gov/horizons/';

  final String id;
  final String name;
  final SkyOrbitKind kind;
  String get classification =>
      id == 'orbit-ceres' ? 'Dwarf planet' : kind.label;
  final String source;
  final String sourceUrl;
  final DateTime epoch;
  final DateTime validFrom;
  final DateTime validThrough;
  final String? tleText;

  final sgp4.GpElements? _elements;
  final List<(double, double, double)>? _samples;
  sgp4.SatelliteObserver? _satelliteObserver;
  (double, double)? _satelliteSite;

  /// Parse an ISS (NORAD 25544) 2LE or 3LE paste.
  ///
  /// Rejects mismatched IDs, malformed or non-physical values, and bad TLE
  /// checksums. Source trust and freshness are separate: use a reputable
  /// current public TLE, and [positionAt] still enforces the age window.
  factory SkyOrbitTrack.parseTle(String text) {
    if (text.length > 512) {
      throw const FormatException('Paste one ISS two-line element set.');
    }
    final rows = text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (rows.length == 3 &&
        (rows.first.startsWith('1 ') || rows.first.startsWith('2 '))) {
      throw const FormatException('Paste one ISS two-line element set.');
    }
    if (rows.length != 2 && rows.length != 3) {
      throw const FormatException('Paste both ISS TLE lines.');
    }
    final l1 = rows[rows.length - 2], l2 = rows.last;
    if (l1.length != 69 ||
        l2.length != 69 ||
        !l1.startsWith('1 ') ||
        !l2.startsWith('2 ')) {
      throw const FormatException(
        'Both orbital-element lines must be 69 characters long.',
      );
    }
    if (l1.substring(2, 7) != '25544' || l2.substring(2, 7) != '25544') {
      throw const FormatException('Only ISS TLEs (NORAD 25544) are supported.');
    }
    if (!_tleChecksum(l1) || !_tleChecksum(l2)) {
      throw const FormatException(
        'TLE checksum failed. Copy both lines again.',
      );
    }
    try {
      final yearPart = int.parse(l1.substring(18, 20));
      final year = yearPart >= 57 ? 1900 + yearPart : 2000 + yearPart;
      final day = double.parse(l1.substring(20, 32));
      final len = DateTime.utc(year + 1).difference(DateTime.utc(year)).inDays;
      if (year < 1998 || !(day >= 1 && day < len + 1)) {
        throw const FormatException(
          'The TLE epoch date is not valid for the ISS.',
        );
      }
      final elements = sgp4.GpElements.fromTle(l1, l2, name: 'ISS');
      final inc = elements.inclinationRad / _radians;
      final meanMotion = elements.meanMotionRadPerMin * 1440 / (2 * math.pi);
      if (inc < 50 ||
          inc > 53 ||
          meanMotion < 14.5 ||
          meanMotion > 16.5 ||
          elements.eccentricity > .03 ||
          elements.bStar.abs() > .1) {
        throw const FormatException(
          'Those elements are not plausible for the ISS.',
        );
      }
      final normalized = 'ISS (ZARYA)\n$l1\n$l2';
      final isBundled = normalized == _bundledIssTle;
      return SkyOrbitTrack._(
        id: issId,
        name: 'International Space Station',
        kind: SkyOrbitKind.satellite,
        source: isBundled ? 'CelesTrak GP elements' : 'Imported ISS TLE',
        sourceUrl: issTleSourceUrl,
        epoch: elements.epoch,
        validFrom: elements.epoch.subtract(issTleValidity),
        validThrough: elements.epoch.add(issTleValidity),
        tleText: normalized,
        elements: elements,
      );
    } on sgp4.InvalidElementsException {
      throw const FormatException('The TLE contains invalid orbital elements.');
    }
  }

  static bool _tleChecksum(String line) {
    var total = 0;
    final units = line.codeUnits;
    for (var i = 0; i < 68; i++) {
      final code = units[i];
      if (code < 32 || code > 126) return false;
      if (code >= 48 && code <= 57) {
        total += code - 48;
      } else if (code == 45) {
        total++;
      }
    }
    return total % 10 == units[68] - 48;
  }

  factory SkyOrbitTrack._hubble() {
    const line1 =
        '1 20580U 90037B   26342.63579169  .00006644  00000+0  19785-3 0  9999';
    const line2 =
        '2 20580  28.4750 326.6686 0001776 286.9990  73.0412 15.32559497815342';
    if (!_tleChecksum(line1) || !_tleChecksum(line2)) {
      throw const FormatException('Invalid bundled Hubble TLE checksum.');
    }
    final elements = sgp4.GpElements.fromTle(line1, line2, name: 'Hubble');
    return SkyOrbitTrack._(
      id: hubbleId,
      name: 'Hubble Space Telescope',
      kind: SkyOrbitKind.satellite,
      source: 'CelesTrak GP elements',
      sourceUrl:
          'https://celestrak.org/NORAD/elements/gp.php?CATNR=20580&FORMAT=TLE',
      epoch: elements.epoch,
      validFrom: elements.epoch.subtract(issTleValidity),
      validThrough: elements.epoch.add(issTleValidity),
      elements: elements,
    );
  }

  factory SkyOrbitTrack._minor(
    String id,
    String name,
    SkyOrbitKind kind,
    List<(double, double, double)> samples,
  ) {
    final first = DateTime.utc(2026, 11, 10);
    return SkyOrbitTrack._(
      id: id,
      name: name,
      kind: kind,
      source: 'NASA/JPL Horizons',
      sourceUrl: minorBodySourceUrl,
      epoch: first,
      validFrom: first,
      validThrough: first.add(Duration(days: samples.length - 1)),
      samples: samples,
    );
  }

  bool isValidAt(DateTime utc) =>
      !utc.isBefore(validFrom) && !utc.isAfter(validThrough);

  SkyOrbitPosition? positionAt(
    DateTime utc,
    double latitude,
    double longitude,
  ) {
    if (!isValidAt(utc) ||
        !(latitude >= -90 && latitude <= 90) ||
        !(longitude >= -180 && longitude <= 180)) {
      return null;
    }
    utc = utc.toUtc();
    final frame = SkyFrame(utc, latitude, longitude);
    if (_elements case final elements?) {
      try {
        if (_satelliteSite != (latitude, longitude) ||
            _satelliteObserver == null) {
          _satelliteObserver = sgp4.SatelliteObserver(
            elements: elements,
            observer: sgp4.Observer(
              latitudeDeg: latitude,
              longitudeDeg: longitude,
            ),
          );
          _satelliteSite = (latitude, longitude);
        }
        final result = _satelliteObserver!.lookAngleAt(utc);
        final h = Horizon(result.azimuthDeg, result.elevationDeg);
        return SkyOrbitPosition(
          h,
          _fromHorizon(h, latitude, frame.sidereal),
          result.rangeKm,
        );
      } on sgp4.SatelliteObserverException {
        return null;
      }
    }

    final s = _samples!;
    final day =
        utc.difference(epoch).inMicroseconds / Duration.microsecondsPerDay;
    final index = day.floor();
    final vector = index == s.length - 1
        ? s[index]
        : _cubic(
            s[math.max(0, index - 1)],
            s[index],
            s[index + 1],
            s[math.min(s.length - 1, index + 2)],
            day - index,
            first: index == 0,
            last: index == s.length - 2,
          );
    final (x, y, z) = vector;
    final distanceAu = math.sqrt(x * x + y * y + z * z);
    final eq = frame.ofDate(
      Equatorial(
        wrapDegrees(math.atan2(y, x) / _radians),
        math.atan2(z, math.sqrt(x * x + y * y)) / _radians,
      ),
    );
    final radiusKm = distanceAu * _auKm;
    final h = frame.local(
      eq,
      distanceEarthRadii: radiusKm / _equatorialRadiusKm,
    );
    final phi = latitude * _radians, hour = frame.sidereal * _radians;
    final sinPhi = math.sin(phi), cosPhi = math.cos(phi);
    final n =
        _equatorialRadiusKm /
        math.sqrt(1 - _earthEccentricitySquared * sinPhi * sinPhi);
    final obsX = n * cosPhi * math.cos(hour),
        obsY = n * cosPhi * math.sin(hour);
    final obsZ = n * (1 - _earthEccentricitySquared) * sinPhi;
    final a = eq.ra * _radians, d = eq.dec * _radians;
    final dx = radiusKm * math.cos(d) * math.cos(a) - obsX;
    final dy = radiusKm * math.cos(d) * math.sin(a) - obsY;
    final dz = radiusKm * math.sin(d) - obsZ;
    return SkyOrbitPosition(
      h,
      _fromHorizon(h, latitude, frame.sidereal),
      math.sqrt(dx * dx + dy * dy + dz * dz),
    );
  }
}

Equatorial _fromHorizon(Horizon horizon, double latitude, double sidereal) {
  final lat = latitude * _radians,
      alt = horizon.alt * _radians,
      az = horizon.az * _radians;
  final north = math.cos(alt) * math.cos(az),
      east = math.cos(alt) * math.sin(az),
      up = math.sin(alt);
  final sinDec = up * math.sin(lat) + north * math.cos(lat);
  final hour = math.atan2(-east, up * math.cos(lat) - north * math.sin(lat));
  return Equatorial(
    wrapDegrees(sidereal - hour / _radians),
    math.asin(sinDec.clamp(-1, 1)) / _radians,
  );
}

(double, double, double) _cubic(
  (double, double, double) a,
  (double, double, double) b,
  (double, double, double) c,
  (double, double, double) d,
  double t, {
  required bool first,
  required bool last,
}) {
  // Catmull-Rom interpolation, one-sided linear tangents at the two ends.
  double interpolate(double a, double b, double c, double d) {
    final m1 = (c - a) * (first ? 1 : .5);
    final m2 = (d - b) * (last ? 1 : .5);
    return b +
        t *
            (m1 +
                t * (3 * (c - b) - 2 * m1 - m2 + t * (2 * (b - c) + m1 + m2)));
  }

  return (
    interpolate(a.$1, b.$1, c.$1, d.$1),
    interpolate(a.$2, b.$2, c.$2, d.$2),
    interpolate(a.$3, b.$3, c.$3, d.$3),
  );
}

const _bundledIssTle =
    'ISS (ZARYA)\n'
    '1 25544U 98067A   26342.55151329  .00008727  00000+0  16183-3 0  9993\n'
    '2 25544  51.6297 157.1520 0007323 108.1896 251.9890 15.49790121598781';

final defaultSkyOrbits = List<SkyOrbitTrack>.unmodifiable([
  SkyOrbitTrack.parseTle(_bundledIssTle),
  SkyOrbitTrack._hubble(),
  SkyOrbitTrack._minor(
    'orbit-ceres',
    '1 Ceres',
    SkyOrbitKind.asteroid,
    ceresSamples,
  ),
  SkyOrbitTrack._minor(
    'orbit-vesta',
    '4 Vesta',
    SkyOrbitKind.asteroid,
    vestaSamples,
  ),
  SkyOrbitTrack._minor(
    'orbit-encke',
    'Comet 2P/Encke',
    SkyOrbitKind.comet,
    enckeSamples,
  ),
]);
