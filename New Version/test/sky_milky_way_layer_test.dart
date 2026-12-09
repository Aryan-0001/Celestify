import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_milky_way_layer.dart';
import 'package:flutter_test/flutter_test.dart';

const _center = SkyObject(
  '',
  '',
  '',
  Equatorial(266.40499480196, -28.93617395695),
  0,
);
const _north = SkyObject('', '', '', Equatorial(192.85948, 27.12825), 0);
const _lmc = SkyObject('', 'LMC', '', Equatorial(80.8942, -69.7561), 0);

void main() {
  test('Gaia plate carrée aligns across time, observer and both poles', () {
    for (final frame in [
      SkyFrame(DateTime.utc(2026, 12, 9, 14), 28.61, 77.21),
      SkyFrame(DateTime.utc(1910, 3, 30), -20, -155),
      SkyFrame(DateTime.utc(2050, 10, 21, 16), 90, 0),
    ]) {
      final center = skyMilkyWayTextureCoordinate(
        frame,
        frame.direction(_center),
      );
      expect(center.dx, closeTo(.5, 1e-8));
      expect(center.dy, closeTo(.5, 1e-8));
      final north = frame.direction(_north);
      expect(skyMilkyWayTextureCoordinate(frame, north).dy, closeTo(0, 1e-8));
      expect(
        skyMilkyWayTextureCoordinate(frame, north * -1).dy,
        closeTo(1, 1e-8),
      );
      // LMC is at approximately l=280.47°, b=-32.89°.
      final lmc = skyMilkyWayTextureCoordinate(frame, frame.direction(_lmc));
      expect(lmc.dx, closeTo(.72092, .001));
      expect(lmc.dy, closeTo(.68272, .001));
    }
  });

  testWidgets('real survey draws dust and a smooth seam in normal/red modes', (
    tester,
  ) async {
    final layer = SkyMilkyWayLayer();
    addTearDown(layer.dispose);
    expect(layer.ready, isFalse);
    await tester.runAsync(() async {
      await layer.load();
      expect(layer.ready, isTrue);
      final frame = SkyFrame(DateTime.utc(2026, 12, 9, 14), 28.61, 77.21);
      final north = frame.direction(_north);
      final center = frame.direction(_center);
      const size = ui.Size(360, 240);
      Future<Uint8List> capture(
        SkyCamera camera, {
        bool nightRed = false,
      }) async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawColor(const ui.Color(0xff000000), ui.BlendMode.src);
        layer.paint(canvas, camera, size, frame: frame, nightRed: nightRed);
        final picture = recorder.endRecording();
        final image = picture.toImageSync(360, 240);
        final result = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        picture.dispose();
        return result;
      }

      (int, int, int) pixel(Uint8List image, int x, int y) {
        final i = 4 * (y * 360 + x);
        return (image[i], image[i + 1], image[i + 2]);
      }

      final core = SkyCamera.home.look(center).alignScreenUp(north, 1);
      final regular = await capture(core);
      final red = await capture(core, nightRed: true);
      var visibleCore = 0, strictlyRed = 0;
      final levels = <int>{};
      for (var y = 97; y < 144; y++) {
        for (var x = 110; x < 250; x++) {
          final day = pixel(regular, x, y);
          final night = pixel(red, x, y);
          if (day.$3 > 19) {
            visibleCore++;
            if (night.$1 > night.$2 * 2 && night.$2 == night.$3) strictlyRed++;
          }
          levels.add(day.$3);
        }
      }
      expect(visibleCore, greaterThan(1000));
      expect(strictlyRed, greaterThan(1000));
      expect(levels.length, greaterThan(24), reason: 'Dust lane contrast');
      // Centre is below the observer's horizon here and still mapped, not
      // world-clipped (the separate chart paints its tinted ground above it).
      expect(core.forward.z, lessThan(0));

      final seam = SkyCamera.home.look(center * -1).alignScreenUp(north, 1);
      final antiCenter = await capture(seam);
      var largest = 0;
      for (var y = 95; y <= 143; y++) {
        final left = pixel(antiCenter, 179, y).$3;
        final right = pixel(antiCenter, 180, y).$3;
        if ((left - right).abs() > largest) largest = (left - right).abs();
      }
      expect(largest, lessThan(12), reason: 'Galactic longitude seam');
      expect(
        [
          for (var y = 95; y < 145; y++) pixel(antiCenter, 180, y).$3,
        ].reduce((a, b) => a + b),
        greaterThan(50),
        reason: 'A continuous band through the anticenter',
      );

      final pole = SkyCamera.home.look(north).withZoom(64);
      final image = await capture(pole);
      expect(pixel(image, 180, 120), (0, 0, 0));
      expect(pixel(image, 0, 0), (0, 0, 0));
    });
  });
}
