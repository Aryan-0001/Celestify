import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_map_gestures.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:celestify_features/sky/sky_symbols.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'all symbol families grow to near viewport with natural proportions',
    () {
      for (final viewport in [const Size(360, 700), const Size(900, 320)]) {
        final center = viewport.center(Offset.zero);
        for (final symbol in SkySymbol.values) {
          final base = symbol.plotRadius(viewport, 1);
          final normal = symbol.plotRadius(viewport, 8, detail: true);
          final intermediate = symbol.plotRadius(viewport, 32, detail: true);
          final maximum = symbol.plotRadius(
            viewport,
            SkyCamera.maxZoom,
            detail: true,
          );
          expect(normal, greaterThan(base));
          expect(intermediate, greaterThan(normal));
          expect(maximum, greaterThan(intermediate));
          expect(maximum * 2, closeTo(viewport.shortestSide * .96, .0001));
          expect(
            symbol.plotRadius(viewport, SkyCamera.maxZoom) * 2,
            lessThan(viewport.shortestSide * .15),
          );

          final recorded = TestRecordingCanvas();
          symbol.paintDeepSky(
            recorded,
            center,
            Paint(),
            Paint()..style = PaintingStyle.stroke,
            scale: maximum / symbol.defaultRadius,
            closeUp: true,
          );
          final first = recorded.invocations.first.invocation;
          final args = first.positionalArguments;
          final Rect bounds = switch (first.memberName) {
            #drawCircle => Rect.fromCircle(
              center: args[0] as Offset,
              radius: args[1] as double,
            ),
            #drawPath => (args[0] as Path).getBounds(),
            _ => args[0] as Rect,
          };
          expect(bounds.longestSide, closeTo(viewport.shortestSide * .96, .05));
          expect((bounds.center - center).distance, lessThan(25));
          if (symbol == SkySymbol.galaxy) {
            expect(bounds.width / bounds.height, closeTo(2, 1e-6));
          }
        }
      }
    },
  );

  test(
    'only a near-center marker expands; prioritize selected if also centered',
    () {
      const view = Size(360, 640);
      const points = [
        ('center', Offset(180, 320)),
        ('near', Offset(196, 320)),
        ('edge', Offset(359, 320)),
      ];
      expect(skyDetailObjectId(points, view), 'center');
      expect(skyDetailObjectId(points, view, selectedId: 'near'), 'near');
      expect(skyDetailObjectId(points, view, selectedId: 'edge'), 'center');
      expect(
        skyDetailObjectId([points.last], view, selectedId: 'edge'),
        isNull,
      );
    },
  );

  testWidgets(
    'a star approaches the viewport width in the live chart without selecting it',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            observerStore: _Observer(),
            catalogBundle: _Catalog(),
            clock: () => DateTime.utc(2026, 12, 8, 12),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chart = find.byKey(const ValueKey('sky-map-canvas'));
      final painter = tester.widget<CustomPaint>(chart).painter!;
      final dynamic exposedPainter = painter;
      final points = exposedPainter.points as List<(SkyObject, SkyDirection)>;
      final star = points.singleWhere((entry) => entry.$1.name == 'Sirius').$2;
      final camera = tester
          .widget<SkyMapGestures>(find.byType(SkyMapGestures))
          .camera;
      final viewport = tester.getSize(chart);
      double largestCircle() {
        final recorded = TestRecordingCanvas();
        painter.paint(recorded, viewport);
        return recorded.invocations
            .where((record) => record.invocation.memberName == #drawCircle)
            .map((record) => record.invocation.positionalArguments[1] as double)
            .fold(
              0.0,
              (largest, radius) => radius > largest ? radius : largest,
            );
      }

      camera.value = camera.value.lookLevel(star);
      expect(largestCircle(), lessThan(10));
      camera.value = camera.value.withZoom(32);
      final intermediate = largestCircle();
      camera.value = camera.value.withZoom(SkyCamera.maxZoom);
      final maximum = largestCircle();
      expect(intermediate, greaterThan(15));
      expect(maximum, greaterThan(intermediate));
      expect(maximum * 2, closeTo(viewport.shortestSide * .96, .0001));
      camera.value = camera.value.lookLevel(star * -1);
      expect(largestCircle(), lessThan(10));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

class _Observer implements ObserverLocationStore {
  @override
  Future<ObserverLocation?> load() async => null;
  @override
  Future<void> save(ObserverLocation? location) async {}
}

class _Catalog extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      key.endsWith('sky_stars.json')
      ? '[[1,"Sirius","32349",101.287,-16.716,-1.44]]'
      : '[]';
}
