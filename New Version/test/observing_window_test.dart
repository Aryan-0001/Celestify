import 'dart:math' as math;

import 'package:celestify_features/sky/observing_window.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final start = DateTime.utc(2026, 12, 3);

  double minutes(DateTime time) =>
      time.difference(start).inMicroseconds / Duration.microsecondsPerMinute;

  test('finds analytic rise, culmination and set in chronological order', () {
    final w = scanAltitudeWindow(
      start,
      (t) => 50 * math.sin((minutes(t) - 180) * math.pi / 720),
    )!;
    expect(w.crossings.map((c) => c.kind), [
      CrossingKind.rise,
      CrossingKind.set,
    ]);
    expect(minutes(w.crossings.first.time), closeTo(180, .02));
    expect(minutes(w.crossings.last.time), closeTo(900, .02));
    expect(minutes(w.peak.time), closeTo(540, .04));
    expect(w.peak.altitude, closeTo(50, .001));
  });

  test('finds short grazing crossings between coarse samples', () {
    for (final peak in [3.77, 327.77, 1438.77]) {
      final w = scanAltitudeWindow(
        start,
        (t) => .2 - math.pow(minutes(t) - peak, 2).toDouble(),
      )!;
      expect(w.crossings.map((c) => c.kind), [
        CrossingKind.rise,
        CrossingKind.set,
      ]);
      expect(minutes(w.peak.time), closeTo(peak, .04));
      expect(
        minutes(w.crossings.first.time),
        closeTo(peak - math.sqrt(.2), .02),
      );
    }
  });

  test(
    'does not invent crossings for either tangent direction or flat data',
    () {
      for (final sign in [-1, 0, 1]) {
        final w = scanAltitudeWindow(
          start,
          (t) => sign * math.pow(minutes(t) - 270, 2).toDouble(),
        )!;
        expect(w.crossings, isEmpty, reason: 'sign $sign');
      }
    },
  );

  test('northern and southern poles give opposite outcomes for Polaris', () {
    const target = SkyObject(
      'polaris',
      'Polaris',
      '',
      Equatorial(37.95, 89.26),
      2,
    );
    final north = observingWindow(target, start, 90, 180)!;
    final south = observingWindow(target, start, -90, -180)!;
    expect(north.crossings, isEmpty);
    expect(south.crossings, isEmpty);
    expect(north.peak.altitude, greaterThan(88));
    expect(south.peak.altitude, lessThan(-88));
  });

  test('moving Moon crossings agree with positions on both sides', () {
    const latitude = 28.6139, longitude = 77.2090;
    SkyFrame frame(DateTime t) => SkyFrame(t, latitude, longitude);
    SkyObject moon(SkyFrame f) =>
        f.solarSystem().firstWhere((b) => b.id == 'moon');
    final window = observingWindow(
      moon(frame(start)),
      start,
      latitude,
      longitude,
    )!;
    expect(
      window.crossings.map((c) => c.kind).toSet(),
      CrossingKind.values.toSet(),
    );
    for (final c in window.crossings) {
      final before = frame(c.time.subtract(const Duration(minutes: 1)));
      final after = frame(c.time.add(const Duration(minutes: 1)));
      final rises = c.kind == CrossingKind.rise;
      expect(before.position(moon(before)).alt > 0, !rises);
      expect(after.position(moon(after)).alt > 0, rises);
    }
  });

  test('rejects unsupported ephemeris windows instead of freezing the Sun', () {
    final boundary = DateTime.utc(2050, 12, 31, 12);
    final sun = SkyFrame(boundary, 0, 0).solarSystem().first;
    expect(observingWindow(sun, boundary, 0, 0), isNull);
  });

  test('geometric schedules agree with JPL Horizons in three locations', () {
    // JPL Horizons observer ephemerides: 399 geodetic, zero elevation,
    // quantity 4 (airless topocentric AZ/EL) sampled every 5 minutes on
    // 2026-12-03 UTC. Interpolated crossings, not apparent sunrise times.
    const fixtures = [
      ('moon', 28.6139, 77.209, 483.983, 1267.651, 56.6069, CrossingKind.set),
      ('mars', -33.8688, 151.2093, 54.809, 843.039, 43.4788, CrossingKind.set),
      ('sun', 64.1466, -21.9426, 665.851, 928.836, 3.7057, CrossingKind.rise),
    ];
    for (final (id, latitude, longitude, first, second, peak, kind)
        in fixtures) {
      final body = SkyFrame(
        start,
        latitude,
        longitude,
      ).solarSystem().firstWhere((b) => b.id == id);
      final w = observingWindow(body, start, latitude, longitude)!;
      expect(w.crossings.length, 2, reason: id);
      expect(w.crossings.first.kind, kind);
      expect(w.crossings.last.kind, isNot(kind));
      expect(minutes(w.crossings.first.time), closeTo(first, 2), reason: id);
      expect(minutes(w.crossings.last.time), closeTo(second, 2), reason: id);
      expect(w.peak.altitude, closeTo(peak, .15), reason: id);
    }
  });
}
