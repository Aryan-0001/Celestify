import 'dart:convert';
import 'dart:ui' as ui;

import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_label_layout.dart';
import 'package:celestify_features/sky/sky_map_gestures.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_orbits.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:celestify_features/ui/sky_night_vision.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyCatalog extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(utf8.encode('[]')));
}

class _TestObserver implements ObserverLocationStore {
  @override
  Future<ObserverLocation?> load() async => ObserverLocation.newDelhi;
  @override
  Future<void> save(ObserverLocation? location) async {}
}

void main() {
  test('label density grows with zoom but stays bounded at large sizes', () {
    const phone = Size(390, 760);
    expect(skyLabelBudget(phone, 1), lessThan(skyLabelBudget(phone, 2)));
    expect(skyLabelBudget(phone, 2), lessThan(skyLabelBudget(phone, 8)));
    expect(skyLabelBudget(phone, 8), skyLabelBudget(phone, 64));
    expect(
      skyLabelBudget(phone, 3, textScale: 2),
      lessThan(skyLabelBudget(phone, 3)),
    );
    expect(skyLabelBudget(const Size(2160, 1440), 20), lessThanOrEqualTo(100));
  });

  testWidgets('red filter keeps state mounted and renders low green and blue', (
    tester,
  ) async {
    const key = ValueKey('red-sample');
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: SkyNightVision(
            child: Builder(
              builder: (context) => Scaffold(
                backgroundColor: const Color(0xff42e5f8),
                body: TextButton(
                  onPressed: () => SkyNightVision.of(context)!.value =
                      !SkyNightVision.of(context)!.value,
                  child: const Text('Toggle'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final element = tester.element(find.text('Toggle'));
    Future<(int, int, int)> readPixel() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final sampled = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final r = data.getUint8(400);
        final g = data.getUint8(401);
        final b = data.getUint8(402);
        image.dispose();
        return (r, g, b);
      });
      return sampled!;
    }

    expect(await readPixel(), (66, 229, 248));
    await tester.tap(find.text('Toggle'));
    await tester.pumpAndSettle();
    final (r, g, b) = await readPixel();
    expect(r, greaterThan(130));
    expect(g, lessThan(12));
    expect(b, lessThan(12));
    expect(identical(element, tester.element(find.text('Toggle'))), isTrue);
    await tester.tap(find.text('Toggle'));
    await tester.pumpAndSettle();
    expect(await readPixel(), (66, 229, 248));
  });

  testWidgets(
    'ISS lock uses fresh topocentric direction, then drops stale markers',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final orbit = defaultSkyOrbits.firstWhere(
        (t) => t.id == SkyOrbitTrack.issId,
      );
      var now = orbit.epoch;
      const site = ObserverLocation.newDelhi;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => SkyNightVision(child: child!),
          home: SkyScreen(
            startExpanded: true,
            clock: () => now,
            observerStore: _TestObserver(),
            catalogBundle: _EmptyCatalog(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Sky layers'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Offline orbit catalogue'),
          matching: find.byType(PopupMenuItem<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Orbital epoch:'), findsWidgets);
      final button = find.text('Track ${orbit.name}');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      SkyDirection expected() => SkyDirection.fromHorizon(
        orbit.positionAt(now, site.latitude, site.longitude)!.horizon,
      );
      final gestures = find.byType(SkyMapGestures);
      final camera = tester.widget<SkyMapGestures>(gestures).camera;
      expect((camera.value.forward - expected()).length, lessThan(1e-6));
      now = now.add(const Duration(seconds: 45));
      await tester.pump(const Duration(milliseconds: 300));
      expect((camera.value.forward - expected()).length, lessThan(1e-6));

      now = orbit.validThrough.add(const Duration(days: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('${orbit.name} · no valid position'), findsOneWidget);
      expect(tester.widget<SkyMapGestures>(gestures).centeredZoom, isFalse);
      await tester.tap(find.byTooltip('Stop tracking orbit'));
      await tester.pump();
      expect(find.byTooltip('Stop tracking orbit'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
