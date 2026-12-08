import 'dart:io';
import 'dart:ui' as ui;

import 'package:celestify_features/sky/sky_photo_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('photo fades continuously through zoom and near the pan boundary', () {
    expect(skyPhotoMix(11.5, 0), 0);
    expect(skyPhotoMix(12.1, 0), lessThan(.02));
    expect(skyPhotoMix(17.2, 0), inInclusiveRange(.2, .55));
    expect(skyPhotoMix(25, 0), 1);
    expect(skyPhotoMix(64, .16), closeTo(.5, .0001));
    expect(skyPhotoMix(64, .22), 0);
    expect(skyPhotoMix(64, .23), 0);
  });

  test('wide and portrait photos grow at their true aspect ratios', () {
    for (final bounds in [
      const Rect.fromLTWH(10, 112, 340, 490),
      const Rect.fromLTWH(10, 100, 620, 150),
    ]) {
      for (final original in [
        const Size(680, 1080),
        const Size(1440, 960),
        const Size(1440, 1440),
        const Size(1440, 650),
      ]) {
        final small = skyPhotoPlacement(
          bounds: bounds,
          anchor: bounds.center,
          original: original,
          zoom: 17.2,
          captionHeight: 65,
          captionMinWidth: 155,
        )!;
        final large = skyPhotoPlacement(
          bounds: bounds,
          anchor: bounds.bottomRight,
          original: original,
          zoom: 64,
          captionHeight: 65,
          captionMinWidth: 155,
        )!;
        expect(
          small.photo.width / small.photo.height,
          closeTo(original.aspectRatio, .00001),
        );
        expect(
          large.photo.width / large.photo.height,
          closeTo(original.aspectRatio, .00001),
        );
        expect(large.photo.width, greaterThan(small.photo.width));
        expect(large.caption.top, greaterThan(large.photo.bottom));
        for (final r in [large.photo, large.caption]) {
          expect(r.left, greaterThanOrEqualTo(bounds.left - .001));
          expect(r.right, lessThanOrEqualTo(bounds.right + .001));
          expect(r.top, greaterThanOrEqualTo(bounds.top - .001));
          expect(r.bottom, lessThanOrEqualTo(bounds.bottom + .001));
        }
      }
    }
  });

  testWidgets(
    'all 20 actual photos render unletterboxed with name and credit',
    (tester) async {
      final files = Directory('assets/sky_photos')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.jpg'))
          .toList();
      expect(files, hasLength(20));
      final realSizes = await tester.runAsync(() async {
        final dims = <String, Size>{};
        for (final file in files) {
          final codec = await ui.instantiateImageCodec(
            await file.readAsBytes(),
          );
          final photo = (await codec.getNextFrame()).image;
          dims[file.path] = Size(
            photo.width.toDouble(),
            photo.height.toDouble(),
          );
          photo.dispose();
          codec.dispose();
        }
        return dims;
      });
      for (final viewport in [const Size(393, 851), const Size(740, 360)]) {
        await tester.binding.setSurfaceSize(viewport);
        final bounds = Rect.fromLTRB(
          10,
          102,
          viewport.width - 10,
          viewport.height - 82,
        );
        for (final file in files) {
          final key = file.path;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SkyPhotoOverlay(
                  key: ValueKey((key, viewport)),
                  asset: key,
                  subject: 'Test close-up · ${key.split('/').last}',
                  anchor: bounds.center,
                  bounds: bounds,
                  zoom: 64,
                  mix: 1,
                  archival: false,
                ),
              ),
            ),
          );
          final image = find.byKey(const ValueKey('sky-close-up-image'));
          for (var i = 0; i < 20 && image.evaluate().isEmpty; i++) {
            await tester.runAsync(() async {
              await Future<void>.delayed(const Duration(milliseconds: 12));
            });
            await tester.pump(const Duration(milliseconds: 20));
          }
          await tester.pumpAndSettle();
          final rect = tester.getRect(image);
          expect(
            rect.width / rect.height,
            closeTo(realSizes![key]!.aspectRatio, .0001),
          );
          expect(find.text('Photo: @astro_.0101'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('sky-close-up-name')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
    },
    skip: !const bool.fromEnvironment('VERIFY_PRIVATE_PHOTOS'),
  );
}
