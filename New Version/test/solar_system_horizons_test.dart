import 'dart:io';
import 'dart:math' as math;

import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'all mapped bodies agree with sampled JPL Horizons airless positions',
    () {
      final fixtures = File(
        'test/fixtures/solar_horizons_topocentric.csv',
      ).readAsLinesSync().skip(1);
      final covered = <String, int>{};
      final frames = <(String, double, double), Map<String, SkyObject>>{};
      final epochSpan = <int>{};
      final sites = <(double, double)>{};
      for (final line in fixtures) {
        final fields = line.split(',');
        final (utc, latitude, longitude, id) = (
          fields[0],
          double.parse(fields[1]),
          double.parse(fields[2]),
          fields[3],
        );
        final instant = DateTime.parse(utc);
        final frame = SkyFrame(instant, latitude, longitude);
        final mapped = frames.putIfAbsent((utc, latitude, longitude), () {
          return {for (final body in frame.solarSystem()) body.id: body};
        });
        final body = mapped[id]!;
        final app = frame.direction(body);
        final reference = SkyDirection.fromHorizon(
          Horizon(double.parse(fields[4]), double.parse(fields[5])),
        );
        // Angular separation is stable across north and at near-zenith points,
        // where raw azimuth differences are not meaningful.
        final errorDeg =
            2 * math.asin((app - reference).length / 2) * 180 / math.pi;
        expect(
          errorDeg,
          lessThan(.015),
          reason: '$id $utc at $latitude,$longitude',
        );

        final topocentricRangeAu = double.parse(fields[7]);
        final distanceRelative = (body.distanceAu! / topocentricRangeAu - 1)
            .abs();
        // Our displayed values are geocentric; comparison site's parallax
        // changes lunar range by up to 1.8%, and planets/Sun far less.
        expect(
          distanceRelative,
          lessThan(id == 'moon' ? .02 : .002),
          reason: '$id distance $utc',
        );
        if (double.tryParse(fields[6]) case final angularArcsec?) {
          final sizeRelative = (body.angularDiameterArcsec! / angularArcsec - 1)
              .abs();
          expect(
            sizeRelative,
            lessThan(id == 'moon' ? .02 : .005),
            reason: '$id angular diameter $utc',
          );
        }

        if (double.tryParse(fields[8]) case final referenceMagnitude?) {
          if (body.apparentMagnitude case final modeledMagnitude?) {
            expect(
              modeledMagnitude,
              closeTo(referenceMagnitude, .15),
              reason: '$id visual magnitude $utc',
            );
          }
        }

        covered.update(id, (n) => n + 1, ifAbsent: () => 1);
        epochSpan.add(instant.year);
        sites.add((latitude, longitude));
      }
      expect(covered, {
        for (final id in const [
          'sun',
          'moon',
          'mercury',
          'venus',
          'mars',
          'jupiter',
          'saturn',
          'uranus',
          'neptune',
        ])
          id: 16,
      });
      expect(sites, hasLength(2));
      expect(epochSpan, containsAll([1800, 1900, 1950, 2000, 2026, 2050]));
      expect(frames, hasLength(16));
    },
  );

  test('moving profiles expose physical, phase-dependent metadata', () {
    final frame = SkyFrame(DateTime.utc(2026, 12, 3), 28.6667, 77.2167);
    final bodies = {for (final b in frame.solarSystem()) b.id: b};
    final sun = bodies['sun']!, moon = bodies['moon']!;
    expect(sun, same(frame.sun()));
    expect(sun.distanceAu, inInclusiveRange(.98, 1.02));
    expect(sun.angularDiameterArcsec, inInclusiveRange(1870, 1980));
    expect(sun.apparentMagnitude, inInclusiveRange(-26.9, -26.6));
    expect(moon.distanceAu, inInclusiveRange(.0023, .0028));
    expect(moon.angularDiameterArcsec, inInclusiveRange(1750, 2060));
    final newerMoon = SkyFrame(
      DateTime.utc(2026, 12, 9),
      28.6667,
      77.2167,
    ).solarSystem().singleWhere((b) => b.id == 'moon');
    expect(
      newerMoon.apparentMagnitude,
      anyOf(isNull, greaterThan(moon.apparentMagnitude!)),
    );
    expect(bodies['jupiter']!.apparentMagnitude, inInclusiveRange(-3.0, -1.4));
    expect(bodies['neptune']!.apparentMagnitude, inInclusiveRange(7.5, 8.2));
  });

  test(
    'Solar System availability stops at supported UTC calendar boundaries',
    () {
      final before = DateTime.utc(
        1800,
      ).subtract(const Duration(microseconds: 1));
      final after = DateTime.utc(2051);
      expect(SkyFrame(before, 0, 0).solarSystem(), isEmpty);
      expect(SkyFrame(before, 0, 0).sun(), isNull);
      expect(SkyFrame(DateTime.utc(1800), 0, 0).solarSystem(), hasLength(9));
      expect(
        SkyFrame(
          after.subtract(const Duration(microseconds: 1)),
          0,
          0,
        ).solarSystem(),
        hasLength(9),
      );
      expect(SkyFrame(after, 0, 0).solarSystem(), isEmpty);
      expect(SkyFrame(after, 0, 0).sun(), isNull);
    },
  );
}
