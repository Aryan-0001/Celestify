import 'dart:convert';

import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_profile_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<List<dynamic>>> _rows(String name) async =>
    (jsonDecode(await rootBundle.loadString('assets/$name.json')) as List)
        .cast<List<dynamic>>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'HYG expands the chart and retains only usable distance estimates',
    () async {
      final rows = await _rows('sky_stars');
      expect(rows, hasLength(15598));
      expect(rows.map((row) => row[0]).toSet(), hasLength(rows.length));
      expect(rows.where((row) => (row[5] as num) <= 6.5), hasLength(8920));
      expect(rows.last[5], 7.0);
      expect(
        rows.every((row) {
          final distance = row[6] as num?;
          return distance == null || (distance > 0 && distance < 100000);
        }),
        isTrue,
      );
      expect(rows.where((row) => row[6] == null), isNotEmpty);

      final sirius = SkyObject.fromHyg(
        rows.firstWhere((row) => row[1] == 'Sirius'),
      );
      expect(sirius.distancePc, closeTo(2.64, .02));
      final oldFixture = SkyObject.fromHyg([1, 'Test', '', 0, 0, 1]);
      expect(oldFixture.distancePc, isNull);
    },
  );

  test('OpenNGC includes addendum objects and optional angular axes', () async {
    final rows = await _rows('sky_deep_sky');
    expect(rows, hasLength(12159));
    final indexed = {for (final row in rows) row[0]: row};
    expect(indexed, hasLength(rows.length));
    expect(indexed.containsKey('B033'), isFalse);
    expect(indexed['ESO056-115']?[1], 'Large Magellanic Cloud');
    expect(indexed['C009']?[1], 'Cave Nebula');
    expect(indexed['C041']?[1], 'Hyades');
    expect(indexed['MWSC3171']?[6], 'Globular cluster');

    final m31 = skyProfileCatalogObject(indexed['NGC224']!);
    expect(m31.majorArcmin, greaterThan(m31.minorArcmin!));
    final cave = skyProfileCatalogObject(indexed['C009']!);
    expect(cave.magnitude.isInfinite, isTrue);
    expect(cave.majorArcmin, 50);
    final oldFixture = SkyObject.fromOpenNgc([
      'legacy',
      'Test',
      '',
      0,
      0,
      null,
      'Galaxy',
    ]);
    expect(oldFixture.majorArcmin, isNull);
  });
}
