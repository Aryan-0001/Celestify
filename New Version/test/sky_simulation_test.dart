import 'dart:convert';

import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_map_gestures.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:celestify_features/sky/sky_time.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Observer implements ObserverLocationStore {
  @override
  Future<ObserverLocation?> load() async => ObserverLocation.newDelhi;
  @override
  Future<void> save(ObserverLocation? location) async {}
}

class _Catalog extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(utf8.encode('[]')));
}

void main() {
  test('historical sky time is restricted to the ephemeris range', () {
    expect(boundedSkyTime(DateTime.utc(1799, 12, 31)), firstSkyTime);
    expect(boundedSkyTime(DateTime.utc(2051)), lastSkyTime);
    expect(boundedSkyTime(DateTime.utc(1901, 1, 1)), DateTime.utc(1901));
  });

  testWidgets(
    'moving object stays centered during forward, pause, rewind and live',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 750));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var now = DateTime.utc(2026, 12, 8, 18);
      const site = ObserverLocation.newDelhi;
      SkyFrame frame(DateTime t) => SkyFrame(t, site.latitude, site.longitude);
      SkyObject moon(DateTime t) =>
          frame(t).solarSystem().firstWhere((x) => x.id == 'moon');
      final target = (
        object: moon(now),
        best: now,
        start: now,
        end: now,
        altitude: 45.0,
        moonPenalty: 0.0,
        score: 45.0,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            startExpanded: true,
            clock: () => now,
            observerStore: _Observer(),
            catalogBundle: _Catalog(),
            initialTarget: target,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final map = find.byType(SkyMapGestures);
      final camera = tester.widget<SkyMapGestures>(map).camera;
      final lock = find.byTooltip('Track selected object');
      await tester.tap(lock);
      await tester.pump();
      expect(find.byTooltip('Stop tracking object'), findsOneWidget);

      void centered(DateTime time) {
        final direction = frame(time).direction(moon(time));
        expect((camera.value.forward - direction).length, lessThan(1e-8));
      }

      centered(now);
      await tester.tap(find.byTooltip('Time simulation'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fast-forward sky time'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      final advanced = now.add(const Duration(minutes: 4));
      centered(advanced);
      expect(
        find.textContaining('Preview (+60×) · 2026-12-08 18:04:00 UTC'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Pause sky simulation'));
      await tester.pump(const Duration(seconds: 2));
      centered(advanced);
      await tester.drag(map, const Offset(70, 0));
      centered(advanced);
      final zoom = camera.value.zoom;
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      expect(camera.value.zoom, greaterThan(zoom));
      centered(advanced);

      await tester.tap(find.byTooltip('Rewind sky time'));
      await tester.pump(const Duration(seconds: 4));
      centered(now);
      await tester.tap(find.text('Live now'));
      now = now.add(const Duration(hours: 2));
      await tester.pump(const Duration(seconds: 1));
      centered(now);
      await tester.tap(find.byTooltip('Stop tracking object'));
      await tester.pump();
      final fixed = camera.value.forward;
      await tester.drag(map, const Offset(70, 0));
      expect((camera.value.forward - fixed).length, greaterThan(.001));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('date entry reaches a date outside the old one-day slider', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        home: SkyScreen(
          startExpanded: true,
          clock: () => DateTime.utc(2026, 12, 8, 13, 30),
          observerStore: _Observer(),
          catalogBundle: _Catalog(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Time simulation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Choose sky date and time'));
    await tester.pumpAndSettle();
    expect(find.text('Sky date (UTC)'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '07/14/1997');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Sky time (UTC)'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Preview (paused) · 1997-07-14 13:30:00 UTC'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'constellation artwork and figures can be toggled independently',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            startExpanded: true,
            clock: () => DateTime.utc(2026, 12, 8, 13, 30),
            observerStore: _Observer(),
            catalogBundle: _Catalog(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byTooltip('Sky layers');
      Future<void> choose(String item) async {
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.tap(
          find.ancestor(
            of: find.text(item),
            matching: find.byType(CheckedPopupMenuItem<String>),
          ),
        );
        await tester.pumpAndSettle();
      }

      await choose('Constellation lines and names');
      await choose('Constellation artwork');
      await choose('Constellation artwork');
      await tester.tap(button);
      await tester.pumpAndSettle();
      final items = tester.widgetList<CheckedPopupMenuItem<String>>(
        find.byType(CheckedPopupMenuItem<String>),
      );
      expect(
        {
          for (final item in items)
            if (item.value == 'lines' || item.value == 'art')
              item.value: item.checked,
        },
        {'lines': true, 'art': false},
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
