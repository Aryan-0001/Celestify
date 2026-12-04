import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_search_index.dart';
import 'package:flutter_test/flutter_test.dart';

SkyObject _object(String id, String name, [String alias = '']) =>
    SkyObject(id, name, alias, const Equatorial(0, 0), 1);

void main() {
  test(
    'exact aliases and names rank first without crossing alias boundaries',
    () {
      final extension = _object('part', 'NGC 2240');
      final galaxy = _object(
        'exact',
        'Andromeda Galaxy',
        'Messier 031 · NGC 224',
      );
      final star = _object('star', 'Star', 'HIP 012');
      final index = SkySearchIndex([extension, galaxy, star]);
      expect(index.search('  NgC 00224  '), [galaxy, extension]);
      expect(index.search('Messier 00031'), [galaxy]);
      expect(index.search('HIP 12'), [star]);
      expect(index.search('M31 · NGC224'), isEmpty);
      expect(index.search('M31NGC224'), isEmpty);
    },
  );

  test(
    'late exact matches survive the cap; repeated calls use current bodies',
    () {
      final staticTargets = [
        for (var i = 0; i < 90; i++) _object('star-$i', 'Solar target $i'),
        _object('last-exact', 'Solar'),
      ];
      final sun = _object('sun', 'Sun', 'Solar');
      final moon = _object('moon', 'Moon');
      final index = SkySearchIndex(staticTargets);
      final results = index.search('solar', bodies: [sun, moon]);
      expect(results.length, 60);
      expect(results.take(2), [sun, staticTargets.last]);
      expect(results.skip(2), staticTargets.take(58));
      expect(index.search('  ', bodies: [sun, moon]).take(3), [
        sun,
        moon,
        staticTargets.first,
      ]);
      expect(index.search('Sun', bodies: [moon]), isEmpty);
      expect(index.search('Sun', bodies: [sun]), [sun]);

      final manyExact = SkySearchIndex([
        for (var i = 0; i < 65; i++) _object('exact-$i', 'Exact'),
      ]);
      expect(manyExact.search('exact').map((o) => o.id), [
        for (var i = 0; i < 60; i++) 'exact-$i',
      ]);
    },
  );

  test('matches legacy order and IDs on the full catalog', () {
    final staticTargets = [
      for (final r in jsonDecode(
        File('assets/sky_stars.json').readAsStringSync(),
      ))
        SkyObject.fromHyg(r as List<dynamic>),
      for (final r in jsonDecode(
        File('assets/sky_deep_sky.json').readAsStringSync(),
      ))
        SkyObject.fromOpenNgc(r as List<dynamic>),
    ];
    final bodies = SkyFrame(DateTime.utc(2026, 12, 4), 0, 0).solarSystem();
    final identifier = RegExp(r'\b(messier|m|ngc|ic|hip)\s*0*(\d+)');
    String key(String text) => text.trim().toLowerCase().replaceAllMapped(
      identifier,
      (m) => '${m[1] == 'messier' ? 'm' : m[1]}${m[2]}',
    );
    final reference = [
      for (final object in [...bodies, ...staticTargets])
        (object, key(object.name), object.alias.split('·').map(key).toList()),
    ];
    final index = SkySearchIndex(staticTargets);
    final random = Random(53003);
    final queries = <String>[
      '',
      '  ',
      'Sirius',
      'Sun',
      'Polaris',
      'Hip 011767',
      'HIP11767',
      'NGC 0224',
      'IC 434',
      'Messier 031',
      'M 31',
      'galaxy',
      'Moon',
      'Saturn',
      '·',
      'M31 · NGC224',
      'NGC0000',
      'm0',
      'no such object',
      '±',
    ];
    for (var i = 0; i < 120; i++) {
      final object = staticTargets[random.nextInt(staticTargets.length)];
      queries.add(object.name.substring(0, min(5, object.name.length)));
      queries.addAll(object.alias.split('·').where((a) => a.trim().isNotEmpty));
    }
    for (final query in queries) {
      final needle = key(query);
      final exact = <SkyObject>[], partial = <SkyObject>[];
      if (needle.isEmpty) {
        partial.addAll([...bodies, ...staticTargets].take(60));
      } else {
        for (final (object, name, aliases) in reference) {
          if (name == needle || aliases.contains(needle)) {
            exact.add(object);
          } else if (partial.length < 60 &&
              (name.contains(needle) ||
                  aliases.any((a) => a.contains(needle)))) {
            partial.add(object);
          }
        }
      }
      expect(
        index.search(query, bodies: bodies).map((o) => o.id),
        [...exact, ...partial].take(60).map((o) => o.id),
        reason: query,
      );
    }
  });
}
