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
          camera = camera.lookLevel(direction);
          expect(camera.right.z, 0);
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

  test('home and purely horizontal drags keep the horizon centered', () {
    for (final viewport in [size, const Size(280, 540), const Size(540, 220)]) {
      final mid = viewport.center(Offset.zero);
      var view = SkyCamera.home;
      final start = mid + const Offset(-70, 63);
      for (var i = 0; i < 30; i++) {
        view = view.pan(
          start,
          start + const Offset(100, 0),
          viewport,
          targetZoom: 1,
        );
        expect(view.upAt(Offset(0, mid.dy), viewport), closeTo(0, 1e-12));
        expect(
          view.upAt(Offset(viewport.width, mid.dy), viewport),
          closeTo(0, 1e-12),
        );
        expect(view.upAt(mid - const Offset(0, 1), viewport), greaterThan(0));
        expect(view.upAt(mid + const Offset(0, 1), viewport), lessThan(0));
      }
      expect(view.forward.dot(SkyCamera.home.forward), lessThan(.999));
    }
  });

  test('diagonal pan and off-center zoom never roll the horizon', () {
    final a = center + const Offset(-73, 60);
    final b = center + const Offset(84, -50);
    final start = SkyCamera.home;
    final next = start.pan(a, b, size, targetZoom: 2);
    expect(next.zoom, 2);
    expect(next.forward.z, lessThan(0));
    expect(next.forward.x.abs(), greaterThan(.1));
    expect(
      next.upAt(Offset(0, center.dy), size),
      closeTo(next.upAt(Offset(size.width, center.dy), size), 1e-12),
    );
    final centeredZoom = next.pan(center, center, size, targetZoom: 4);
    expect(centeredZoom.forward.dot(next.forward), closeTo(1, 1e-12));
  });

  test('manual panning reaches both poles and immediately reverses', () {
    for (final sign in [-1.0, 1.0]) {
      final extreme = center + Offset(30, 190 * sign);
      var view = SkyCamera.home;
      for (var i = 0; i < 15; i++) {
        view = view.pan(center, extreme, size, targetZoom: 1);
      }
      expect(view.forward.z, closeTo(sign, 1e-12));
      expect(view.right.z, 0);
      expect(view.forward.dot(view.right), closeTo(0, 1e-12));
      final away = view.pan(
        center,
        center - Offset(0, 32 * sign),
        size,
        targetZoom: 1,
      );
      expect(away.forward.z.abs(), lessThan(.995));
    }
  });

  test('maximum wide-angle stays bounded in portrait and landscape', () {
    const home = SkyCamera.home;
    for (final viewport in [const Size(240, 630), const Size(630, 240)]) {
      final mid = viewport.center(Offset.zero);
      final edge = viewport.width > viewport.height
          ? Offset(0, mid.dy)
          : Offset(mid.dx, 0);
      expect(home.ray(edge, viewport).dot(home.forward), greaterThan(.6427));
    }
    expect(
      home.ray(const Offset(0, 195), size).dot(home.forward),
      closeTo(.76604, 1e-4),
    );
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
