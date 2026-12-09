import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/observing_window.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_visibility_graph.dart';
import 'package:celestify_features/sky/tonight.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _orion = SkyObject(
  'm42',
  'Orion Nebula',
  'M42',
  Equatorial(83.8187, -5.3897),
  4,
  deepSkyType: 'Nebula',
);

void main() {
  test('moon labels and fractions match USNO primary phase fixtures', () {
    // USNO: https://aa.usno.navy.mil/calculated/moon/phases?year=2026
    const fixtures = [
      (9, 0, 52, 'New Moon', 0.0),
      (17, 5, 42, 'First quarter', .5),
      (24, 1, 28, 'Full Moon', 1.0),
      (30, 18, 59, 'Last quarter', .5),
    ];
    for (final (day, hour, minute, label, illumination) in fixtures) {
      final time = DateTime.utc(2026, 12, day, hour, minute);
      final phase = lunarPhase(SkyFrame(time, 28.6, 77.2))!;
      expect(phase.label, label);
      expect(phase.illumination, closeTo(illumination, .015));
      expect(lunarPhase(SkyFrame(time, -67, -165)), phase);
    }
    expect(lunarPhase(SkyFrame(DateTime.utc(2051), 0, 0)), isNull);
  });

  test('twilight timings bracket true solar thresholds and plan windows', () {
    final start = DateTime.utc(2026, 12, 8, 11);
    const location = ObserverLocation.newDelhi;
    final plan = planTonight(start, location, [_orion]);
    final twilight = plan.twilight!;
    expect(twilight.events.map((entry) => entry.kind), [
      TwilightEventKind.eveningStarts,
      TwilightEventKind.dusk,
      TwilightEventKind.dawn,
      TwilightEventKind.morningEnds,
    ]);
    for (final event in twilight.events) {
      final threshold = switch (event.kind) {
        TwilightEventKind.dusk || TwilightEventKind.dawn => -18.0,
        _ => -12.0,
      };
      final frame = SkyFrame(event.time, location.latitude, location.longitude);
      expect(frame.position(frame.sun()!).alt, closeTo(threshold, .01));
    }
    // NASA/JPL Horizons DE441, Sun 10, observer 77.209 E / 28.6139 N,
    // sea level, AIRLESS azimuth/elevation (quantity 4), five-minute samples.
    // Linearly interpolated threshold crossings in minutes since start.
    const horizons = [109.481, 138.244, 788.174, 816.955];
    for (var i = 0; i < twilight.events.length; i++) {
      final elapsed = twilight.events[i].time.difference(start);
      expect(elapsed.inMilliseconds / 60000, closeTo(horizons[i], .1));
    }
    expect(plan.darkStart, twilight.events[1].time);
    expect(plan.darkEnd, twilight.events[2].time);
    final target = plan.targets.singleWhere(
      (entry) => entry.object.id == 'm42',
    );
    expect(target.start.isBefore(plan.darkStart!), isFalse);
    expect(target.end.isAfter(plan.darkEnd!), isFalse);
    expect(plan.moon!.time.isAfter(plan.darkStart!), isTrue);
    expect(plan.moon!.time.isBefore(plan.darkEnd!), isTrue);
  });

  test(
    'polar day/night and a clipped dark interval invent no twilight events',
    () {
      final day = twilightSchedule(DateTime.utc(2026, 6, 21), 89, 16)!;
      expect(day.events, isEmpty);
      expect(day.darkPeriods, isEmpty);

      final night = twilightSchedule(DateTime.utc(2026, 12, 21), 89, 16)!;
      expect(night.darkThroughout, isTrue);
      expect(night.events, isEmpty);

      final start = DateTime.utc(2026, 12, 9);
      final clipped = twilightSchedule(start, 28.6, 77.2)!;
      expect(clipped.darkPeriods.first.start, start);
      expect(clipped.events.any((event) => event.time == start), isFalse);
      expect(twilightSchedule(DateTime.utc(2050, 12, 31, 12), 0, 0), isNull);
    },
  );

  testWidgets('visibility graph and twilight fit 320px at 2x text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final start = DateTime.utc(2026, 12, 8, 11);
    final window = observingWindow(_orion, start, 28.6, 77.2)!;
    expect(window.samples.first.time, start);
    expect(window.samples.last.time, start.add(const Duration(hours: 24)));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                SkyVisibilityGraph(window: window),
                AstronomicalTwilightSummary(schedule: window.twilight!),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Altitude over 24 hours'), findsOneWidget);
    expect(
      find.textContaining('shaded when the Sun is below −18°'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Astronomical dawn · darkness ends:'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
