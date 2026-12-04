import 'dart:io';

import '../lib/stacking/demo_frames.dart';
import '../lib/stacking/star_stacker.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln(
      'Usage: dart run qa/make_android_test_frames.dart NEW_FOLDER',
    );
    exitCode = 2;
    return;
  }
  final output = Directory(args.single);
  if (FileSystemEntity.typeSync(output.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    stderr.writeln('Choose a new folder; nothing was overwritten.');
    exitCode = 2;
    return;
  }

  final frames = createDemoFrames().take(2).toList(growable: false);
  final result = stackStarFrames(frames, StackBlend.average);
  if (result.used != 2 || result.png.isEmpty) {
    throw StateError('Both synthetic exposures must align and stack.');
  }
  output.createSync();
  for (var i = 0; i < frames.length; i++) {
    File.fromUri(
      output.absolute.uri.resolve('celestify-test-${i + 1}.png'),
    ).writeAsBytesSync(frames[i].bytes);
  }
  stdout.writeln('Generated two matching synthetic PNGs. Both stack offline.');
}
