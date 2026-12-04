import 'dart:convert';
import 'dart:io';

import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void matchesReference(SkyFrame frame, SkyObject object) {
    final expected = frame.position(object);
    final actual = frame.visiblePosition(object);
    if (expected.alt < 0) {
      expect(actual, isNull, reason: object.id);
      return;
    }
    expect(actual, isNotNull, reason: object.id);
    expect(actual!.alt, closeTo(expected.alt, 1e-8), reason: object.id);
    final azError = ((actual.az - expected.az + 540) % 360 - 180).abs();
    expect(azError, lessThan(1e-8), reason: object.id);
  }

  test('chart projection matches the reference for both real catalogs', () {
    List<List<dynamic>> rows(String name) =>
        (jsonDecode(File('assets/$name.json').readAsStringSync()) as List)
            .cast<List<dynamic>>();

    final objects = [
      ...rows('sky_stars').map(SkyObject.fromHyg),
      ...rows('sky_deep_sky').map(SkyObject.fromOpenNgc),
    ];
    final now = DateTime.utc(2026, 12, 4, 9);
    final frames = [
      SkyFrame(now, 28.6139, 77.209),
      SkyFrame(now.add(const Duration(seconds: 1)), 28.6139, 77.209),
      SkyFrame(now.add(const Duration(hours: 11)), -33.87, 151.21),
      SkyFrame(now, 90, -180),
      SkyFrame(DateTime.utc(2049, 6, 21), -90, 180),
    ];
    for (final frame in frames) {
      for (final object in objects) {
        matchesReference(frame, object);
      }
      for (final body in frame.solarSystem()) {
        matchesReference(frame, body);
      }
    }
  });

  test('horizon crossing and zenith use the general transform at edges', () {
    final frame = SkyFrame(DateTime.utc(2000, 1, 1, 12), 0, 0);
    SkyObject star(double offset) => SkyObject.fromHyg([
      1,
      'Test star',
      '',
      wrapDegrees(frame.sidereal + offset),
      0.0,
      5.8,
    ]);
    expect(frame.visiblePosition(star(89.999999999)), isNotNull);
    expect(frame.visiblePosition(star(90.000000001)), isNull);
    for (final offset in [0.0, 0.000001, 90.0, -90.0, 180.0]) {
      matchesReference(frame, star(offset));
    }
  });
}
