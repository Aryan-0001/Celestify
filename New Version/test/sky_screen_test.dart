import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_screen.dart';

void main() {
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
      final count = RegExp(r'(\d+) objects above the geometric horizon');
      final label = tester.widget<Text>(find.textContaining(count)).data!;
      return int.parse(count.firstMatch(label)!.group(1)!);
    }

    final initial = visibleCount();
    final slider = find.byType(Slider);
    tester.widget<Slider>(slider).onChanged!(6.5);
    await tester.pumpAndSettle();
    expect(visibleCount(), initial + 1);
    final layer = find.text('Plot brighter deep-sky objects');
    await tester.tap(layer);
    await tester.pumpAndSettle();
    expect(visibleCount(), initial + 2);
    tester.widget<Slider>(slider).onChanged!(2);
    await tester.pumpAndSettle();
    expect(visibleCount(), initial + 1);

    await tester.tap(find.byTooltip('Search sky objects'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Faint test star');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Faint test star'));
    await tester.pumpAndSettle();
    expect(visibleCount(), initial + 2);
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
      await tester.scrollUntilVisible(
        find.text('Sirius'),
        130,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Sirius'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Alt -?\d')), findsOneWidget);
      expect(find.textContaining(RegExp(r'Az \d')), findsOneWidget);

      await tester.tap(find.byTooltip('Search sky objects'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'NGC 0224');
      await tester.pump();
      await tester.tap(find.text('Andromeda Galaxy').first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Andromeda Galaxy'),
        130,
        scrollable: find.byType(Scrollable).first,
      );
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
      await tester.scrollUntilVisible(
        find.text('-33.870°, 151.210°'),
        -130,
        scrollable: find.byType(Scrollable).first,
      );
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
