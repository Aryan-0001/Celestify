import 'dart:math' as math;

import 'package:celestify_features/sky/nearby_sky_objects.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

SkyObject _star(String id) => SkyObject(id, id, '', const Equatorial(0, 0), 4);

void main() {
  test('wraps north, filters below-horizon and self, and respects zoom', () {
    final selected = _star('selected'), near = _star('near');
    final far = _star('far'), below = _star('below');
    const position = Horizon(359.6, 45);
    final group = findNearbySkyObjects(
      selected: selected,
      position: position,
      plotted: [
        (selected, position),
        (near, const Horizon(0.5, 45)),
        (far, const Horizon(4, 45)),
        (below, const Horizon(359.6, -1)),
      ],
      radius: 170,
    );
    expect(overlappingSkyObjectsAtZoom(group, 1).map((o) => o.id), ['near']);
    expect(overlappingSkyObjectsAtZoom(group, 3), isEmpty);
    expect(
      findNearbySkyObjects(
        selected: selected,
        position: const Horizon(0, -1),
        plotted: [(near, const Horizon(0, 0))],
        radius: 170,
      ),
      isEmpty,
    );
  });

  test('retains a bounded nearest list and keeps coincident IDs distinct', () {
    final selected = _star('selected');
    const position = Horizon(0, 86);
    final plotted = [
      for (var i = 30; i > 0; i--)
        (_star('star-${i.toString().padLeft(2, '0')}'), position),
    ];
    final group = findNearbySkyObjects(
      selected: selected,
      position: position,
      plotted: plotted,
      radius: 120,
    );
    expect(group.length, nearbySkyLimit + 1);
    expect(overlappingSkyObjectsAtZoom(group, 8).map((o) => o.id), [
      for (var i = 1; i <= nearbySkyLimit + 1; i++)
        'star-${i.toString().padLeft(2, '0')}',
    ]);
  });

  test('prefilter returns the same hits as a full dense-chart projection', () {
    final rng = math.Random(17144);
    final selected = _star('selected');
    final plotted = [
      for (var i = 0; i < 9000; i++)
        (
          _star('random-$i'),
          Horizon(rng.nextDouble() * 360, rng.nextDouble() * 90),
        ),
    ];
    for (final r in [120.0, 169.65, 270.0]) {
      (double, double) projected(Horizon p) {
        final angle = p.az * math.pi / 180;
        final rad = r * (90 - p.alt) / 90;
        return (rad * math.sin(angle), rad * math.cos(angle));
      }

      for (final at in [
        const Horizon(359.9, 89),
        const Horizon(0, 1),
        const Horizon(176, 22),
        const Horizon(200, 55),
      ]) {
        final (ax, ay) = projected(at);
        final reference =
            [
                for (final (object, p) in plotted)
                  (
                    object,
                    math.pow(projected(p).$1 - ax, 2) +
                        math.pow(projected(p).$2 - ay, 2),
                  ),
              ].where((entry) => entry.$2 <= 9).toList()
              ..sort((a, b) => a.$2.compareTo(b.$2));
        final actual = findNearbySkyObjects(
          selected: selected,
          position: at,
          plotted: plotted,
          radius: r,
        );
        expect(actual.map((e) => e.object.id), [
          for (final (object, _) in reference.take(nearbySkyLimit + 1))
            object.id,
        ]);
      }
    }
  });
}
