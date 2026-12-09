import 'package:flutter/material.dart';

import 'sky_orbits.dart';

enum SkyOrbitAction { track, previewEpoch, importIss, restoreIss }

typedef SkyOrbitChoice = ({SkyOrbitAction action, SkyOrbitTrack? track});

String orbitUtc(DateTime date) =>
    '${date.toUtc().toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC';

/// Operates only on bundled or user-pasted data. A stale position is never
/// substituted for a future observation; the historical preview is explicit.
class SkyOrbitPicker extends StatelessWidget {
  const SkyOrbitPicker({
    super.key,
    required this.tracks,
    required this.time,
    required this.latitude,
    required this.longitude,
    this.hasImportedIss = false,
    this.selectedId,
  });

  final List<SkyOrbitTrack> tracks;
  final DateTime time;
  final double latitude, longitude;
  final bool hasImportedIss;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    void choose(SkyOrbitAction action, [SkyOrbitTrack? track]) =>
        Navigator.pop(context, (action: action, track: track));
    return AlertDialog(
      scrollable: true,
      title: const Text('Offline orbit catalogue'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Map time: ${orbitUtc(time)}'),
          const SizedBox(height: 8),
          const Text(
            'Satellite orbits expire quickly. An above-horizon position does not '
            'mean the satellite is sunlit or visible.',
          ),
          for (final track in tracks) ...[
            const Divider(height: 24),
            _OrbitCard(
              track: track,
              point: track.positionAt(time, latitude, longitude),
              selected: selectedId == track.id,
              select: (action) => choose(action, track),
            ),
          ],
          const Divider(height: 24),
          TextButton.icon(
            onPressed: () => choose(SkyOrbitAction.importIss),
            icon: const Icon(Icons.content_paste_outlined),
            label: const Text('Paste newer ISS orbital data'),
          ),
          if (hasImportedIss)
            TextButton(
              onPressed: () => choose(SkyOrbitAction.restoreIss),
              child: const Text('Restore bundled ISS data'),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _OrbitCard extends StatelessWidget {
  const _OrbitCard({
    required this.track,
    required this.point,
    required this.select,
    required this.selected,
  });

  final SkyOrbitTrack track;
  final SkyOrbitPosition? point;
  final ValueChanged<SkyOrbitAction> select;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alt = point?.horizon.alt;
    final az = point?.horizon.az;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(track.name, style: theme.textTheme.titleMedium),
        Text(
          '${track.classification} · ${track.source}',
          style: theme.textTheme.bodySmall,
        ),
        Text(
          track.kind == SkyOrbitKind.satellite
              ? 'Orbital epoch: ${orbitUtc(track.epoch)}'
              : 'Coverage: ${orbitUtc(track.validFrom)} to ${orbitUtc(track.validThrough)}',
          style: theme.textTheme.bodySmall,
        ),
        if (alt != null && az != null)
          Text(
            '${alt >= 0 ? 'Above' : 'Below'} horizon · Alt ${alt.toStringAsFixed(1)}° · Az ${az.toStringAsFixed(1)}°',
          )
        else
          Text(
            track.kind == SkyOrbitKind.satellite
                ? track.id == SkyOrbitTrack.issId
                      ? 'Outside the reliable orbital window. Paste newer elements for live tracking.'
                      : 'Outside the reliable orbital window for this bundled record.'
                : 'No vetted position for this date.',
          ),
        if (point case final sample?)
          Text(
            track.kind == SkyOrbitKind.satellite
                ? 'Distance from observer: ${sample.distanceKm.round()} km'
                : 'Distance from observer: ${(sample.distanceKm / 149597870.7).toStringAsFixed(3)} AU',
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 4),
        if (point != null)
          FilledButton.tonalIcon(
            onPressed: () => select(SkyOrbitAction.track),
            icon: Icon(selected ? Icons.lock_open : Icons.lock_outline),
            label: Text(
              selected ? 'Stop tracking ${track.name}' : 'Track ${track.name}',
            ),
          )
        else
          TextButton.icon(
            onPressed: () => select(SkyOrbitAction.previewEpoch),
            icon: const Icon(Icons.history),
            label: const Text('Preview a covered time'),
          ),
      ],
    );
  }
}

Future<SkyOrbitTrack?> readIssTle(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _IssImportDialog());

class _IssImportDialog extends StatefulWidget {
  const _IssImportDialog();
  @override
  State<_IssImportDialog> createState() => _IssImportDialogState();
}

class _IssImportDialogState extends State<_IssImportDialog> {
  final form = GlobalKey<FormState>();
  SkyOrbitTrack? parsed;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Update ISS orbit offline'),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Paste the two numbered CelesTrak element lines for ISS (ZARYA), '
            'catalog 25544. An optional name line is OK. Nothing is uploaded.',
          ),
          const SizedBox(height: 10),
          TextFormField(
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            maxLength: 512,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'ISS two-line elements (TLE)',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              try {
                parsed = SkyOrbitTrack.parseTle(value ?? '');
                return null;
              } on FormatException catch (error) {
                return error.message;
              }
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState?.validate() == true && parsed != null) {
            Navigator.pop(context, parsed);
          }
        },
        child: const Text('Use these elements'),
      ),
    ],
  );
}
