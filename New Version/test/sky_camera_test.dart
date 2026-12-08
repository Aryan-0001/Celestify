import 'dart:ui';

import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = Size(390, 390);
  final center = size.center(Offset.zero);
  test(
    'centers every direction, including zenith, nadir and either side of north',
    () {
      var camera = SkyCamera.home;
      for (var alt = -90; alt <= 90; alt += 15) {
        for (final az in [0.0, 1.0, 45.0, 90.0, 180.0, 270.0, 359.0]) {
          final direction = SkyDirection.fromHorizon(
            Horizon(az, alt.toDouble()),
          );
          camera = camera.look(direction);
          final pixel = camera.project(direction, size)!;
          expect((pixel - center).distance, lessThan(1e-7));
          expect(camera.forward.dot(camera.right).abs(), lessThan(1e-10));
          expect(camera.forward.dot(camera.up).abs(), lessThan(1e-10));
          expect(camera.up.length, closeTo(1, 1e-10));
          expect(camera.project(direction * -1, size), isNull);
        }
      }
    },
  );

  test('diagonal pan and zoom keep the exact grabbed sky direction', () {
    final a = center + const Offset(-73, 60);
    final b = center + const Offset(84, -50);
    final start = SkyCamera.home.look(const SkyDirection(0, 0, -1));
    final grabbed = start.ray(a, size);
    final next = start.pan(a, b, size, targetZoom: 2);
    expect(next.zoom, 2);
    expect((next.project(grabbed, size)! - b).distance, lessThan(1e-8));
  });

  test('aim interpolation crosses the seam by the short arc', () {
    final from = SkyDirection.fromHorizon(const Horizon(359, -20));
    final to = SkyDirection.fromHorizon(const Horizon(1, -20));
    final halfway = SkyCamera.home.look(from).easeToward(to, .5);
    expect(halfway.forward.x, closeTo(0, 1e-8));
    expect(halfway.forward.y, greaterThan(.9));
    expect(halfway.forward.z, lessThan(0));
  });

  test('look and easing handle an exact antipode without a singularity', () {
    final home = SkyCamera.home;
    final opposite = home.forward * -1;
    final half = home.easeToward(opposite, .5);
    expect(half.forward.dot(opposite).abs(), lessThan(1e-8));
    expect(home.look(opposite).forward.dot(opposite), closeTo(1, 1e-9));
  });
}
