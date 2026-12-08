import 'dart:ui';

import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_coordinate_grid.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(390, 720);
  const labels = Rect.fromLTRB(25, 100, 365, 620);

  test('grid spans both sides and azimuth wraps through north', () {
    final curves = buildSkyCoordinateGrid(SkyCamera.home, size, labels);
    final heights = curves.where((c) => c.isAltitude).map((c) => c.degrees);
    final bearings = curves.where((c) => !c.isAltitude).map((c) => c.degrees);
    expect(heights.any((a) => a > 0), isTrue);
    expect(heights.any((a) => a < 0), isTrue);
    expect(heights, isNot(contains(0))); // The existing horizon draws zero.
    expect(bearings, contains(0));
    expect(bearings.any((a) => a > 330), isTrue);
    expect(curves.any((c) => c.label != null), isTrue);
  });

  test('close grid uses subdegree intervals without a dense line burst', () {
    final camera = SkyCamera.home
        .lookLevel(SkyDirection.fromHorizon(const Horizon(359.8, -19.2)))
        .withZoom(64);
    final curves = buildSkyCoordinateGrid(camera, size, labels);
    expect(curves.length, inInclusiveRange(4, 26));
    final heights = curves.where((c) => c.isAltitude).map((c) => c.degrees);
    expect(heights.any((a) => a < 0 && a != a.roundToDouble()), isTrue);
    expect(
      curves.where((c) => !c.isAltitude).map((c) => c.degrees),
      contains(0),
    );
  });

  test(
    'polar and rolled grids stay clipped and bounded at both zoom extremes',
    () {
      for (final tilt in [90.0, -90.0, 64.0]) {
        for (final zoom in [1.0, 64.0]) {
          final camera = SkyCamera.home
              .lookLevel(SkyDirection.fromHorizon(Horizon(23, tilt)))
              .withZoom(zoom)
              .alignScreenUp(const SkyDirection(1, 0, 0), 1);
          final curves = buildSkyCoordinateGrid(camera, size, labels);
          expect(curves, isNotEmpty);
          expect(curves.length, lessThan(35));
          for (final curve in curves) {
            final box = curve.path.getBounds();
            expect(box.isFinite, isTrue);
            expect(box.left, greaterThanOrEqualTo(-.01));
            expect(box.top, greaterThanOrEqualTo(-.01));
            expect(box.right, lessThanOrEqualTo(size.width + .01));
            expect(box.bottom, lessThanOrEqualTo(size.height + .01));
          }
        }
      }
    },
  );

  test('degree labels show signed altitude and normalized azimuth', () {
    expect(formatSkyGridAngle(-33.5, altitude: true), '−33°30′');
    expect(formatSkyGridAngle(40, altitude: true), '+40°');
    expect(formatSkyGridAngle(-15, altitude: false), '345°');
    expect(formatSkyGridAngle(360, altitude: false), '0°');
  });
}
