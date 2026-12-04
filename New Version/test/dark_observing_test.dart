import 'package:celestify_features/sky/observing_window.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

const sirius = SkyObject(
  'sirius',
  'Sirius',
  '',
  Equatorial(101.287, -16.716),
  -1.46,
);
const polaris = SkyObject(
  'polaris',
  'Polaris',
  '',
  Equatorial(37.95, 89.26),
  2,
);

void main() {
  test('Delhi observing intervals satisfy both altitude and darkness', () {
    final start = DateTime.utc(2026, 12, 4, 12);
    const lat = 28.6139, lon = 77.209;
    final end = start.add(const Duration(hours: 24));
    final plan = observingWindow(sirius, start, lat, lon)!;
    final periods = plan.darkPeriods!;
    expect(periods, isNotEmpty);

    // Check the refined endpoints and independently sample every minute
    // across the day, not just at the planner's ten-minute scan steps.
    (double, double) altitudes(DateTime time) {
      final frame = SkyFrame(time, lat, lon);
      return (frame.position(sirius).alt, frame.position(frame.sun()!).alt);
    }

    for (final period in periods) {
      expect(period.start.isBefore(start), isFalse);
      expect(period.end.isAfter(end), isFalse);
      expect(period.end.isAfter(period.start), isTrue);
      for (final boundary in [period.start, period.end]) {
        if (boundary == start || boundary == end) continue;
        final (object, sun) = altitudes(boundary);
        expect(object.abs() < .02 || (sun + 18).abs() < .02, isTrue);
      }
    }
    for (var i = 0; i < 1440; i++) {
      final time = start.add(Duration(minutes: i));
      final (object, sun) = altitudes(time);
      if (object.abs() < .02 || (sun + 18).abs() < .02) continue;
      final reported = periods.any(
        (p) => p.start.isBefore(time) && p.end.isAfter(time),
      );
      expect(reported, object > 0 && sun < -18, reason: time.toString());
    }
  });

  test('polar summer, polar winter, and a daytime Sun stay distinct', () {
    final summer = DateTime.utc(2026, 6, 21);
    final winter = DateTime.utc(2026, 12, 21);
    final summerPlan = observingWindow(polaris, summer, 89, 0)!;
    expect(summerPlan.peak.altitude, greaterThan(0));
    expect(summerPlan.darkPeriods, isEmpty);
    expect(observingWindow(polaris, winter, 89, 0)!.darkPeriods, [
      (start: winter, end: winter.add(const Duration(hours: 24))),
    ]);
    final solarTarget = SkyFrame(winter, 28.6, 77.2).sun()!;
    expect(
      observingWindow(solarTarget, winter, 28.6, 77.2)!.darkPeriods,
      isEmpty,
    );
  });

  test('Delhi dark endpoints match the JPL Horizons solar fixture', () {
    // Horizons observer Sun (10), coord@399, geodetic 77.209,28.6139,0,
    // airless quantity 4, UTC, 5-minute steps. Linear interpolation across
    // the neighboring solar elevation samples at −18 degrees.
    // https://ssd-api.jpl.nasa.gov/doc/horizons.html
    final start = DateTime.utc(2026, 12, 4, 12);
    final period = observingWindow(
      polaris,
      start,
      28.6139,
      77.209,
    )!.darkPeriods!.single;
    final dusk = DateTime.utc(2026, 12, 4, 13, 17, 28);
    final dawn = DateTime.utc(2026, 12, 5, 0, 5, 34);
    expect(period.start.difference(dusk).inSeconds.abs(), lessThan(45));
    expect(period.end.difference(dawn).inSeconds.abs(), lessThan(45));
  });

  test(
    'moving Moon intervals match a direct scan across date and latitude',
    () {
      for (final (lat, lon) in [
        (-33.87, 151.21),
        (0.0, 179.8),
        (69.65, 18.96),
      ]) {
        for (final start in [
          DateTime.utc(2026, 12, 4, 22),
          DateTime.utc(2026, 6, 21),
        ]) {
          SkyObject moon(SkyFrame frame) =>
              frame.solarSystem().singleWhere((object) => object.id == 'moon');
          final target = moon(SkyFrame(start, lat, lon));
          final periods = observingWindow(
            target,
            start,
            lat,
            lon,
          )!.darkPeriods!;
          for (var minutes = 5; minutes < 1440; minutes += 5) {
            final time = start.add(Duration(minutes: minutes));
            final frame = SkyFrame(time, lat, lon);
            final moonAltitude = frame.position(moon(frame)).alt;
            final sunAltitude = frame.position(frame.sun()!).alt;
            if (moonAltitude.abs() < .02 || (sunAltitude + 18).abs() < .02)
              continue;
            expect(
              periods.any((p) => time.isAfter(p.start) && time.isBefore(p.end)),
              moonAltitude > 0 && sunAltitude < -18,
              reason: '$lat,$lon at $time',
            );
          }
        }
      }
    },
  );

  test('darkness is unavailable when the solar model ends during the plan', () {
    final start = DateTime.utc(2050, 12, 31, 23);
    final plan = observingWindow(polaris, start, 28.6, 77.2)!;
    expect(plan.peak.altitude, greaterThan(0));
    expect(plan.darkPeriods, isNull);
    expect(SkyFrame(DateTime.utc(2051), 0, 0).sun(), isNull);
  });

  test('the planner uses the exact Sun already shown by Sky', () {
    final frame = SkyFrame(DateTime.utc(2026, 12, 4, 16), 28.6, 77.2);
    final p = frame.position(frame.sun()!);
    final q = frame.position(frame.solarSystem().first);
    expect(p.az, q.az);
    expect(p.alt, q.alt);
  });
}
