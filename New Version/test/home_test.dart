import 'package:celestify_features/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('both tools fit a 360-pixel mobile viewport', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CelestifyFeaturesApp());
    await tester.pumpAndSettle();

    expect(find.text('Sky'), findsOneWidget);
    expect(find.text('Stacking'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'home tool links remain reachable at 2× text on a narrow screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const CelestifyHome(),
          routes: {
            '/sky': (_) => const Scaffold(body: Text('Sky destination')),
            '/stacking': (_) =>
                const Scaffold(body: Text('Stacking destination')),
          },
        ),
      );
      final scrollable = find.byType(Scrollable);
      for (final tool in ['Sky', 'Stacking']) {
        final label = find.text(tool);
        await tester.scrollUntilVisible(label, 90, scrollable: scrollable);
        await tester.pumpAndSettle();
        final tile = find.widgetWithText(ListTile, tool);
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
        expect(label.hitTestable(), findsOneWidget);
        await tester.tap(label);
        await tester.pumpAndSettle();
        expect(find.text('$tool destination'), findsOneWidget);
        Navigator.of(tester.element(find.text('$tool destination'))).pop();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );
}
