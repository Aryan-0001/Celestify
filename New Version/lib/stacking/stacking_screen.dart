import 'dart:typed_data' show BytesBuilder;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'demo_frames.dart';
import 'star_stacker.dart';

typedef _StackJob = ({List<StackInput> inputs, StackBlend blend});
StackResult _runStack(_StackJob job) => stackStarFrames(job.inputs, job.blend);

extension on StackBlend {
  String get label => switch (this) {
    StackBlend.lighten => 'Brighten',
    StackBlend.darken => 'Darken',
    StackBlend.overlay => 'Overlay',
    StackBlend.average => 'Average',
    StackBlend.cleanAverage => 'Clean Average',
  };
  String get description => switch (this) {
    StackBlend.lighten => 'Take the brightest value in each color channel.',
    StackBlend.darken => 'Take the darkest value in each color channel.',
    StackBlend.overlay =>
      'Apply contrast overlay in the displayed frame order.',
    StackBlend.average => 'Average aligned pixels to reduce noise.',
    StackBlend.cleanAverage =>
      'For 3+ similarly exposed frames. Reduce bright one-frame streaks and hot pixels before averaging.',
  };
}

class StackingScreen extends StatefulWidget {
  const StackingScreen({super.key});

  @override
  State<StackingScreen> createState() => _StackingScreenState();
}

class _StackingScreenState extends State<StackingScreen> {
  List<StackInput> _frames = [];
  StackBlend _blend = StackBlend.average;
  StackResult? _result;
  String? _error;
  bool _busy = false;

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );
      if (!mounted || files.isEmpty) return;
      if (files.length < 2 || files.length > maximumStackFrames) {
        throw const StackingException('Choose 2 to 10 JPEG or PNG images.');
      }
      if (files.any((f) => (f.lengthSync() ?? 0) > maximumStackFileBytes) ||
          files.fold(0, (total, f) => total + (f.lengthSync() ?? 0)) >
              maximumStackInputBytes) {
        throw const StackingException(
          'Use files up to 18 MiB each and 70 MiB total.',
        );
      }
      final frames = <StackInput>[];
      var total = 0;
      for (final file in files) {
        final builder = BytesBuilder(copy: false);
        final stream = file.readAsByteStream();
        await for (final bytes in stream) {
          total += bytes.length;
          if (builder.length + bytes.length > maximumStackFileBytes ||
              total > maximumStackInputBytes) {
            throw const StackingException(
              'The selected files exceed the size limits.',
            );
          }
          builder.add(bytes);
        }
        frames.add(StackInput(file.name, builder.takeBytes()));
      }
      if (!mounted) return;
      setState(() {
        _frames = frames;
        _result = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is StackingException
            ? e.message
            : 'Could not open these images. Try JPEG or PNG files.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stack() async {
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      // Paint the busy state before running local image processing on web.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final result = await compute(_runStack, (inputs: _frames, blend: _blend));
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is StackingException
            ? e.message
            : 'Could not complete this stack.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final result = _result;
    if (result == null) return;
    setState(() => _busy = true);
    try {
      final name = 'celestify-${_blend.name}-stack.png';
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save stacked PNG',
        fileName: name,
        bytes: result.png,
        mimeType: 'image/png',
      );
      if (mounted && (path != null || kIsWeb)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              kIsWeb ? 'PNG download started.' : 'Stacked PNG saved.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save the PNG. Try a different folder.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Stacking')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Align by stars',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'Choose 2–10 JPEG or PNG photos of the same sky field, '
                          'all the same size. Celestify corrects drift, rotation, and small zoom changes on your device.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.44,
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          'Up to 12.5 MP per frame · 6 MP max output',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _choose,
                      icon: const Icon(Icons.collections_outlined),
                      label: const Text('Choose images'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _frames = createDemoFrames();
                              _result = null;
                              _error = null;
                            }),
                      child: const Text('Try synthetic demo'),
                    ),
                  ],
                ),
                if (_frames.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('${_frames.length} frames selected'),
                  for (final frame in _frames)
                    Text(
                      frame.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
                const SizedBox(height: 16),
                Text('Blend mode', style: theme.textTheme.titleSmall),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final blend in StackBlend.values)
                      ChoiceChip(
                        label: Text(blend.label),
                        labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                        selected: _blend == blend,
                        onSelected: _busy
                            ? null
                            : (selected) {
                                if (!selected || _blend == blend) return;
                                setState(() {
                                  _blend = blend;
                                  _result = null;
                                });
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _blend.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _frames.length < _blend.minimumFrames || _busy
                      ? null
                      : _stack,
                  icon: const Icon(Icons.layers_outlined),
                  label: const Text('Align and stack'),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (result != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Merged ${result.used} of ${_frames.length} frames · '
                    '${result.width} × ${result.height} px',
                    style: theme.textTheme.titleSmall,
                  ),
                  Text('Reference: ${result.usedFrames.first.name}'),
                  if (_blend == StackBlend.cleanAverage)
                    Text(
                      'Filtered a bright outlier at ${result.filteredBrightPixels} pixels.',
                    ),
                  if (result.wasResized)
                    const Text(
                      'Large inputs were reduced to the working resolution shown above.',
                    ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.download),
                    label: const Text('Save stacked PNG'),
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    title: const Text('Frame details'),
                    subtitle: const Text(
                      'All used frames contribute where they overlap.',
                    ),
                    children: [
                      for (final frame in result.usedFrames)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${frame.number}. ${frame.name}'),
                          subtitle: Text(
                            frame.alignment == null
                                ? 'Used as reference · ${frame.detectedStars} stars detected'
                                : 'Merged · ${frame.alignment!.matches} stars matched · ${frame.alignment!.rms.toStringAsFixed(2)} px alignment error',
                          ),
                        ),
                      for (final reason in result.rejected)
                        Text('Skipped: $reason'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(result.png, fit: BoxFit.contain),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
