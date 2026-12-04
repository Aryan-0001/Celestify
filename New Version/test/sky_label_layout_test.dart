import 'dart:math' as math;
import 'dart:ui';

import 'package:celestify_features/sky/sky_label_layout.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

SkyLabelRequest _label(
  String id,
  Offset anchor, {
  Size size = const Size(33, 11),
  bool selected = false,
}) => (id: id, anchor: anchor, textSize: size, selected: selected);

Offset _skyPoint(Horizon position, double size) {
  final center = Offset(size / 2, size / 2);
  final radius = size * .435 * (90 - position.alt) / 90;
  final direction = position.az * math.pi / 180;
  return center +
      Offset(radius * math.sin(direction), -radius * math.cos(direction));
}

void main() {
  test('nearby Mars and Jupiter keep their markers and readable labels', () {
    for (final size in [240.0, 360.0, 620.0]) {
      final frame = SkyFrame(DateTime.utc(2026, 12, 4), 28.6139, 77.209);
      final pairs = [
        for (final o in frame.solarSystem())
          if (o.id == 'mars' || o.id == 'jupiter')
            _label(o.id, _skyPoint(frame.position(o), size)),
      ];
      expect(pairs.length, 2);
      expect((pairs[0].anchor - pairs[1].anchor).distance, lessThan(20));
      final bounds = (Offset.zero & Size.square(size)).deflate(4);
      final markers = [
        for (final p in pairs) Rect.fromCircle(center: p.anchor, radius: 4),
      ];
      final fixed = [Rect.fromLTWH(size / 2, size / 2 - 11, 24, 12)];
      final layout = SkyLabelLayout();
      final placements = layout.place(
        bounds: bounds,
        requests: pairs,
        markers: markers,
        fixedLabels: fixed,
      );
      expect(placements.keys, containsAll(['mars', 'jupiter']));
      final mars = placements['mars']!, jupiter = placements['jupiter']!;
      expect(mars.rect.overlaps(jupiter.rect), isFalse);
      expect(mars.leader || jupiter.leader, isTrue);
      for (final p in placements.values) {
        expect(p.rect.left, greaterThanOrEqualTo(bounds.left));
        expect(p.rect.right, lessThanOrEqualTo(bounds.right));
        expect([...markers, ...fixed].any(p.rect.overlaps), isFalse);
      }
      expect(layout.hit(jupiter.rect.center), 'jupiter');
      expect(layout.hit(pairs.first.anchor), isNull);
    }
  });

  test(
    'previous side stays stable across a small move and a cleared cluster',
    () {
      final layout = SkyLabelLayout();
      const bounds = Rect.fromLTWH(0, 0, 240, 240);
      final first = layout.place(
        bounds: bounds,
        requests: [
          _label('first', const Offset(110, 100)),
          _label('second', const Offset(121, 100)),
        ],
      );
      expect(first['second']!.rect.top, greaterThan(100));
      final moved = layout.place(
        bounds: bounds,
        requests: [
          _label('first', const Offset(110, 100)),
          _label('second', const Offset(122, 101)),
        ],
      );
      expect(
        moved['second']!.rect,
        first['second']!.rect.shift(const Offset(1, 1)),
      );
      final clear = layout.place(
        bounds: bounds,
        requests: [
          _label('first', const Offset(65, 100)),
          _label('second', const Offset(145, 100)),
        ],
      );
      expect(clear['second']!.rect.top, greaterThan(100));
      expect(layout.hit(first['second']!.rect.center), isNull);
    },
  );

  test('selected label wins over a crowd and remains inside an edge', () {
    final layout = SkyLabelLayout();
    const bounds = Rect.fromLTWH(4, 4, 98, 66);
    final occupied = [const Rect.fromLTWH(4, 4, 91, 66)];
    final placements = layout.place(
      bounds: bounds,
      fixedLabels: occupied,
      requests: [
        _label('other', const Offset(95, 58)),
        _label('selected', const Offset(99, 66), selected: true),
      ],
    );
    expect(placements.keys, ['selected']);
    final rect = placements['selected']!.rect;
    expect(rect.left, greaterThanOrEqualTo(bounds.left));
    expect(rect.top, greaterThanOrEqualTo(bounds.top));
    expect(rect.right, lessThanOrEqualTo(bounds.right));
    expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
    expect(layout.hit(rect.center), 'selected');
    layout.place(bounds: bounds, requests: []);
    expect(layout.hit(rect.center), isNull);
  });

  test('empty charts and text wider than the available area are safe', () {
    final layout = SkyLabelLayout();
    expect(
      layout.place(bounds: Rect.zero, requests: [_label('moon', Offset.zero)]),
      isEmpty,
    );
    expect(
      layout.place(
        bounds: const Rect.fromLTWH(4, 4, 20, 20),
        requests: [_label('moon', const Offset(10, 10))],
      ),
      isEmpty,
    );
  });
}
