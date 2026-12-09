import 'package:celestify_features/home/developer_about.dart';
import 'package:celestify_features/home/tonight_preview.dart';
import 'package:celestify_features/main.dart';
import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/tonight.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _best = DateTime.utc(2026, 12, 9, 2);

final TonightTarget _target = (
  object: const SkyObject(
    'ngc-1976',
    'Orion Nebula',
    'M42',
    Equatorial(83, -5),
    4,
  ),
  start: _best.subtract(const Duration(hours: 1)),
  end: _best.add(const Duration(hours: 1)),
  best: _best,
  altitude: 57,
  moonPenalty: .1,
  score: 55,
);

Future<TonightPreview> _load() async => (
  location: ObserverLocation.newDelhi,
  plan: (
    darkStart: _target.start,
    darkEnd: _target.end,
    targets: [_target],
    ephemerisAvailable: true,
    twilight: null,
    moon: (time: _best, label: 'New Moon', illumination: .02),
  ),
);

void main() {
  testWidgets('both tools fit a 360-pixel mobile viewport', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: CelestifyHome(loadTonight: _load)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tonight’s top targets'), findsOneWidget);
    expect(find.text('Orion Nebula'), findsOneWidget);
    expect(find.textContaining('Above 30°:'), findsOneWidget);
    expect(find.textContaining('New Moon · 2% illuminated'), findsOneWidget);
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
          home: const CelestifyHome(loadTonight: _load),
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

  testWidgets(
    'target passes its observing time and location reloads on return',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CelestifyHome(
            loadTonight: () {
              calls++;
              return _load();
            },
          ),
          routes: {
            '/sky': (context) {
              final target =
                  ModalRoute.settingsOf(context)!.arguments! as TonightTarget;
              return Scaffold(
                body: Text(
                  '${target.object.alias} ${target.best.toIso8601String()}',
                ),
              );
            },
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Orion Nebula'));
      await tester.pumpAndSettle();
      expect(find.text('M42 ${_best.toIso8601String()}'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(calls, 2);
    },
  );

  testWidgets('menu opens About and sends exact profile URL', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: const CelestifyHome(loadTonight: _load),
        routes: {
          '/about': (_) => DeveloperAbout(
            openLink: (uri) async {
              opened = uri;
              return true;
            },
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('About the Developer'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("I'm a developer passionate about astronomy"),
      findsOneWidget,
    );
    await tester.tap(find.text('@astro_.0101'));
    await tester.pumpAndSettle();
    expect(opened.toString(), 'https://www.instagram.com/astro_.0101/');
  });
}
