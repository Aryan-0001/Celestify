import 'dart:math' as math;

import 'package:image/image.dart' as im;

import 'star_stacker.dart';

const demoStars = <(double, double)>[
  (33, 24),
  (52, 43),
  (106, 31),
  (117, 70),
  (27, 89),
  (71, 96),
  (48, 126),
  (143, 127),
  (89, 142),
  (159, 39),
  (164, 86),
  (91, 69),
];

/// Generates clearly labeled synthetic exposures. No astronomical claims.
List<StackInput> createDemoFrames() {
  const configurations = [
    (0.0, 0.0, 0.0, 28),
    (.055, 7.0, -3.0, 49),
    (-.08, -6.0, 9.0, 17),
  ];
  return [
    for (var i = 0; i < configurations.length; i++)
      StackInput(
        'Synthetic exposure ${i + 1}.png',
        im.encodePng(
          syntheticStarFrame(
            demoStars,
            angle: configurations[i].$1,
            tx: configurations[i].$2,
            ty: configurations[i].$3,
            background: configurations[i].$4,
            noiseSeed: i,
          ),
        ),
      ),
  ];
}

/// Small Gaussian star fixture; inputs may be altered for regression tests.
im.Image syntheticStarFrame(
  List<(double, double)> stars, {
  double angle = 0,
  double scale = 1,
  double tx = 0,
  double ty = 0,
  int background = 25,
  int noiseSeed = 0,
}) {
  final image = im.Image(width: 196, height: 172, numChannels: 3);
  final random = math.Random(noiseSeed);
  final positions = stars
      .map(
        (star) => (
          scale * (math.cos(angle) * star.$1 - math.sin(angle) * star.$2) + tx,
          scale * (math.sin(angle) * star.$1 + math.cos(angle) * star.$2) + ty,
        ),
      )
      .toList();
  for (final p in image) {
    var total = background + random.nextInt(5) - 2.0;
    for (var i = 0; i < positions.length; i++) {
      final dx = p.x - positions[i].$1, dy = p.y - positions[i].$2;
      if (dx.abs() > 5 || dy.abs() > 5) continue;
      total += (200 - (i % 12) * 7) * math.exp(-(dx * dx + dy * dy) / 2.4);
    }
    final v = total.round().clamp(0, 255);
    p.setRgb(v, v, v);
  }
  return image;
}
