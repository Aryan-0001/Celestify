import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:celestify_features/sky/sky_screen.dart';

void main() {
  testWidgets(
    'search a real star, inspect coordinates and edit observing location',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SkyScreen()));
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
      expect(find.text('Sirius'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Alt -?\d')), findsOneWidget);
      expect(find.textContaining(RegExp(r'Az \d')), findsOneWidget);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'NGC 0224');
      await tester.pump();
      await tester.tap(find.text('Andromeda Galaxy').first);
      await tester.pumpAndSettle();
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
        home: SkyScreen(clock: () => now, catalogBundle: _TestCatalogs()),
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
}

class _TestCatalogs extends CachingAssetBundle {
  bool fail = false;

  @override
  Future<ByteData> load(String key) => throw UnimplementedError();

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (fail) throw StateError('test asset failure');
    return key.endsWith('sky_stars.json')
        ? '[[1,"Polaris","11767",37.95,89.26,2.0]]'
        : '[]';
  }
}
