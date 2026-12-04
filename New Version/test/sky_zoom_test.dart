import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('short landscape supports time, layer, location and planner', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(700, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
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
    final list = find.byType(Scrollable).first;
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
    await tester.scrollUntilVisible(layer, 100, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(layer);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(layer).selected, isTrue);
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
    final chart = find.byType(InteractiveViewer);
    final transform = tester
        .widget<InteractiveViewer>(chart)
        .transformationController!;
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    // A deliberate off-center, finite pan in portrait chart coordinates.
    transform.value = Matrix4.diagonal3Values(1.5, 1.5, 1.5)
      ..setTranslationRaw(-130, -30, 0);
    await tester.pumpAndSettle();
    Offset anchor() {
      final size = tester.getSize(chart);
      return transform.toScene(size.center(Offset.zero)) / size.width;
    }

    final portrait = anchor();
    await tester.binding.setSurfaceSize(const Size(700, 320));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      chart,
      60,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getSize(chart).width, lessThan(390));
    expect(transform.value.getMaxScaleOnAxis(), closeTo(1.5, 1e-8));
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
    final chart = find.byType(InteractiveViewer);
    final transform = tester
        .widget<InteractiveViewer>(chart)
        .transformationController!;
    double scale() => transform.value.getMaxScaleOnAxis();
    final center = tester.getSize(chart).center(Offset.zero);

    expect(plus, findsOneWidget);
    expect(minus, findsOneWidget);
    expect(tester.getSize(plus).shortestSide, greaterThanOrEqualTo(48));
    expect(tester.widget<IconButton>(minus).onPressed, isNull);
    expect(tester.widget<IconButton>(reset).onPressed, isNull);

    await tester.tap(plus);
    await tester.pump();
    expect(scale(), closeTo(1.5, 1e-9));
    expect(transform.toScene(center).dx, closeTo(center.dx, 1e-9));
    expect(transform.toScene(center).dy, closeTo(center.dy, 1e-9));
    expect(find.text('1.5×'), findsOneWidget);

    await tester.tap(minus);
    await tester.pump();
    expect(scale(), 1);
    for (var i = 0; i < 6; i++) {
      if (tester.widget<IconButton>(plus).onPressed != null) {
        await tester.tap(plus);
        await tester.pump();
      }
    }
    expect(scale(), 8);
    expect(tester.widget<IconButton>(plus).onPressed, isNull);
    expect(find.text('8×'), findsOneWidget);
    await tester.tap(reset);
    await tester.pump();
    expect(scale(), 1);
    expect(transform.toScene(center), center);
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
    await tester.scrollUntilVisible(
      reset,
      -90,
      scrollable: find.byType(Scrollable).first,
    );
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
