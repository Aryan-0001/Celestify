import 'dart:io';

import '../lib/stacking/demo_frames.dart';
import '../lib/stacking/star_stacker.dart';

void main(List<String> args) {
  if (args.isEmpty ||
      args.length > 2 ||
      (args.length == 2 && args[1] != '--clean')) {
    stderr.writeln(
      'Usage: dart run qa/make_android_test_frames.dart NEW_FOLDER [--clean]',
    );
    exitCode = 2;
    return;
  }
  final output = Directory(args.first);
  final clean = args.length == 2;
  if (FileSystemEntity.typeSync(output.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    stderr.writeln('Choose a new folder; nothing was overwritten.');
    exitCode = 2;
    return;
  }

  final frames = createDemoFrames().take(clean ? 3 : 2).toList(growable: false);
  final result = stackStarFrames(
    frames,
    clean ? StackBlend.cleanAverage : StackBlend.average,
  );
  if (result.used != frames.length || result.png.isEmpty) {
    throw StateError('All synthetic exposures must align and stack.');
  }
  output.createSync();
  for (var i = 0; i < frames.length; i++) {
    File.fromUri(
      output.absolute.uri.resolve('celestify-test-${i + 1}.png'),
    ).writeAsBytesSync(frames[i].bytes);
  }
  stdout.writeln(
    'Generated ${frames.length} matching synthetic PNGs. All stack offline.',
  );
}
