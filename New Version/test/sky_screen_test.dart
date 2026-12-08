import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:celestify_features/sky/device_sky.dart';
import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_map_gestures.dart';
import 'package:celestify_features/sky/sky_label_layout.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:celestify_features/sky/tonight_dialog.dart';

void main() {
  testWidgets('Sky paints black above and translucent green below the horizon', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final noon = DateTime.utc(2026, 12, 8, 6, 30);
    const size = Size(390, 720);
    final frame = SkyFrame(noon, 28.6139, 77.209);
    final rows = <List<dynamic>>[
      [100, 'Bright fixture', '', wrapDegrees(frame.sidereal + 166), 73.0, 1.0],
      [101, 'Faint fixture', '', wrapDegrees(frame.sidereal + 197), 65.0, 4.8],
    ];
    await tester.pumpWidget(MaterialApp(home: SkyScreen(
      startExpanded: true,
      clock: () => noon,
      observerStore: _MemoryObserverStore(),
      catalogBundle: _TestCatalogs(stars: jsonEncode(rows)),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Daylight · Chart view'), findsOneWidget);
    final grid = find.byTooltip('Hide coordinate grid');
    expect(grid, findsOneWidget);
    await tester.tap(grid);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show coordinate grid'), findsOneWidget);
    final plot = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('sky-map-canvas')),
    );
    final recorder = ui.PictureRecorder();
    plot.painter!.paint(Canvas(recorder), size);
    final stars = rows.map((row) => _camera(tester).value.project(
      frame.direction(SkyObject.fromHyg(row)), size,
    )!).toList();
    final picture = recorder.endRecording();
    final sampled = await tester.runAsync(() async {
      final image = await picture.toImage(390, 720);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final locations = [
        (12, 20), (360, 55), (12, 690), (360, 685),
        for (final pixel in stars) (pixel.dx.floor(), pixel.dy.floor()),
      ];
      final samples = locations
          .map((p) => bytes.getUint32((p.$2 * 390 + p.$1) * 4)).toList();
      image.dispose();
      return samples;
    });
    picture.dispose();
    expect(sampled!.take(2), everyElement(0x000000ff));
    for (final below in sampled.skip(2).take(2)) {
      expect(below & 255, 255);
      expect((below >> 16) & 255, inInclusiveRange(31, 39));
      expect((below >> 16) & 255, greaterThan((below >> 24) & 255));
      expect((below >> 16) & 255, greaterThan((below >> 8) & 255));
    }
    for (final star in sampled.skip(4)) {
      expect((star >> 24) & 255, (star >> 16) & 255);
      expect((star >> 16) & 255, (star >> 8) & 255);
    }
    expect(sampled[4] >> 24, greaterThan(sampled[5] >> 24));
    expect(sampled[5] >> 24, inInclusiveRange(20, 100));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'selected close-up tracks live clock until the user pans or resets',
    (tester) async {
      final best = DateTime.utc(2026, 12, 8, 23, 40);
      var now = best;
      const location = ObserverLocation.newDelhi;
      final object = SkyObject.fromOpenNgc([
        1,
        'Orion Nebula',
        'M42',
        83.8187,
        -5.3897,
        4,
        'Nebula',
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            startExpanded: true,
            clock: () => now,
            observerStore: _MemoryObserverStore(),
            catalogBundle: _TestCatalogs(
              deep: '[[1,"Orion Nebula","M42",83.8187,-5.3897,4,"Nebula"]]',
            ),
            initialTarget: (
              object: object,
              best: best,
              start: best,
              end: best,
              altitude: 45.0,
              moonPenalty: 0.0,
              score: 45.0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Zoom to selected object'));
      await tester.pumpAndSettle();
      final camera = _camera(tester);
      expect(camera.value.zoom, SkyCamera.maxZoom);
      await tester.tap(find.text('Live now'));
      now = best.add(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 2));
      final direction = SkyFrame(
        now,
        location.latitude,
        location.longitude,
      ).direction(object);
      expect((camera.value.forward - direction).length, lessThan(1e-8));
      await tester.drag(
        find.byKey(const ValueKey('sky-map-canvas')),
        const Offset(80, 0),
      );
      await tester.pump();
      final panned = camera.value.forward;
      expect((panned - direction).length, greaterThan(1e-5));
      now = now.add(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 2));
      expect((camera.value.forward - panned).length, lessThan(1e-8));
      await tester.tap(find.byTooltip('Reset map zoom'));
      await tester.pump();
      expect(camera.value.zoom, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'default fullscreen chart fills the viewport behind its controls',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SkyScreen(
                      startExpanded: true,
                      observerStore: _MemoryObserverStore(),
                      catalogBundle: _TestCatalogs(),
                    ),
                  ),
                ),
                child: const Text('Open Sky'),
              ),
            ),
          ),
        ),
      );
      final chart = find.byKey(const ValueKey('sky-map-canvas'));
      await tester.tap(find.text('Open Sky'));
      await tester.pumpAndSettle();
      expect(tester.getRect(chart), Offset.zero & const Size(360, 640));
      expect(tester.getTopLeft(find.byTooltip('Zoom in')).dy, greaterThan(75));
      expect(
        tester.getBottomLeft(find.text('Pause').hitTestable()).dy,
        lessThan(617),
      );
      expect(find.byTooltip('Show Sky controls'), findsOneWidget);
      tester.view.physicalSize = const Size(640, 360);
      await tester.pumpAndSettle();
      expect(tester.getRect(chart), Offset.zero & const Size(640, 360));
      await tester.tap(find.byTooltip('Show Sky controls'));
      await tester.pumpAndSettle();
      expect(tester.getSize(chart).width, lessThan(640));
      expect(find.byTooltip('Expand sky map'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Sky'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open Sky'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'expanded map fits portrait and wide screens, preserves camera, and closes with Escape or Back',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SkyScreen(
                      clock: () => DateTime.utc(2026, 12, 8, 11),
                      observerStore: _MemoryObserverStore(),
                      catalogBundle: _TestCatalogs(),
                    ),
                  ),
                ),
                child: const Text('Open Sky'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Sky'));
      await tester.pumpAndSettle();
      final chart = find.byKey(const ValueKey('sky-map-canvas'));
      final compact = tester.getSize(chart);
      final camera = _camera(tester);
      camera.value = camera.value.withZoom(2);
      await tester.pump();
      await tester.tap(find.byTooltip('Expand sky map'));
      await tester.pumpAndSettle();
      expect(tester.getSize(chart).width, greaterThan(compact.width));
      expect(tester.getSize(chart).height, greaterThan(compact.height));
      expect(_camera(tester).value.zoom, 2);
      expect(find.byTooltip('Zoom in'), findsOneWidget);
      expect(find.byTooltip('Search sky objects'), findsOneWidget);

      tester.view.physicalSize = const Size(900, 410);
      await tester.pumpAndSettle();
      expect(tester.getSize(chart).width, 900);
      expect(tester.getSize(chart).height, greaterThan(270));
      expect(tester.takeException(), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand sky map'), findsOneWidget);
      expect(_camera(tester).value.zoom, 2);
      await tester.tap(find.byTooltip('Expand sky map'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Exit expanded sky map'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand sky map'), findsOneWidget);
      await tester.tap(find.byTooltip('Expand sky map'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Expand sky map'), findsOneWidget);
      expect(find.text('Open Sky'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open Sky'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'initial Tonight target waits for the saved observer and opens at its best time',
    (tester) async {
      final observer = _DeferredObserverStore();
      final best = DateTime.utc(2026, 12, 8, 23, 40);
      final target = SkyObject.fromOpenNgc([
        1,
        'Orion Nebula',
        'M42',
        83.8187,
        -5.3897,
        4,
        'Nebula',
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            clock: () => DateTime.utc(2026, 12, 8, 11),
            observerStore: observer,
            catalogBundle: _TestCatalogs(
              deep: '[[1,"Orion Nebula","M42",83.8187,-5.3897,4,"Nebula"]]',
            ),
            initialTarget: (
              object: target,
              start: best,
              end: best.add(const Duration(hours: 1)),
              best: best,
              altitude: 40,
              moonPenalty: 0,
              score: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Preview (paused)'), findsNothing);
      observer.loaded.complete(ObserverLocation.tryCreate(30, 75));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Preview (paused) · 2026-12-08 23:40:00 UTC'),
        findsOneWidget,
      );
      expect(find.byTooltip('Open observing planner'), findsOneWidget);
      expect(_camera(tester).value.zoom, greaterThan(1));
      await tester.tap(find.text('Live now'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Preview (paused)'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Tonight opens a winter target at its best time on the map', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final bookmarks = _MemoryBookmarks();
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          bookmarks: bookmarks,
          clock: () => DateTime.utc(2026, 12, 8, 11),
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(
            deep: '[[1,"Orion Nebula","M42",83.8187,-5.3897,4,"Nebula"]]',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tonight'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dark period:'), findsOneWidget);
    expect(find.textContaining('local time zone'), findsOneWidget);
    final orion = find.widgetWithText(ListTile, 'Orion Nebula');
    await tester.ensureVisible(orion);
    await tester.tap(
      find.descendant(of: orion, matching: find.byTooltip('Save target')),
    );
    await tester.pumpAndSettle();
    expect(bookmarks.ids, contains('ngc-1'));
    await tester.tap(find.text('Saved targets'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove saved target'), findsOneWidget);
    await tester.tap(orion);
    await tester.pumpAndSettle();
    expect(find.textContaining('Preview (paused)'), findsOneWidget);
    expect(find.byTooltip('Open observing planner'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'device location is not requested on launch, and requires Apply',
    (tester) async {
      final device = _FakeSkyDevice();
      final store = _MemoryObserverStore();
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            device: device,
            observerStore: store,
            catalogBundle: _TestCatalogs(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(device.requests, 0);
      await tester.tap(find.byTooltip('Set observer location'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use my location'));
      await tester.pumpAndSettle();
      expect(device.requests, 1);
      expect(await store.load(), isNull);
      await tester.tap(find.text('Apply location'));
      await tester.pumpAndSettle();
      expect((await store.load())?.latitude, 27);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('denied device location leaves manual coordinates usable', (
    tester,
  ) async {
    final device = _FakeSkyDevice()..deny = true;
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          device: device,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Set observer location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use my location'));
    await tester.pumpAndSettle();
    expect(find.textContaining('permission was denied'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField).first).enabled,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pointing pans chart; disabling restores manual mode', (
    tester,
  ) async {
    final device = _FakeSkyDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          device: device,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controller = _camera(tester);
    expect(controller.value, same(SkyCamera.home));
    await tester.tap(find.byTooltip('Follow phone compass'));
    await tester.pumpAndSettle();
    device.pointing.add((
      azimuth: 90,
      altitude: 25,
      reliable: true,
      screenUp: null,
    ));
    await tester.pumpAndSettle();
    expect(
      controller.value.forward.dot(const SkyDirection(1, 0, 0)),
      greaterThan(.9),
    );
    expect(
      tester.widget<SkyMapGestures>(find.byType(SkyMapGestures)).manual,
      isFalse,
    );
    device.pointing.add((
      azimuth: 180,
      altitude: -70,
      reliable: false,
      screenUp: null,
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('accuracy is low'), findsOneWidget);
    expect(controller.value.forward.z, lessThan(-.93));
    expect(find.textContaining('Point the back'), findsNothing);
    device.pointing.add((
      azimuth: 210,
      altitude: -90,
      reliable: true,
      screenUp: const SkyDirection(0, 1, 0),
    ));
    await tester.pumpAndSettle();
    expect(controller.value.forward.z, closeTo(-1, 1e-6));
    expect(controller.value.up.y, closeTo(1, 1e-6));

    await tester.tap(find.byTooltip('Stop following phone'));
    await tester.pumpAndSettle();
    expect(controller.value, same(SkyCamera.home));
    expect(
      tester.widget<SkyMapGestures>(find.byType(SkyMapGestures)).manual,
      isTrue,
    );
    expect(device.pointing.hasListener, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size, expanded) in [
    ('full-screen portrait', const Size(360, 640), true),
    ('full-screen landscape', const Size(640, 360), true),
    ('compact chart', const Size(360, 640), false),
  ]) {
    testWidgets('compass zoom follows the phone in $name', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final device = _FakeSkyDevice();
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            startExpanded: expanded,
            device: device,
            observerStore: _MemoryObserverStore(),
            catalogBundle: _TestCatalogs(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Follow phone compass'));
      await tester.pumpAndSettle();
      final plus = find.byTooltip('Zoom in');
      final minus = find.byTooltip('Zoom out');
      await tester.ensureVisible(plus);
      await tester.pumpAndSettle();
      expect(plus.hitTestable(), findsOneWidget);
      expect(minus.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Reset map zoom'), findsNothing);

      final camera = _camera(tester);
      device.pointing.add((
        azimuth: 90,
        altitude: 0,
        reliable: true,
        screenUp: const SkyDirection(0, 0, 1),
      ));
      await tester.pumpAndSettle();
      final first = camera.value;
      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(camera.value.zoom, greaterThan(first.zoom));
      expect(camera.value.forward, first.forward);
      expect(camera.value.up, first.up);

      final zoomed = camera.value.zoom;
      device.pointing.add((
        azimuth: 180,
        altitude: 0,
        reliable: true,
        screenUp: const SkyDirection(0, 0, 1),
      ));
      await tester.pumpAndSettle();
      expect(camera.value.zoom, zoomed);
      expect(camera.value.forward.y, closeTo(-1, 1e-6));
      await tester.tap(minus);
      await tester.pumpAndSettle();
      expect(camera.value.zoom, closeTo(first.zoom, 1e-9));
      expect(camera.value.forward.y, closeTo(-1, 1e-6));
      expect(device.pointing.hasListener, isTrue);
      expect(find.byTooltip('Stop following phone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await device.pointing.close();
    });
  }

  testWidgets('no compass reading returns to manual mode', (tester) async {
    final device = _FakeSkyDevice();
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          device: device,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Follow phone compass'));
    await tester.pump(const Duration(seconds: 7));
    expect(find.textContaining('No compass signal'), findsOneWidget);
    expect(device.pointing.hasListener, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search can be dismissed repeatedly before selecting', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(),
          clock: () => DateTime.utc(2026, 12, 4),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final search = find.byTooltip('Search sky objects');
    for (var i = 0; i < 3; i++) {
      await tester.tap(search);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Polaris');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open observing planner'), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Polaris');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Polaris'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open observing planner'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search waits for the catalog instead of opening a stale list', (
    tester,
  ) async {
    final catalogs = _DeferredCatalogs();
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => DateTime.utc(2026, 12, 4),
          observerStore: _MemoryObserverStore(),
          catalogBundle: catalogs,
        ),
      ),
    );
    await tester.pump();
    final search = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'Search sky objects',
    );
    expect(tester.widget<IconButton>(search).onPressed, isNull);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .semanticsLabel,
      'Loading sky catalogs',
    );
    catalogs.ready.complete();
    await tester.pumpAndSettle();
    await tester.tap(search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'HIP 11767');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Polaris'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a stalled catalog times out and late data cannot replace retry',
    (tester) async {
      final catalogs = _RetriableCatalogs();
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            clock: () => DateTime.utc(2026, 12, 4, 20),
            observerStore: _MemoryObserverStore(),
            catalogBundle: catalogs,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(find.textContaining('Sky catalogs took too long'), findsOneWidget);

      Future<void> searchFor(String name) async {
        await tester.tap(find.byTooltip('Search sky objects'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), name);
        await tester.pumpAndSettle();
      }

      await searchFor('Moon');
      expect(find.widgetWithText(ListTile, 'Moon'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Tap to retry.'));
      await tester.pumpAndSettle();
      await searchFor('Polaris');
      expect(find.widgetWithText(ListTile, 'Polaris'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      // The response from the old stalled attempt arrives after the retry.
      catalogs.firstStars.complete('[[2,"Stale star","",0,0,2]]');
      await tester.pumpAndSettle();
      await searchFor('Stale star');
      expect(find.text('No matching catalog objects.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a failed catalog does not wait for the other download', (
    tester,
  ) async {
    final catalogs = _RetriableCatalogs(failDeepSky: true);
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => DateTime.utc(2026, 12, 4, 20),
          observerStore: _MemoryObserverStore(),
          catalogBundle: catalogs,
        ),
      ),
    );
    await tester.pump();
    expect(
      find.textContaining('Sky catalogs could not be loaded.'),
      findsOneWidget,
    );
    expect(find.textContaining('took too long'), findsNothing);
    catalogs.firstStars.completeError(StateError('late failure'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search horizon status follows the live and paused map', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 4, 15);
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => now,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(
            stars: '[[1,"Sirius","32349",101.287,-16.716,-1.46]]',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> searchFor(String name) async {
      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.pumpAndSettle();
    }

    final above = find.textContaining('Above geometric horizon · Live map');
    final below = find.textContaining('Below geometric horizon · Live map');
    final paused = find.textContaining('Below geometric horizon · Paused map');
    await searchFor('Sirius');
    expect(below, findsOneWidget);
    now = DateTime.utc(2026, 12, 4, 16);
    await tester.pump(const Duration(seconds: 1));
    expect(below, findsNothing);
    expect(above, findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('−1 hour'));
    await tester.pumpAndSettle();
    await searchFor('Sirius');
    expect(paused, findsOneWidget);
    now = DateTime.utc(2026, 12, 4, 17);
    await tester.pump(const Duration(seconds: 1));
    expect(paused, findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Sirius'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open observing planner'));
    await tester.pumpAndSettle();
    expect(find.text('Plan: Sirius'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('search updates when a saved observer loads', (tester) async {
    final store = _DeferredObserverStore();
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => DateTime.utc(2026, 12, 4),
          observerStore: store,
          catalogBundle: _TestCatalogs(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Polaris');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Above geometric horizon · Live map · HIP 11767'),
      findsOneWidget,
    );

    store.loaded.complete(ObserverLocation.tryDecode('[-90,0]'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Above geometric horizon · Live map · HIP 11767'),
      findsNothing,
    );
    expect(
      find.textContaining('Below geometric horizon · Live map · HIP 11767'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('exact matches still rank first at large text sizes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: SkyScreen(
          clock: () => DateTime.utc(2026, 12, 4),
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(
            deep: jsonEncode([
              ['NGC2240', 'Another galaxy', 'NGC 2240', 10, 20, 9, 'Galaxy'],
              [
                'NGC224',
                'Andromeda Galaxy',
                'M31 · NGC 224 · Andromeda',
                10,
                40,
                4,
                'Galaxy',
              ],
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'NGC 0224');
    await tester.pumpAndSettle();
    final exact = find.widgetWithText(ListTile, 'Andromeda Galaxy');
    final partial = find.widgetWithText(ListTile, 'Another galaxy');
    expect(exact, findsOneWidget);
    expect(tester.widget(find.byType(ListTile).first), tester.widget(exact));
    expect(
      find.descendant(
        of: exact,
        matching: find.textContaining(
          RegExp(r'^(Above|Below) geometric horizon'),
        ),
      ),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      partial,
      80,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(partial, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('moving solar-system labels use the current ephemeris', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 4, 10);
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => now,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Moon');
    await tester.pumpAndSettle();
    expect(
      find.text('Below geometric horizon · Live map · Solar system'),
      findsOneWidget,
    );
    // At the same UTC hour three days later, the Moon has moved far enough
    // to rise. Reusing the search-open RA/Dec would still put it below.
    now = DateTime.utc(2026, 12, 7, 10);
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Above geometric horizon · Live map · Solar system'),
      findsOneWidget,
    );
    now = DateTime.utc(2051);
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Position unavailable · Live map · Solar system'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'unselected stars, galaxies and nebulae have tappable labels by default',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final time = DateTime.utc(2026, 12, 4);
      final meridian = SkyFrame(time, 28.6139, 77.209).sidereal;
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            clock: () => time,
            observerStore: _MemoryObserverStore(),
            catalogBundle: _TestCatalogs(
              stars: jsonEncode([
                [1, 'Example Star', '', meridian - 23, 10, 2],
              ]),
              deep: jsonEncode([
                ['NGC1', 'Example Galaxy', '', meridian + 22, 10, 8, 'Galaxy'],
                ['NGC2', 'Example Nebula', '', meridian, 16, 7, 'H II region'],
              ]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chart = find.byKey(const ValueKey('sky-map-canvas'));
      final dynamic painter = tester.widget<CustomPaint>(chart).painter;
      final layout = painter.labelLayout as SkyLabelLayout;
      final entries = painter.points as List<(SkyObject, SkyDirection)>;
      final nebula = entries.singleWhere((entry) => entry.$1.id == 'ngc-NGC2');
      final camera = _camera(tester);
      camera.value = camera.value.lookLevel(nebula.$2);
      await tester.pumpAndSettle();
      final size = tester.getSize(chart);
      final hitPoints = <String, Offset>{};
      for (var y = 4.0; y < size.height - 4; y += 2) {
        for (var x = 4.0; x < size.width - 4; x += 2) {
          final point = Offset(x, y);
          final id = layout.hit(point);
          if (id != null) hitPoints[id] = point;
        }
      }
      expect(hitPoints.keys, containsAll(['hyg-1', 'ngc-NGC1', 'ngc-NGC2']));
      await tester.tapAt(tester.getTopLeft(chart) + hitPoints['ngc-NGC1']!);
      await tester.pumpAndSettle();
      final title = find.byKey(const ValueKey('sky-profile-title'));
      expect(tester.widget<Text>(title).data, 'Example Galaxy');
      expect(find.text('Where to find it'), findsOneWidget);
      expect(find.textContaining('Constellation:'), findsOneWidget);
      expect(find.textContaining('Photo:'), findsNothing);
      await tester.tap(find.byTooltip('Close object details'));
      await tester.pumpAndSettle();
      expect(find.text('Example Galaxy'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('tap a displaced planet label instead of the nearby marker', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => DateTime.utc(2026, 12, 4),
          catalogBundle: _TestCatalogs(),
          observerStore: _MemoryObserverStore(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chart = find.byKey(const ValueKey('sky-map-canvas'));
    final dynamic painter = tester.widget<CustomPaint>(chart).painter;
    final controller = _camera(tester);
    final jupiter = (painter.points as List<(SkyObject, SkyDirection)>)
        .singleWhere((item) => item.$1.id == 'jupiter')
        .$2;
    controller.value = controller.value.look(jupiter).withZoom(1.5);
    await tester.pumpAndSettle();
    final labelLayout = painter.labelLayout as SkyLabelLayout;
    final size = tester.getSize(chart);
    Offset? labelPoint;
    for (var y = 4.0; y < size.height - 4 && labelPoint == null; y += 2) {
      for (var x = 4.0; x < size.width - 4; x += 2) {
        if (labelLayout.hit(Offset(x, y)) == 'jupiter') {
          labelPoint = Offset(x, y);
          break;
        }
      }
    }
    expect(labelPoint, isNotNull);
    await tester.tapAt(tester.getTopLeft(chart) + labelPoint!);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('sky-profile-title'))).data,
      'Jupiter',
    );
    await tester.tap(find.byTooltip('Close object details'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open observing planner'));
    await tester.pumpAndSettle();
    expect(find.text('Plan: Jupiter'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Orion region search opens a profile without a fake map point', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          startExpanded: true,
          clock: () => DateTime.utc(2026, 12, 8),
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final before = _camera(tester).value;
    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Orion constellation');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Orion constellation'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sky-profile-title')), findsOneWidget);
    expect(find.text('Close-up on map'), findsNothing);
    expect(_camera(tester).value, same(before));
    await tester.tap(find.byTooltip('Close object details'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Orion Nebula close-up shows the credited photo, not the constellation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final deeprows = (jsonDecode(File('assets/sky_deep_sky.json').readAsStringSync()) as List)
        .where((row) => row[0] == 'NGC1976').toList();
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          startExpanded: true,
          clock: () => DateTime.utc(2026, 12, 8),
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(deep: jsonEncode(deeprows)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'M42');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Great Orion Nebula'));
    await tester.pumpAndSettle();
    final photo = find.byKey(const ValueKey('map-photo-ngc-NGC1976'));
    expect(photo, findsNothing);
    await tester.tap(find.byTooltip('Object details'));
    await tester.pumpAndSettle();
    expect(find.text('Photo: @astro_.0101'), findsOneWidget);
    expect(find.bySemanticsLabel('Astrophotograph of Great Orion Nebula'), findsOneWidget);
    final closeUp = find.text('Close-up on map');
    final sheet = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(closeUp, 140, scrollable: sheet.first);
    await tester.tap(closeUp);
    await tester.pumpAndSettle();
    expect(photo, findsOneWidget);
    expect(_camera(tester).value.zoom, SkyCamera.maxZoom);
    final controller = _camera(tester);
    controller.value = controller.value.lookLevel(const SkyDirection(0, 0, 1));
    await tester.pumpAndSettle();
    expect(photo, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, skip: !const bool.fromEnvironment('VERIFY_PRIVATE_PHOTOS'));

  testWidgets('zooming reveals Silver Sliver without selecting it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final when = DateTime.utc(2026, 12, 8);
    final rows = (jsonDecode(File('assets/sky_deep_sky.json').readAsStringSync()) as List)
        .where((row) => row[0] == 'NGC891' || row[0] == 'NGC1976').toList();
    final frame = SkyFrame(when, 28.6139, 77.209);
    SkyDirection direction(String id) => frame.direction(SkyObject.fromOpenNgc(
      rows.singleWhere((row) => row[0] == id) as List<dynamic>,
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          startExpanded: true,
          clock: () => when,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(deep: jsonEncode(rows)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final camera = _camera(tester);
    camera.value = camera.value.lookLevel(direction('NGC891'));
    final silver = find.byKey(const ValueKey('map-photo-ngc-NGC891'));
    final orion = find.byKey(const ValueKey('map-photo-ngc-NGC1976'));
    expect(find.byTooltip('Object details'), findsNothing);
    expect(silver, findsNothing);

    // Use the real zoom controls. Never tap the marker or open its profile.
    for (var i = 0; i < 8; i++) {
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
    }
    expect(camera.value.zoom, greaterThan(25));
    expect(silver, findsOneWidget);
    final image = find.descendant(
      of: silver, matching: find.byKey(const ValueKey('sky-close-up-image')),
    );
    for (var i = 0; i < 20 && image.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(image).semanticLabel, 'Astrophotograph of Silver Sliver Galaxy');
    expect(find.text('Photo: @astro_.0101'), findsOneWidget);
    expect(orion, findsNothing);
    expect(find.byTooltip('Object details'), findsNothing);

    camera.value = camera.value.lookLevel(direction('NGC1976'));
    await tester.pumpAndSettle();
    expect(silver, findsNothing);
    expect(orion, findsOneWidget);
    expect(find.byTooltip('Object details'), findsNothing);

    await tester.tap(find.byTooltip('Reset map zoom'));
    await tester.pumpAndSettle();
    expect(silver, findsNothing);
    expect(orion, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, skip: !const bool.fromEnvironment('VERIFY_PRIVATE_PHOTOS'));

  testWidgets('repeated Sky layout changes with a photo keep the route usable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final when = DateTime.utc(2026, 12, 8, 16);
    final rows = (jsonDecode(File('assets/sky_deep_sky.json').readAsStringSync()) as List)
        .where((row) => row[0] == 'NGC891').toList();
    await tester.pumpWidget(
      MaterialApp(home: SkyScreen(
        startExpanded: true,
        clock: () => when,
        observerStore: _MemoryObserverStore(),
        catalogBundle: _TestCatalogs(deep: jsonEncode(rows)),
      )),
    );
    await tester.pumpAndSettle();
    final camera = _camera(tester);
    final frame = SkyFrame(when, 28.6139, 77.209);
    camera.value = camera.value
        .lookLevel(frame.direction(SkyObject.fromOpenNgc(rows.single as List<dynamic>)))
        .withZoom(32);
    final photo = find.byKey(const ValueKey('map-photo-ngc-NGC891'));
    await tester.pumpAndSettle();
    expect(photo, findsOneWidget);

    Future<void> changeMode(String tooltip) async {
      final button = find.byTooltip(tooltip);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_camera(tester), same(camera));
      expect(camera.value.zoom, 32);
    }

    await changeMode('Show Sky controls');
    for (var i = 0; i < 3; i++) {
      await changeMode('Expand sky map');
      await changeMode('Exit expanded sky map');
    }
    await tester.pumpWidget(const SizedBox());
  }, skip: !const bool.fromEnvironment('VERIFY_PRIVATE_PHOTOS'));

  testWidgets('compact chart waits until the photo sheet is removed before expanding', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final deeprows = (jsonDecode(File('assets/sky_deep_sky.json').readAsStringSync()) as List)
        .where((row) => row[0] == 'NGC1976').toList();
    await tester.pumpWidget(MaterialApp(home: SkyScreen(
      clock: () => DateTime.utc(2026, 12, 8),
      observerStore: _MemoryObserverStore(),
      catalogBundle: _TestCatalogs(deep: jsonEncode(deeprows)),
    )));
    await tester.pumpAndSettle();

    final open = tester.widget<IconButton>(find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Search sky objects',
    )).onPressed!;
    open();
    open(); // Two quick activations must not push overlapping searches.
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'M42');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Great Orion Nebula'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Object details'));
    await tester.pumpAndSettle();
    final closeUp = find.text('Close-up on map');
    final scrollable = find.descendant(
      of: find.byType(BottomSheet), matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(closeUp, 140, scrollable: scrollable.first);
    await tester.tap(closeUp);
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byTooltip('Exit expanded sky map', skipOffstage: false), findsNothing);
    await tester.binding.setSurfaceSize(const Size(720, 390));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Exit expanded sky map'), findsOneWidget);
    expect(_camera(tester).value.zoom, SkyCamera.maxZoom);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Exit expanded sky map'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Expand sky map'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nearby choice selects distinct stars without moving the map', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final stars =
        (jsonDecode(File('assets/sky_stars.json').readAsStringSync()) as List)
            .where(
              (row) =>
                  ['Polaris', 'Mizar', 'Alcor', '79Zet UMa'].contains(row[1]),
            )
            .toList();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: SkyScreen(
          clock: () => DateTime.utc(2026, 12, 4),
          catalogBundle: _TestCatalogs(stars: jsonEncode(stars)),
          observerStore: _MemoryObserverStore(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chart = find.byKey(const ValueKey('sky-map-canvas'));
    final controller = _camera(tester);
    await tester.tapAt(tester.getTopLeft(chart) + const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open observing planner'), findsNothing);
    Future<void> select(String target) async {
      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), target);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, target));
      await tester.pumpAndSettle();
    }

    final nearby = find.text('Nearby objects');
    await select('Polaris');
    await _pageReach(tester, find.text('Polaris'), 70);
    expect(nearby, findsNothing);
    await select('Mizar');
    final previous = controller.value;
    await tester.pumpAndSettle();
    await _pageReach(tester, nearby, 85);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(nearby);
    await tester.pumpAndSettle();
    expect(find.text('Near Mizar'), findsOneWidget);
    expect(find.text('Alcor'), findsOneWidget);
    final alcor = find.widgetWithText(ListTile, 'Alcor');
    await tester.ensureVisible(alcor);
    await tester.pumpAndSettle();
    await tester.tap(alcor);
    await tester.pumpAndSettle();
    expect(controller.value, previous);
    expect(find.text('Near Mizar'), findsNothing);
    await tester.tap(find.byTooltip('Open observing planner'));
    await tester.pumpAndSettle();
    expect(find.text('Plan: Alcor'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('locate Sirius in the real chart and keep planner after it sets', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var now = DateTime.utc(2026, 12, 4, 16);
    final stars = File('assets/sky_stars.json').readAsStringSync();
    final sirius = (jsonDecode(stars) as List)
        .map((r) => SkyObject.fromHyg(r as List<dynamic>))
        .singleWhere((o) => o.name == 'Sirius');
    final location = ObserverLocation.newDelhi;
    final frame = SkyFrame(now, location.latitude, location.longitude);
    final position = frame.position(sirius);
    expect(position.alt, inInclusiveRange(0, 10));
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => now,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(
            stars: stars,
            deep: File('assets/sky_deep_sky.json').readAsStringSync(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> reach(Finder finder, double delta) async {
      await _pageReach(tester, finder, delta);
      await tester.pumpAndSettle();
    }

    Future<void> select(String name) async {
      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, name));
      await tester.pumpAndSettle();
    }

    final show = find.text('Show on map');
    final viewer = find.byKey(const ValueKey('sky-map-canvas'));
    final controller = _camera(tester);
    await select('Sirius');
    await reach(show, 100);
    // Search alone leaves the chart at full scale; locate is a deliberate action.
    expect(controller.value.zoom, 1);
    await tester.tap(show);
    await tester.pumpAndSettle();
    final size = tester.getSize(viewer);
    final center = size.center(Offset.zero);
    final focus = controller.value.project(frame.direction(sirius), size)!;
    expect(controller.value.zoom, 2.25);
    expect((focus - center).distance, lessThan(1e-6));
    expect(tester.getCenter(viewer).dy, inInclusiveRange(56, 640));
    final focusedMatrix = controller.value;
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(controller.value, focusedMatrix); // Locate does not auto-follow.

    final earlier = find.text('−1 hour');
    await reach(earlier, -100);
    await tester.tap(earlier);
    await tester.pumpAndSettle();
    await reach(find.text('Below your horizon'), 100);
    expect(show, findsOneWidget);
    await tester.tap(show);
    await tester.pumpAndSettle();
    expect(controller.value.forward.z, lessThan(0));

    expect(find.text('Sirius'), findsOneWidget);
    await tester.tap(find.byTooltip('Open observing planner'));
    await tester.pumpAndSettle();
    expect(find.text('Plan: Sirius'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await select('Polaris');
    await reach(show, 100);
    expect(find.text('Polaris'), findsOneWidget);
    expect(controller.value.zoom, 2.25);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chart filters faint stars and retains a selected target', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1040));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final time = DateTime.utc(2026, 12, 4, 21);
    final observer = ObserverLocation.newDelhi;
    final frame = SkyFrame(time, observer.latitude, observer.longitude);
    final overhead = frame.sidereal;
    final below = wrapDegrees(overhead + 180);
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => time,
          observerStore: _MemoryObserverStore(),
          catalogBundle: _TestCatalogs(
            stars: jsonEncode([
              [1, 'Faint test star', '', overhead, 0, 6.2],
              [2, 'Below-horizon star', '', below, 0, 6.2],
            ]),
            deep: jsonEncode([
              ['NGC999', 'Test galaxy', '', overhead, 0, 8.5, 'Galaxy'],
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    int visibleCount() {
      final dynamic painter = tester
          .widget<CustomPaint>(find.byKey(const ValueKey('sky-map-canvas')))
          .painter;
      return (painter.points as List).length;
    }

    final initial = visibleCount();
    final slider = find.byType(Slider);
    tester.widget<Slider>(slider).onChanged!(6.5);
    await tester.pumpAndSettle();
    expect(visibleCount(), initial + 2);
    final layer = find.text('Plot brighter deep-sky objects');
    await tester.tap(layer);
    await tester.pumpAndSettle();
    expect(visibleCount(), frame.solarSystem().length + 2);
    tester.widget<Slider>(slider).onChanged!(2);
    await tester.pumpAndSettle();
    expect(visibleCount(), frame.solarSystem().length);

    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Faint test star');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Faint test star'));
    await tester.pumpAndSettle();
    expect(visibleCount(), frame.solarSystem().length + 1);
    expect(find.text('Faint test star'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'search a real star, inspect coordinates and edit observing location',
    (tester) async {
      // Keep the chart and selected-object details on screen in this
      // catalog test; a separate test exercises small-screen controls.
      await tester.binding.setSurfaceSize(const Size(800, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: SkyScreen(observerStore: _MemoryObserverStore())),
      );
      // Let the asynchronous asset load complete without waiting for the live clock.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
      expect(find.text('Sky'), findsOneWidget);
      expect(find.text('New Delhi (default)'), findsOneWidget);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Sirius');
      await tester.pump();
      await tester.tap(find.text('Sirius').first);
      await tester.pumpAndSettle();
      await _pageReach(tester, find.text('Sirius'), 130);
      expect(find.text('Sirius'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Alt -?\d')), findsOneWidget);
      expect(find.textContaining(RegExp(r'Az \d')), findsOneWidget);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'NGC 0224');
      await tester.pump();
      await tester.tap(find.text('Andromeda Galaxy').first);
      await tester.pumpAndSettle();
      await _pageReach(tester, find.text('Andromeda Galaxy'), 130);
      expect(find.text('Andromeda Galaxy'), findsOneWidget);

      await tester.tap(find.byTooltip('Set observer location'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '91');
      await tester.tap(find.text('Apply location'));
      await tester.pump();
      expect(find.text('Enter a number from −90 to 90.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '-33.87');
      await tester.enterText(find.byType(TextFormField).last, '151.21');
      await tester.tap(find.text('Apply location'));
      await tester.pumpAndSettle();
      await _pageReach(tester, find.text('-33.870°, 151.210°'), -130);
      expect(find.text('-33.870°, 151.210°'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('time preview stays frozen and live resumes after background', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 3, 23, 59, 20);
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(
          clock: () => now,
          catalogBundle: _TestCatalogs(),
          observerStore: _MemoryObserverStore(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Live · 2026-12-03 23:59:20'), findsOneWidget);

    await tester.tap(find.text('+1 hour'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Preview (paused) · 2026-12-04 00:59:20'),
      findsOneWidget,
    );
    now = now.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 10));
    expect(
      find.textContaining('Preview (paused) · 2026-12-04 00:59:20'),
      findsOneWidget,
    );

    await tester.tap(find.text('Live now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Live · 2026-12-04 00:02:20'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    now = now.add(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    expect(find.textContaining('Live · 2026-12-04 00:02:20'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.textContaining('Live · 2026-12-04 00:02:30'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'catalog retry recovers and planner fits a small large-text phone',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 560));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final catalogs = _TestCatalogs()..fail = true;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.65)),
            child: child!,
          ),
          home: SkyScreen(
            clock: () => DateTime.utc(2026, 12, 3),
            catalogBundle: catalogs,
            observerStore: _MemoryObserverStore(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final retry = find.textContaining('Tap to retry.');
      expect(retry, findsOneWidget);
      catalogs.fail = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'polaris');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Polaris'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open observing planner'));
      await tester.pumpAndSettle();
      expect(find.text('Plan: Polaris'), findsOneWidget);
      expect(find.textContaining('Highest:'), findsOneWidget);
      expect(find.textContaining('No horizon crossing'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'observer persists across map routes and app rebuild, then resets',
    (tester) async {
      final store = _MemoryObserverStore();
      Widget app() => MaterialApp(
        routes: {
          '/': (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.pushNamed(context, '/sky'),
              child: const Text('Open map'),
            ),
          ),
          '/sky': (_) =>
              SkyScreen(observerStore: store, catalogBundle: _TestCatalogs()),
        },
      );
      Future<void> open() async {
        await tester.tap(find.text('Open map'));
        await tester.pumpAndSettle();
      }

      Future<void> editor() async {
        await tester.tap(find.byTooltip('Set observer location'));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(app());
      await open();
      expect(find.text('New Delhi (default)'), findsOneWidget);
      await editor();
      await tester.enterText(find.byType(TextFormField).first, '-33,87');
      await tester.enterText(find.byType(TextFormField).last, '151.21');
      await tester.tap(find.text('Apply location'));
      await tester.pumpAndSettle();
      expect(store.raw, '[-33.87,151.21]');
      expect(find.text('-33.870°, 151.210°'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await open();
      expect(find.text('-33.870°, 151.210°'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app());
      await open();
      expect(find.text('-33.870°, 151.210°'), findsOneWidget);

      await editor();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.raw, '[-33.87,151.21]');
      await editor();
      await tester.tap(find.text('Reset to New Delhi'));
      await tester.pumpAndSettle();
      expect(store.raw, isNull);
      expect(find.text('New Delhi (default)'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await open();
      expect(find.text('New Delhi (default)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('unavailable storage leaves an honest session-only location', (
    tester,
  ) async {
    final store = _MemoryObserverStore()..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: SkyScreen(observerStore: store, catalogBundle: _TestCatalogs()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New Delhi (default)'), findsOneWidget);
    expect(
      find.text('Saved location unavailable. Using New Delhi.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Set observer location'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '90');
    await tester.enterText(find.byType(TextFormField).last, '-180');
    await tester.tap(find.text('Apply location'));
    await tester.pumpAndSettle();
    expect(find.text('90.000°, -180.000°'), findsOneWidget);
    expect(
      find.text('Location change applies for this session only.'),
      findsOneWidget,
    );
    expect(store.raw, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

class _TestCatalogs extends CachingAssetBundle {
  _TestCatalogs({
    this.stars = '[[1,"Polaris","11767",37.95,89.26,2.0]]',
    this.deep = '[]',
  });

  final String stars;
  final String deep;
  bool fail = false;

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (fail) throw StateError('test asset failure');
    return key.endsWith('sky_stars.json') ? stars : deep;
  }
}

class _MemoryObserverStore implements ObserverLocationStore {
  bool fail = false;
  String? raw;

  @override
  Future<ObserverLocation?> load() async {
    if (fail) throw StateError('store unavailable');
    return ObserverLocation.tryDecode(raw);
  }

  @override
  Future<void> save(ObserverLocation? location) async {
    if (fail) throw StateError('store unavailable');
    raw = location?.encode();
  }
}

class _DeferredObserverStore extends _MemoryObserverStore {
  final loaded = Completer<ObserverLocation?>();

  @override
  Future<ObserverLocation?> load() => loaded.future;
}

class _DeferredCatalogs extends _TestCatalogs {
  final ready = Completer<void>();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    await ready.future;
    return super.loadString(key, cache: cache);
  }
}

// Model rootBundle's shared string cache with one unresolved request. Retry
// only gets a fresh future if the screen evicts the pending entry.
class _RetriableCatalogs extends _TestCatalogs {
  _RetriableCatalogs({this.failDeepSky = false});

  final bool failDeepSky;
  final firstStars = Completer<String>();
  bool retry = false;

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    if (!retry && key.endsWith('sky_stars.json')) return firstStars.future;
    if (!retry && failDeepSky) {
      return Future.error(StateError('bad deep-sky response'));
    }
    return super.loadString(key, cache: cache);
  }

  @override
  void evict(String key) {
    if (key.endsWith('sky_stars.json')) retry = true;
    super.evict(key);
  }
}

class _FakeSkyDevice implements SkyDevice {
  final pointing = StreamController<SkyAim>.broadcast();
  int requests = 0;
  bool deny = false;

  @override
  bool get supported => true;

  @override
  Future<ObserverLocation> locate() async {
    requests++;
    if (deny) throw PlatformException(code: 'denied');
    return ObserverLocation.tryCreate(27, 78)!;
  }

  @override
  Stream<SkyAim> aim(ObserverLocation location) => pointing.stream;
}

class _MemoryBookmarks implements TonightBookmarks {
  Set<String> ids = {};
  @override
  Future<Set<String>> load() async => {...ids};
  @override
  Future<void> save(Set<String> values) async {
    ids = {...values};
  }
}

ValueNotifier<SkyCamera> _camera(WidgetTester tester) =>
    tester.widget<SkyMapGestures>(find.byType(SkyMapGestures)).camera;

Future<void> _pageReach(WidgetTester tester, Finder target, num delta) async {
  final page = find.byType(Scrollable).first;
  final top = tester.getTopLeft(page);
  final height = tester.getSize(page).height;
  for (var i = 0; i < 25 && target.hitTestable().evaluate().isEmpty; i++) {
    await tester.dragFrom(
      top + Offset(5, height / 2),
      Offset(0, -delta.toDouble()),
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(target);
}
