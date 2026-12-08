import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as im;
import '../lib/stacking/star_stacker.dart';

void main(List<String> args) {
  final clean =
      args.length == 4 && args.first == 'run' && args.last == '--clean';
  final count = args.length == 3 || clean ? int.tryParse(args[2]) : null;
  final blend = clean ? StackBlend.cleanAverage : StackBlend.average;
  if (count == null ||
      count < blend.minimumFrames ||
      count > maximumStackFrames ||
      !['make', 'run'].contains(args[0])) {
    stderr.writeln(
      'Usage: stacking-load {make|run} FOLDER FRAME_COUNT (2–10) [--clean on run]',
    );
    exitCode = 2;
    return;
  }
  final dir = Directory(args[1]);
  final maxImages = count;
  if (args[0] == 'make') {
    if (FileSystemEntity.typeSync(dir.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      stderr.writeln('Choose a new folder; nothing was overwritten.');
      exitCode = 2;
      return;
    }
    dir.createSync();
    const w = 4000, h = 3000;
    final rng = math.Random(61427);
    final stars = List.generate(
      31,
      (i) => (140 + rng.nextInt(w - 280), 140 + rng.nextInt(h - 280)),
    );
    for (var n = 0; n < maxImages; n++) {
      final frame = im.Image(width: w, height: h, numChannels: 3);
      final bg = 25 + n;
      im.fill(frame, color: im.ColorRgb8(bg, bg, bg));
      final a = n * 0.002, c = math.cos(a), s = math.sin(a);
      for (final (i, (x, y)) in stars.indexed) {
        final cx = c * (x - w / 2) - s * (y - h / 2) + w / 2 + n * 3.4;
        final cy = s * (x - w / 2) + c * (y - h / 2) + h / 2 - n * 2.8;
        for (var dy = -7; dy <= 7; dy++) {
          for (var dx = -7; dx <= 7; dx++) {
            final px = cx.round() + dx, py = cy.round() + dy;
            final d2 = (px - cx) * (px - cx) + (py - cy) * (py - cy);
            final v = (bg + (205 - i * 3) * math.exp(-d2 / 7.5)).round();
            frame.setPixelRgb(px, py, v, v, v);
          }
        }
      }
      File(
        '${dir.path}/large-$n.jpg',
      ).writeAsBytesSync(im.encodeJpg(frame, quality: 96));
    }
    return;
  }
  final inputs = [
    for (var n = 0; n < maxImages; n++)
      StackInput(
        'large-$n.jpg',
        File('${dir.path}/large-$n.jpg').readAsBytesSync(),
      ),
  ];
  final sw = Stopwatch()..start();
  final res = stackStarFrames(inputs, blend);
  sw.stop();
  if (res.used != maxImages ||
      !res.wasResized ||
      res.width * res.height > 6000000) {
    throw StateError(
      'Stress run did not use every frame within the output budget.',
    );
  }
  stdout.writeln(
    jsonEncode({
      'mode': blend.name,
      'inputCount': maxImages,
      'sourceSize': '4000x3000',
      'inputBytes': inputs.fold(0, (s, i) => s + i.bytes.length),
      'output': [res.width, res.height],
      'used': res.used,
      'durationMs': sw.elapsedMilliseconds,
      'peakProcessRssBytes': ProcessInfo.maxRss,
    }),
  );
}
