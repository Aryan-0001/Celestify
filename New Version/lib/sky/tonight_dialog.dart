import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tonight.dart';

abstract interface class TonightBookmarks {
  Future<Set<String>> load();
  Future<void> save(Set<String> ids);
}

class DeviceTonightBookmarks implements TonightBookmarks {
  const DeviceTonightBookmarks();
  static const _key = 'celestify.sky.saved_targets.v1';

  @override
  Future<Set<String>> load() async =>
      (await SharedPreferencesAsync().getStringList(_key) ?? []).toSet();

  @override
  Future<void> save(Set<String> ids) =>
      SharedPreferencesAsync().setStringList(_key, ids.toList()..sort());
}

class TonightDialog extends StatefulWidget {
  const TonightDialog({super.key, required this.plan, required this.bookmarks});
  final TonightBookmarks bookmarks;
  final TonightPlan plan;

  @override
  State<TonightDialog> createState() => _TonightDialogState();
}

class _TonightDialogState extends State<TonightDialog> {
  Set<String> _saved = {};
  bool _ready = false;
  bool _updating = false;
  bool _savedOnly = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await widget.bookmarks.load();
      if (mounted)
        setState(() {
          _saved = saved;
          _ready = true;
        });
    } catch (_) {
      if (mounted)
        setState(() => _notice = 'Saved targets could not be loaded.');
    }
  }

  Future<void> _toggle(String id) async {
    final next = {..._saved};
    if (!next.remove(id)) next.add(id);
    setState(() => _updating = true);
    try {
      await widget.bookmarks.save(next);
      if (mounted)
        setState(() {
          _saved = next;
          _notice = null;
        });
    } catch (_) {
      if (mounted) setState(() => _notice = 'Could not save this target.');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  String _local(BuildContext context, DateTime instant) {
    final local = instant.toLocal();
    final labels = MaterialLocalizations.of(context);
    return '${labels.formatShortDate(local)} ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final start = plan.darkStart, end = plan.darkEnd;
    final targets = _savedOnly
        ? plan.targets.where((entry) => _saved.contains(entry.object.id))
        : plan.targets.take(20);
    return AlertDialog(
      scrollable: true,
      title: const Text('Tonight'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!plan.ephemerisAvailable)
              const Text(
                'Sun and Moon positions are unavailable for this date.',
              )
            else if (start == null || end == null)
              const Text(
                'No astronomical darkness in the next 24 hours at this location.',
              )
            else ...[
              Text(
                'Dark period: ${_local(context, start)} to ${_local(context, end)}',
              ),
              const Text(
                'Approximate times in your device’s local time zone. Predictions use altitude and Moon position, not weather or light pollution.',
              ),
              const SizedBox(height: 8),
              FilterChip(
                label: const Text('Saved targets'),
                selected: _savedOnly,
                onSelected: _ready
                    ? (on) => setState(() => _savedOnly = on)
                    : null,
              ),
              if (targets.isEmpty)
                Text(
                  _savedOnly
                      ? 'No saved targets are in this observing window.'
                      : 'No shortlisted targets reach 30° above the horizon in this window.',
                ),
              for (final target in targets)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(target.object.name),
                  subtitle: Text(
                    '${_local(context, target.start)} to ${_local(context, target.end)}'
                    '\nBest sample: ${_local(context, target.best)} · ${target.altitude.round()}° high'
                    '\n${target.moonPenalty >= .3 ? 'More moonlight' : 'Less moonlight'} near this target',
                  ),
                  onTap: () => Navigator.pop(context, target),
                  trailing: IconButton(
                    tooltip: _saved.contains(target.object.id)
                        ? 'Remove saved target'
                        : 'Save target',
                    onPressed: !_ready || _updating
                        ? null
                        : () => _toggle(target.object.id),
                    icon: Icon(
                      _saved.contains(target.object.id)
                          ? Icons.bookmark
                          : Icons.bookmark_border,
                    ),
                  ),
                ),
            ],
            if (_notice case final notice?) Text(notice),
          ],
        ),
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
