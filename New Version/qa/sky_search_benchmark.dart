// Run from the New Version directory with the resolved project dependencies:
// dart compile exe qa/sky_search_benchmark.dart -o /tmp/celestify-sky-search
// /tmp/celestify-sky-search
//
// This isolates search logic. It is not an Android or UI benchmark.
import 'dart:convert';
import 'dart:io';

import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_search_index.dart';

final _id = RegExp(r'\b(messier|m|ngc|ic|hip)\s*0*(\d+)');
String _key(String text) => text.trim().toLowerCase().replaceAllMapped(
  _id,
  (m) => '${m[1] == 'messier' ? 'm' : m[1]}${m[2]}',
);

List<SkyObject> _oldSearch(List<SkyObject> objects, String query) {
  final needle = _key(query);
  final rows = [
    for (final o in objects)
      (o, _key(o.name), o.alias.split('·').map(_key).toList(growable: false)),
  ];
  final exact = <SkyObject>[], partial = <SkyObject>[];
  for (final (o, name, aliases) in rows) {
    if (name == needle || aliases.contains(needle)) {
      exact.add(o);
    } else if (partial.length < 60 &&
        (name.contains(needle) || aliases.any((a) => a.contains(needle)))) {
      partial.add(o);
    }
  }
  return [...exact, ...partial].take(60).toList();
}

String _report(List<int> samples) {
  final sorted = [...samples]..sort();
  String ms(int i) => (sorted[i] / 1000).toStringAsFixed(2);
  return 'p50 ${ms(sorted.length ~/ 2)} ms, '
      'p95 ${ms((sorted.length * .95).ceil() - 1)} ms';
}

void main() {
  final objects = [
    for (final row in jsonDecode(
      File('assets/sky_stars.json').readAsStringSync(),
    ))
      SkyObject.fromHyg(row as List<dynamic>),
    for (final row in jsonDecode(
      File('assets/sky_deep_sky.json').readAsStringSync(),
    ))
      SkyObject.fromOpenNgc(row as List<dynamic>),
  ];
  final bodies = SkyFrame(DateTime.utc(2026, 12, 4), 0, 0).solarSystem();
  final oldObjects = [...bodies, ...objects];
  const queries = [
    'Polaris',
    'Sirius',
    'Moon',
    'Andromeda Galaxy',
    'Messier 031',
    'NGC 224',
    'IC 434',
    'HIP 11767',
    'galaxy',
    'no such object',
  ];
  final cached = SkySearchIndex(objects);
  String ids(List<SkyObject> rows) => rows.map((o) => o.id).join('|');
  final expected = {for (final q in queries) q: ids(_oldSearch(oldObjects, q))};
  final probes = <String, List<SkyObject> Function(String)>{
    'Previous search per route': (query) => _oldSearch(oldObjects, query),
    'Compact index first query': (query) =>
        SkySearchIndex(objects).search(query, bodies: bodies),
    'Compact index reused': (query) => cached.search(query, bodies: bodies),
  };
  final samples = {for (final mode in probes.keys) mode: <int>[]};
  for (var i = -20; i < 120; i++) {
    final q = queries[i % queries.length];
    final order = i.isEven ? probes.entries : probes.entries.toList().reversed;
    for (final probe in order) {
      final timer = Stopwatch()..start();
      final result = probe.value(q);
      final micros = timer.elapsedMicroseconds;
      if (ids(result) != expected[q]) throw StateError('Ranking changed: $q');
      if (i >= 0) samples[probe.key]!.add(micros);
    }
  }
  stdout.writeln('${objects.length} static objects, 120 samples per mode.');
  for (final MapEntry(key: mode, value: times) in samples.entries) {
    stdout.writeln('$mode: ${_report(times)}');
  }
}
