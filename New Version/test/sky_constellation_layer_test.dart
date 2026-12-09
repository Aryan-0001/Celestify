import 'dart:ui' as ui;

import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_constellation_figures.dart';
import 'package:celestify_features/sky/sky_constellation_layer.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('88 unique figures and both separately labeled parts of Serpens', () {
    expect(skyConstellationFigures.map((f) => f.code).toSet(), hasLength(88));
    expect(
      skyConstellationFigures.where((f) => f.code == 'Ser').map((f) => f.name),
      unorderedEquals(['Serpens Caput', 'Serpens Cauda']),
    );
    expect(
      skyConstellationFigures.singleWhere((f) => f.code == 'CrA').name,
      'Corona Australis',
    );
    for (final f in skyConstellationFigures) {
      expect(f.paths, isNotEmpty, reason: f.name);
      for (final path in f.paths) {
        expect(path.length, greaterThanOrEqualTo(2), reason: f.name);
        for (final p in path) {
          expect(p.ra, inExclusiveRange(-.000001, 360));
          expect(p.dec, inInclusiveRange(-90, 90));
        }
      }
    }
  });

  test('clips a line visible only between two offscreen stars', () {
    const mapSize = ui.Size(240, 180);
    const camera = SkyCamera.home;
    final a = SkyDirection.fromHorizon(const Horizon(300, 0));
    final b = SkyDirection.fromHorizon(const Horizon(60, 0));
    expect(camera.project(a, mapSize), isNull);
    expect(camera.project(b, mapSize), isNull);
    final (left, right) = projectConstellationSegment(camera, mapSize, a, b)!;
    expect(left.dx, closeTo(-1, 1e-6));
    expect(right.dx, closeTo(241, 1e-6));
    expect(left.dy, closeTo(90, 1e-6));
    expect(right.dy, closeTo(90, 1e-6));
  });

  test('clips safely across the camera plane with a rolled pole view', () {
    const mapSize = ui.Size(300, 400);
    final camera = SkyCamera.home
        .look(const SkyDirection(0, 0, 1))
        .alignScreenUp(const SkyDirection(.6, .8, 0), 1)
        .withZoom(64);
    final a = camera.forward;
    final b = (camera.right * .9 - camera.forward * .5).unit;
    final (first, last) = projectConstellationSegment(camera, mapSize, a, b)!;
    expect(first, mapSize.center(ui.Offset.zero));
    expect(last.dx, closeTo(301, 1e-7));
    expect(last.dy, closeTo(200, 1e-7));
    expect(
      projectConstellationSegment(camera, mapSize, b, camera.forward * -1),
      isNull,
    );
  });

  testWidgets('lays out names without overlap and can omit original sketches', (
    tester,
  ) async {
    final layer = SkyConstellationLayer();
    addTearDown(layer.dispose);
    const size = ui.Size(400, 370);
    final frame = SkyFrame(DateTime.utc(2026, 12, 9, 17), 28.61, 77.21);
    const orion = SkyObject('', '', '', Equatorial(84, 1), 0);
    final camera = SkyCamera.home.lookLevel(frame.direction(orion));
    Future<(List<ui.Rect>, int)> draw({required bool art}) async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      const reserved = ui.Rect.fromLTRB(120, 85, 280, 112);
      final occupied = [reserved];
      layer.paint(
        canvas,
        camera,
        size,
        occupied,
        frame: frame,
        fontSize: 13,
        showArtwork: art,
      );
      final picture = recorder.endRecording();
      final image = picture.toImageSync(400, 370);
      final bytes = (await image.toByteData())!.buffer.asUint8List();
      var warmPixels = 0;
      var ink = 0;
      for (int i = 0; i < bytes.length; i += 4) {
        if (bytes[i + 3] > 10) {
          ink++;
          if (bytes[i] > bytes[i + 1] + 7 && bytes[i + 1] > bytes[i + 2] + 5) {
            warmPixels++;
          }
        }
      }
      expect(ink, greaterThan(100));
      expect(occupied.length, greaterThan(1));
      for (int i = 0; i < occupied.length; i++) {
        for (int j = i + 1; j < occupied.length; j++) {
          expect(occupied[i].overlaps(occupied[j]), isFalse);
        }
      }
      picture.dispose();
      image.dispose();
      return (occupied, warmPixels);
    }

    await tester.runAsync(() async {
      final plain = await draw(art: false);
      final illustrated = await draw(art: true);
      expect(plain.$1, illustrated.$1);
      expect(plain.$2, 0);
      expect(illustrated.$2, greaterThan(100));
    });
  });
}
