import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:celestify_features/sky/sky_math.dart';

void main() {
  test('distinguishes daylight and each twilight phase at boundaries', () {
    expect(skyLight(0), SkyLight.daylight);
    expect(skyLight(-.001), SkyLight.civilTwilight);
    expect(skyLight(-6), SkyLight.civilTwilight);
    expect(skyLight(-6.001), SkyLight.nauticalTwilight);
    expect(skyLight(-12), SkyLight.nauticalTwilight);
    expect(skyLight(-12.001), SkyLight.astronomicalTwilight);
    expect(skyLight(-18), SkyLight.astronomicalTwilight);
    expect(skyLight(-18.001), SkyLight.night);
  });

  test('J2000, longitude and horizon conventions', () {
    final epoch = DateTime.utc(2000, 1, 1, 12);
    expect(julianDay(epoch), 2451545);
    final f = SkyFrame(epoch, 0, 0);
    expect(f.sidereal, closeTo(280.46061837, 1e-8));
    expect(f.local(Equatorial(f.sidereal, 0)).alt, closeTo(90, 1e-9));
    final east = f.local(Equatorial(f.sidereal + 90, 0));
    expect(east.alt, closeTo(0, 1e-9));
    expect(east.az, closeTo(90, 1e-9));
    expect(f.local(Equatorial(f.sidereal - 90, 0)).az, closeTo(270, 1e-9));
    expect(SkyFrame(epoch, 0, 77).sidereal, closeTo(357.46061837, 1e-8));
    expect(
      SkyFrame(epoch.add(const Duration(seconds: 1)), 0, 0).sidereal -
          f.sidereal,
      closeTo(360.98564736629 / 86400, 1e-7),
    );
    final p = f.ofDate(const Equatorial(80, -25));
    expect(p.ra, closeTo(80, 1e-9));
    expect(p.dec, closeTo(-25, 1e-9));
  });

  test(
    'sun, moon and Mars agree with JPL Horizons topocentric airless fixture',
    () {
      // https://ssd-api.jpl.nasa.gov/doc/horizons.html
      // COMMAND 10/301/499; observer coord@399 77.209,28.6139,0;
      // UTC 2026-Dec-03 12:00; quantity 4; airless. Tuple = (az, alt).
      final frame = SkyFrame(DateTime.utc(2026, 12, 3, 12), 28.6139, 77.209);
      final bodies = {for (final body in frame.solarSystem()) body.id: body};
      expect(bodies.length, 9);
      const fixtures = {
        'sun': (245.802276, -2.063250),
        'moon': (294.992859, -49.426249),
        'mars': (350.990145, -48.283914),
      };
      for (final pair in fixtures.entries) {
        final p = frame.position(bodies[pair.key]!);
        expect(p.az, closeTo(pair.value.$1, .08), reason: pair.key);
        expect(p.alt, closeTo(pair.value.$2, .08), reason: pair.key);
      }
      expect(SkyFrame(DateTime.utc(2051), 0, 0).solarSystem(), isEmpty);
    },
  );

  test('bundled HYG catalog contains real stars only and unique IDs', () {
    final rows =
        jsonDecode(File('assets/sky_stars.json').readAsStringSync()) as List;
    final stars = rows
        .map((r) => SkyObject.fromHyg(r as List<dynamic>))
        .toList();
    expect(stars, hasLength(15598));
    expect({for (final star in stars) star.id}, hasLength(15598));
    expect(
      stars.every(
        (star) =>
            !star.isPlanetary &&
            star.magnitude <= 7.0 &&
            star.position.ra >= 0 &&
            star.position.ra < 360 &&
            star.position.dec.abs() <= 90,
      ),
      isTrue,
    );
    final sirius = stars.singleWhere((star) => star.name == 'Sirius');
    expect(sirius.position.ra, closeTo(101.287, .005));
    expect(sirius.position.dec, closeTo(-16.716, .005));
    expect(sirius.alias, 'HIP 32349');
  });

  test('OpenNGC includes authentic Messier coordinates and unique IDs', () {
    final rows =
        jsonDecode(File('assets/sky_deep_sky.json').readAsStringSync()) as List;
    final objects = rows
        .map((r) => SkyObject.fromOpenNgc(r as List<dynamic>))
        .toList();
    expect(objects, hasLength(12159));
    expect({for (final object in objects) object.id}, hasLength(12159));
    final m31 = objects.singleWhere((object) => object.id == 'ngc-NGC224');
    expect(m31.alias, contains('M31'));
    expect(m31.deepSkyType, 'Galaxy');
    expect(m31.position.ra, closeTo(10.68479, .0001));
    expect(m31.position.dec, closeTo(41.26906, .0001));
  });
}
