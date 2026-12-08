import 'package:celestify_features/sky/sky_camera.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_map_gestures.dart';
import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:celestify_features/ui/celestify_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'manual drags at 1x pan below the horizon and do not scroll the page',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: SkyScreen(
            observerStore: _Observer(),
            catalogBundle: _Fixture(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chart = find.byKey(const ValueKey('sky-map-canvas'));
      final camera = tester
          .widget<SkyMapGestures>(find.byType(SkyMapGestures))
          .camera;
      final initialTop = tester.getTopLeft(chart);
      final viewport = tester.getSize(chart);
      final mid = viewport.center(Offset.zero);
      await tester.dragFrom(
        tester.getCenter(chart) + const Offset(-50, 40),
        const Offset(100, 0),
      );
      await tester.pumpAndSettle();
      expect(camera.value.upAt(Offset(0, mid.dy), viewport), closeTo(0, 1e-12));
      expect(
        camera.value.upAt(Offset(viewport.width, mid.dy), viewport),
        closeTo(0, 1e-12),
      );
      for (var i = 0; i < 3; i++) {
        await tester.drag(chart, const Offset(0, -125));
        await tester.pumpAndSettle();
      }
      expect(camera.value.forward.z, lessThan(-.7));
      expect(camera.value.zoom, 1);
      expect(tester.getTopLeft(chart), initialTop);
      final afterUp = camera.value.forward;
      await tester.drag(chart, const Offset(85, 55));
      await tester.pumpAndSettle();
      expect(camera.value.forward.dot(afterUp), lessThan(.99));
      final afterDiagonal = camera.value.forward;
      await tester.drag(chart, const Offset(-130, 0));
      await tester.pumpAndSettle();
      expect(camera.value.forward.dot(afterDiagonal), lessThan(.995));
      expect(camera.value.forward.z, closeTo(afterDiagonal.z, 1e-12));
      expect(camera.value.right.z, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('short landscape supports time, layer, location and planner', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(700, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        theme: celestifyTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: SkyScreen(
          observerStore: _Observer(),
          catalogBundle: _Fixture(),
          clock: () => DateTime.utc(2026, 12, 4, 21),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final addHour = find.text('+1 hour');
    await tester.tap(addHour);
    await tester.pumpAndSettle();
    expect(find.textContaining('22:00:00'), findsOneWidget);
    await tester.tap(find.text('Live now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('21:00:00'), findsOneWidget);
    final layer = find.widgetWithText(
      FilterChip,
      'Plot brighter deep-sky objects',
    );
    await _pageReach(tester, layer, 100);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(layer).selected, isTrue);
    await tester.tap(layer);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(layer).selected, isFalse);
    final magnitude = find.byType(Slider);
    await tester.ensureVisible(magnitude);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(magnitude) + const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(magnitude).value, isNot(5));

    await tester.tap(find.byTooltip('Set observer location'));
    await tester.pumpAndSettle();
    final latitude = find.byType(TextFormField).first;
    await tester.ensureVisible(latitude);
    await tester.pumpAndSettle();
    expect(latitude.hitTestable(), findsOneWidget);
    await tester.tap(latitude);
    await tester.enterText(latitude, '-33.87');
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final longitude = find.byType(TextFormField).last;
    await tester.ensureVisible(longitude);
    await tester.pumpAndSettle();
    expect(longitude.hitTestable(), findsOneWidget);
    await tester.tap(longitude);
    await tester.enterText(longitude, '151.21');
    await tester.tap(find.text('Apply location'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Moon');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Moon'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open observing planner'));
    await tester.pumpAndSettle();
    expect(find.text('Plan: Moon'), findsOneWidget);
    final close = find.widgetWithText(TextButton, 'Close');
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('zoom preserves the normalized chart center after rotation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: celestifyTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: SkyScreen(observerStore: _Observer(), catalogBundle: _Fixture()),
      ),
    );
    await tester.pumpAndSettle();
    final chart = find.byKey(const ValueKey('sky-map-canvas'));
    final transform = tester
        .widget<SkyMapGestures>(find.byType(SkyMapGestures))
        .camera;
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    // A deliberate off-center, finite pan in portrait chart coordinates.
    transform.value = transform.value.look(
      SkyDirection.fromHorizon(const Horizon(230, -30)),
    );
    await tester.pumpAndSettle();
    Offset anchor() {
      final size = tester.getSize(chart);
      final direction = transform.value.ray(size.center(Offset.zero), size);
      return Offset(direction.x, direction.z);
    }

    final portrait = anchor();
    await tester.binding.setSurfaceSize(const Size(700, 320));
    await tester.pumpAndSettle();
    await _pageReach(tester, chart, 60);
    expect(tester.getSize(chart).width, lessThan(390));
    expect(transform.value.zoom, closeTo(1.5, 1e-8));
    expect(anchor().dx, closeTo(portrait.dx, 1e-8));
    expect(anchor().dy, closeTo(portrait.dy, 1e-8));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    expect(anchor().dx, closeTo(portrait.dx, 1e-8));
    expect(anchor().dy, closeTo(portrait.dy, 1e-8));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('map zoom has reachable gesture-free bounds and reset', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: celestifyTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.65)),
          child: child!,
        ),
        home: SkyScreen(observerStore: _Observer(), catalogBundle: _Fixture()),
      ),
    );
    await tester.pumpAndSettle();

    Finder control(String name) => find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == name,
      description: name,
    );
    final plus = control('Zoom in');
    final minus = control('Zoom out');
    final reset = control('Reset map zoom');
    final chart = find.byKey(const ValueKey('sky-map-canvas'));
    final transform = tester
        .widget<SkyMapGestures>(find.byType(SkyMapGestures))
        .camera;
    double scale() => transform.value.zoom;

    expect(plus, findsOneWidget);
    expect(minus, findsOneWidget);
    expect(tester.getSize(plus).shortestSide, greaterThanOrEqualTo(48));
    expect(tester.widget<IconButton>(minus).onPressed, isNull);
    expect(tester.widget<IconButton>(reset).onPressed, isNull);

    await tester.tap(plus);
    await tester.pump();
    expect(scale(), closeTo(1.5, 1e-9));
    expect(
      transform.value.forward.dot(SkyCamera.home.forward),
      closeTo(1, 1e-9),
    );
    expect(find.text('1.5×'), findsOneWidget);

    await tester.tap(minus);
    await tester.pump();
    expect(scale(), 1);
    for (var i = 0; i < 11; i++) {
      if (tester.widget<IconButton>(plus).onPressed != null) {
        await tester.tap(plus);
        await tester.pump();
      }
    }
    expect(scale(), SkyCamera.maxZoom);
    expect(tester.widget<IconButton>(plus).onPressed, isNull);
    expect(find.text('${SkyCamera.maxZoom.toInt()}×'), findsOneWidget);
    await tester.tap(reset);
    await tester.pump();
    expect(scale(), 1);
    expect(transform.value, same(SkyCamera.home));
    // Zoom buttons must share the same controller as the existing pinch.
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    final focal = tester.getCenter(chart);
    final left = await tester.startGesture(
      focal - const Offset(40, 0),
      pointer: 1,
    );
    final right = await tester.startGesture(
      focal + const Offset(40, 0),
      pointer: 2,
    );
    for (var i = 0; i < 5; i++) {
      await left.moveBy(const Offset(-12, 0));
      await right.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(scale(), greaterThan(1));
    await _pageReach(tester, reset, -90);
    expect(tester.widget<IconButton>(reset).onPressed, isNotNull);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pump();
    expect(scale(), 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

class _Observer implements ObserverLocationStore {
  @override
  Future<ObserverLocation?> load() async => null;

  @override
  Future<void> save(ObserverLocation? location) async {}
}

class _Fixture extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async => '[]';
}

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
