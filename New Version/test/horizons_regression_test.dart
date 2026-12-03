import 'dart:math' as math;

import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'planet chart agrees with independent JPL Horizons regression fixture',
    () {
      // Earth geocenter 500@399, astrometric ICRF RA/Dec in degrees,
      // observer quantities 1 at 2026-12-03 00:00 UTC. This tolerance checks
      // one fixture, not the model's maximum error over its full date range.
      const expected = {
        'mercury': (232.57996, -17.64024),
        'venus': (207.37270, -9.44747),
        'mars': (155.13563, 12.86862),
        'jupiter': (148.99475, 13.45001),
        'saturn': (8.00470, 0.64895),
        'uranus': (60.98091, 20.60993),
        'neptune': (1.71249, -0.78083),
      };
      final frame = SkyFrame(DateTime.utc(2026, 12, 3), 0, 0);
      final compared = <String>{};
      const radians = math.pi / 180;
      for (final body in frame.solarSystem()) {
        final reference = expected[body.id];
        if (reference == null) continue;
        final (ra, dec) = reference;
        final d1 = body.position.dec * radians;
        final d2 = dec * radians;
        final cosine =
            math.sin(d1) * math.sin(d2) +
            math.cos(d1) *
                math.cos(d2) *
                math.cos((body.position.ra - ra) * radians);
        final error = math.acos(cosine.clamp(-1, 1)) / radians;
        expect(error, lessThan(0.15), reason: body.name);
        compared.add(body.id);
      }
      expect(compared, expected.keys.toSet());
    },
  );
}
