import 'dart:convert';
import 'dart:io';

import '../lib/sky/sky_math.dart';

// From New Version:
// dart compile exe qa/sky_projection_benchmark.dart -o /tmp/sky-benchmark
// /tmp/sky-benchmark
//
// Measures CPU time for projection and visible-list creation only, not
// asset loading, the painter, Flutter frames, or Android performance.
void main() {
  List<List<dynamic>> rows(String name) =>
      (jsonDecode(File('assets/$name.json').readAsStringSync()) as List)
          .cast<List<dynamic>>();
  final catalog = [
    ...rows(
      'sky_stars',
    ).map(SkyObject.fromHyg).where((star) => star.magnitude <= 6.5),
    ...rows(
      'sky_deep_sky',
    ).map(SkyObject.fromOpenNgc).where((object) => object.magnitude <= 9),
  ];
  final times = [
    DateTime.utc(2026, 12, 4, 9),
    DateTime.utc(2026, 12, 4, 21),
    DateTime.utc(2026, 6, 21, 4),
  ];
  const observers = [
    (28.6139, 77.2090),
    (-33.87, 151.21),
    (69.65, 18.96),
    (0.0, 0.0),
  ];
  const frames = 144;
  (double, int, double) run(Horizon? Function(SkyFrame, SkyObject) position) {
    var checksum = 0.0;
    var visible = 0;
    final sw = Stopwatch()..start();
    for (var i = 0; i < frames; i++) {
      final (lat, lon) = observers[(i ~/ 3) % observers.length];
      final instant = times[i % times.length].add(Duration(seconds: i));
      final frame = SkyFrame(instant, lat, lon);
      final points = <(SkyObject, Horizon)>[];
      for (final object in catalog) {
        final p = position(frame, object);
        if (p != null) points.add((object, p));
      }
      visible += points.length;
      for (final (object, p) in points) {
        checksum += p.alt + p.az + object.magnitude;
      }
    }
    return (sw.elapsedMicroseconds / frames / 1000, visible, checksum);
  }

  Horizon? reference(SkyFrame f, SkyObject object) {
    final p = f.position(object);
    return p.alt < 0 ? null : p;
  }

  final measurements = [<double>[], <double>[]];
  for (var i = 0; i < 11; i++) {
    final results = <int, (double, int, double)>{};
    for (final index in i.isEven ? [0, 1] : [1, 0]) {
      results[index] = run(
        index == 0 ? reference : (f, object) => f.visiblePosition(object),
      );
    }
    final (slow, slowCount, slowSum) = results[0]!;
    final (fast, fastCount, fastSum) = results[1]!;
    if (slowCount != fastCount || (fastSum - slowSum).abs() > 1e-5) {
      throw StateError('Projection checksums differ');
    }
    if (i < 2) continue; // Warm up both implementations before sampling.
    measurements[0].add(slow);
    measurements[1].add(fast);
  }
  print('${catalog.length} catalog entries per frame; all checksums match.');
  for (final (index, samples) in measurements.indexed) {
    samples.sort();
    print(
      '${index == 0 ? 'Reference' : 'Chart'}: '
      '${samples[samples.length ~/ 2].toStringAsFixed(3)} ms median/frame',
    );
  }
}
