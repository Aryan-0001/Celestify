import 'dart:typed_data';

import 'package:celestify_features/stacking/demo_frames.dart';
import 'package:celestify_features/stacking/star_stacker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

void main() {
  test(
    'uses the original size under budget and preserves large frame aspect',
    () {
      expect(workingDimensions(3000, 2000), (3000, 2000));
      final (w, h) = workingDimensions(4000, 3000);
      expect(w * h, lessThanOrEqualTo(maximumStackPixels));
      expect(w / h, closeTo(4 / 3, .002));
      expect(workingDimensions(3000, 4000), (h, w));
    },
  );

  test('finds real stellar peaks, ignores an isolated hot pixel', () {
    final frame = syntheticStarFrame(demoStars);
    frame.setPixelRgb(180, 145, 255, 255, 255);
    final stars = detectStars(frame);
    expect(stars.length, demoStars.length);
    for (final (x, y) in demoStars) {
      expect(
        stars.any((s) => (s.x - x).abs() < .35 && (s.y - y).abs() < .35),
        isTrue,
      );
    }
  });

  test('recovers rotation and translation with noise on two exposures', () {
    const angle = .075;
    final a = detectStars(syntheticStarFrame(demoStars));
    final b = detectStars(
      syntheticStarFrame(demoStars, angle: angle, tx: 11, ty: -5, noiseSeed: 4),
    );
    final alignment = alignStars(a, b);
    expect(alignment, isNotNull);
    expect(alignment!.sin, closeTo(.0749, .005));
    expect(alignment.dx, closeTo(11, .3));
    expect(alignment.dy, closeTo(-5, .3));
    expect(alignment.matches, demoStars.length);
    expect(alignment.rms, lessThan(.25));
  });

  test('keeps star cores aligned through focus breathing and rotation', () {
    const angle = .055, scale = 1.065;
    final reference = syntheticStarFrame(demoStars, background: 22);
    final magnified = syntheticStarFrame(
      demoStars,
      angle: angle,
      scale: scale,
      tx: 1,
      ty: -2,
      background: 22,
      noiseSeed: 2,
    );
    final alignment = alignStars(
      detectStars(reference),
      detectStars(magnified),
    );
    expect(alignment, isNotNull);
    expect(alignment!.matches, demoStars.length);
    expect(alignment.scale, closeTo(scale, .005));
    expect(alignment.dx, closeTo(1, .35));
    expect(alignment.dy, closeTo(-2, .35));
    final result = stackStarFrames([
      StackInput('reference.png', im.encodePng(reference)),
      StackInput('magnified.png', im.encodePng(magnified)),
    ], StackBlend.average);
    expect(result.used, 2);
    final output = im.decodePng(result.png)!;
    expect((output.width, output.height), (196, 172));
    // A subpixel warp interpolates peaks; retain at least 85% of the
    // original star's peak while eliminating its shifted ghost.
    expect(
      output.getPixel(143, 127).r,
      greaterThan(reference.getPixel(143, 127).r * .85),
    );
    expect(output.getPixel(145, 141).r, lessThan(30));
  });

  test('rejects a scale jump outside the supported focus correction', () {
    final a = detectStars(syntheticStarFrame(demoStars));
    final b = detectStars(syntheticStarFrame(demoStars, scale: 1.20));
    expect(alignStars(a, b), isNull);
  });

  test(
    'reports malformed images, different dimensions and unrelated fields',
    () {
      final unrelated = syntheticStarFrame([
        (12, 18),
        (23, 21),
        (28, 55),
        (120, 85),
        (123, 141),
        (60, 60),
        (68, 81),
        (82, 77),
        (104, 125),
        (145, 49),
      ]);
      final result = stackStarFrames([
        ...createDemoFrames().take(2),
        StackInput(
          'different dimensions.png',
          im.encodePng(im.Image(width: 42, height: 43)),
        ),
        StackInput('unrelated.png', im.encodePng(unrelated)),
        StackInput('broken.png', Uint8List.fromList([5, 9, 7])),
      ], StackBlend.average);
      expect(result.used, 2);
      expect(result.rejected, hasLength(3));
      expect(result.rejected[0], contains('Dimensions differ'));
      expect(result.rejected[1], contains('did not align'));
      expect(result.rejected[2], contains('JPEG or PNG'));
    },
  );

  test(
    'exports valid full-resolution PNG with distinct blends and real alignment',
    () {
      final frames = createDemoFrames();
      final low = im.decodePng(stackStarFrames(frames, StackBlend.darken).png)!;
      final blend = im.decodePng(
        stackStarFrames(frames, StackBlend.average).png,
      )!;
      final high = im.decodePng(
        stackStarFrames(frames, StackBlend.lighten).png,
      )!;
      expect((blend.width, blend.height), (196, 172));
      expect(low.getPixel(20, 57).r, closeTo(17, 3));
      expect(blend.getPixel(20, 57).r, closeTo(31, 3));
      expect(high.getPixel(20, 57).r, closeTo(49, 3));
      expect(blend.getPixel(33, 24).r, greaterThan(185));
      expect(blend.getPixel(39, 23).r, lessThan(36)); // no shifted ghost
      expect(blend.getPixel(0, 0).r, greaterThan(15)); // no black edge padding
    },
  );

  test(
    'Clean Average reduces a one-frame trail but preserves repeat signal',
    () {
      final a = syntheticStarFrame(demoStars, background: 22);
      final b = syntheticStarFrame(demoStars, background: 22);
      final c = syntheticStarFrame(demoStars, background: 22);
      for (var x = 55; x <= 78; x++) {
        c.setPixelRgb(x, 60, 190, 170, 150);
      }
      // Repeated signal should remain, not be treated as a one-frame defect.
      b.setPixelRgb(24, 55, 145, 120, 100);
      c.setPixelRgb(24, 55, 147, 122, 102);
      final frames = [
        StackInput('first.png', im.encodePng(a)),
        StackInput('second.png', im.encodePng(b)),
        StackInput('third with trail.png', im.encodePng(c)),
      ];
      final average = im.decodePng(
        stackStarFrames(frames, StackBlend.average).png,
      )!;
      final result = stackStarFrames(frames, StackBlend.cleanAverage);
      final clean = im.decodePng(result.png)!;
      expect(average.getPixel(60, 60).r, greaterThan(70));
      expect(clean.getPixel(60, 60).r, closeTo(22, 3));
      expect(clean.getPixel(24, 55).r, average.getPixel(24, 55).r);
      expect(clean.getPixel(33, 24).r, average.getPixel(33, 24).r);
      expect(result.filteredBrightPixels, greaterThanOrEqualTo(24));
      expect(result.used, 3);
      expect(result.usedFrames.map((frame) => frame.name), [
        'first.png',
        'second.png',
        'third with trail.png',
      ]);
      expect(result.usedFrames.first.alignment, isNull);
      expect(
        result.usedFrames.last.alignment!.matches,
        greaterThanOrEqualTo(5),
      );
    },
  );

  test(
    'Clean Average requires three usable frames, not merely three files',
    () {
      final frames = createDemoFrames().take(2).toList();
      final broken = StackInput('broken.png', Uint8List.fromList([5, 8, 4]));
      expect(
        () => stackStarFrames([...frames, broken], StackBlend.cleanAverage),
        throwsA(
          isA<StackingException>().having(
            (e) => e.message,
            'message',
            contains('at least three aligned frames'),
          ),
        ),
      );
      final normal = stackStarFrames([broken, ...frames], StackBlend.average);
      expect(normal.usedFrames.map((frame) => frame.number), [2, 3]);
      expect(normal.usedFrames.first.name, frames.first.name);
      expect(normal.rejected.single, startsWith('broken.png:'));
    },
  );

  test('brighten and darken blend channel values independently', () {
    final a = syntheticStarFrame(demoStars);
    final b = syntheticStarFrame(demoStars);
    a.setPixelRgb(20, 57, 90, 30, 70);
    b.setPixelRgb(20, 57, 25, 100, 45);
    final frames = [
      StackInput('a.png', im.encodePng(a)),
      StackInput('b.png', im.encodePng(b)),
    ];
    final high = im
        .decodePng(stackStarFrames(frames, StackBlend.lighten).png)!
        .getPixel(20, 57);
    final low = im
        .decodePng(stackStarFrames(frames, StackBlend.darken).png)!
        .getPixel(20, 57);
    expect((high.r, high.g, high.b), (90, 100, 70));
    expect((low.r, low.g, low.b), (25, 30, 45));
  });

  test('contrast overlay uses dark and light base branches in frame order', () {
    expect(overlayChannel(64, 192), 96);
    expect(overlayChannel(192, 64), 161);
    expect(overlayChannel(0, 180), 0);
    expect(overlayChannel(255, 64), 255);
    final frames = createDemoFrames();
    final actual = im.decodePng(
      stackStarFrames(frames, StackBlend.overlay).png,
    )!;
    expect(actual.getPixel(20, 57).r, lessThan(5));
  });

  test('does not return a false success when only one input is usable', () {
    final inputs = [
      createDemoFrames().first,
      StackInput('blank.png', im.encodePng(im.Image(width: 196, height: 172))),
    ];
    expect(
      () => stackStarFrames(inputs, StackBlend.average),
      throwsA(
        isA<StackingException>().having(
          (e) => e.message,
          'message',
          contains('Fewer than two frames aligned'),
        ),
      ),
    );
  });
}
