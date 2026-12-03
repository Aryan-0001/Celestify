import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
