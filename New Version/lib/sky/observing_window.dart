import 'sky_math.dart';

enum CrossingKind { rise, set }

typedef HorizonCrossing = ({DateTime time, CrossingKind kind});
typedef AltitudeSample = ({DateTime time, double altitude});
typedef DarkObservingPeriod = ({DateTime start, DateTime end});

const observingDuration = Duration(hours: 24);

enum TwilightEventKind {
  eveningStarts('Evening astronomical twilight starts'),
  dusk('Astronomical dusk · darkness begins'),
  dawn('Astronomical dawn · darkness ends'),
  morningEnds('Morning astronomical twilight ends');

  const TwilightEventKind(this.label);
  final String label;
}

typedef TwilightEvent = ({DateTime time, TwilightEventKind kind});

class TwilightSchedule {
  const TwilightSchedule(this.events, this.darkPeriods);
  final List<TwilightEvent> events;
  final List<DarkObservingPeriod> darkPeriods;

  bool get darkThroughout =>
      darkPeriods.length == 1 &&
      darkPeriods.single.end.difference(darkPeriods.single.start) ==
          observingDuration;
}

/// Solar center crossings of −12° and −18° within the next 24 hours, plus
/// contiguous darkness intervals. Clipped intervals are not dusk/dawn events.
/// Source for twilight conventions: https://www.weather.gov/fsd/twilight.
TwilightSchedule? twilightSchedule(
  DateTime start,
  double latitude,
  double longitude,
) {
  start = start.toUtc();
  final cache = <DateTime, double>{};
  double sunAltitude(DateTime time) => cache.putIfAbsent(time, () {
    final frame = SkyFrame(time, latitude, longitude);
    final sun = frame.sun();
    return sun == null ? double.nan : frame.position(sun).alt;
  });
  double darkness(DateTime time) =>
      astronomicalDarkSunAltitude - sunAltitude(time);
  final astronomical = scanAltitudeWindow(start, darkness);
  if (astronomical == null) return null;
  final nautical = scanAltitudeWindow(start, (time) => -12 - sunAltitude(time));
  if (nautical == null) return null;
  final events = <TwilightEvent>[
    for (final event in astronomical.crossings)
      (
        time: event.time,
        kind: event.kind == CrossingKind.rise
            ? TwilightEventKind.dusk
            : TwilightEventKind.dawn,
      ),
    for (final event in nautical.crossings)
      (
        time: event.time,
        kind: event.kind == CrossingKind.rise
            ? TwilightEventKind.eveningStarts
            : TwilightEventKind.morningEnds,
      ),
  ]..sort((a, b) => a.time.compareTo(b.time));
  final edges = [
    start,
    ...astronomical.crossings.map((event) => event.time),
    start.add(observingDuration),
  ];
  final periods = <DarkObservingPeriod>[
    for (var i = 0; i + 1 < edges.length; i++)
      if (darkness(edges[i].add(edges[i + 1].difference(edges[i]) ~/ 2)) > 0)
        (start: edges[i], end: edges[i + 1]),
  ];
  return TwilightSchedule(
    List.unmodifiable(events),
    List.unmodifiable(periods),
  );
}

class ObservingWindow {
  const ObservingWindow(
    this.peak,
    this.crossings, {
    this.darkPeriods,
    this.samples = const [],
    this.twilight,
  });
  final AltitudeSample peak;
  final List<HorizonCrossing> crossings;
  final List<AltitudeSample> samples;
  final TwilightSchedule? twilight;

  /// Above the geometric horizon while the Sun is below −18°. Null means
  /// the model cannot determine darkness for the whole 24-hour window.
  final List<DarkObservingPeriod>? darkPeriods;
}

/// Find geometric horizon crossings and the highest point in the next
/// 24 hours, plus the subset that overlaps astronomical darkness. Moving
/// bodies are recomputed for every sample.
ObservingWindow? observingWindow(
  SkyObject target,
  DateTime start,
  double latitude,
  double longitude, {
  bool includeDarkness = true,
}) {
  start = start.toUtc();
  double altitude(DateTime instant) {
    final frame = SkyFrame(instant, latitude, longitude);
    if (!target.isPlanetary) return frame.position(target).alt;
    for (final body in frame.solarSystem()) {
      if (body.id == target.id) return frame.position(body).alt;
    }
    return double.nan;
  }

  final geometric = scanAltitudeWindow(start, altitude);
  if (geometric == null || !includeDarkness) return geometric;

  final twilight = twilightSchedule(start, latitude, longitude);
  if (twilight == null) return geometric;

  // Intersect the refined up/dark boundaries before filtering the intervals.
  final cuts = {
    start,
    ...geometric.crossings.map((event) => event.time),
    for (final period in twilight.darkPeriods) ...[period.start, period.end],
    start.add(observingDuration),
  }.toList()..sort();
  final darkPeriods = <DarkObservingPeriod>[];
  for (var i = 0; i + 1 < cuts.length; i++) {
    final a = cuts[i], b = cuts[i + 1];
    final mid = a.add(b.difference(a) ~/ 2);
    if (altitude(mid) <= 0 ||
        !twilight.darkPeriods.any(
          (period) => !mid.isBefore(period.start) && mid.isBefore(period.end),
        )) {
      continue;
    }
    if (darkPeriods.isNotEmpty && darkPeriods.last.end == a) {
      final previous = darkPeriods.removeLast();
      darkPeriods.add((start: previous.start, end: b));
    } else {
      darkPeriods.add((start: a, end: b));
    }
  }
  return ObservingWindow(
    geometric.peak,
    geometric.crossings,
    darkPeriods: List.unmodifiable(darkPeriods),
    samples: geometric.samples,
    twilight: twilight,
  );
}

/// Ten-minute samples, with local extrema refined before crossing detection
/// to recover short grazing windows. Not a terrain or refraction forecast.
ObservingWindow? scanAltitudeWindow(
  DateTime start,
  double Function(DateTime) altitude,
) {
  start = start.toUtc();
  AltitudeSample sample(DateTime t) => (time: t, altitude: altitude(t));
  final samples = [
    for (var i = 0; i <= 144; i++) sample(start.add(Duration(minutes: i * 10))),
  ];
  if (samples.any((s) => !s.altitude.isFinite)) return null;

  AltitudeSample refine(DateTime left, DateTime right, bool maximum) {
    while (right.difference(left).inSeconds > 2) {
      final step = right.difference(left).inMicroseconds ~/ 3;
      final a = left.add(Duration(microseconds: step));
      final b = right.subtract(Duration(microseconds: step));
      if ((altitude(a) < altitude(b)) == maximum) {
        left = a;
      } else {
        right = b;
      }
    }
    return sample(left.add(right.difference(left) ~/ 2));
  }

  final extrema = <AltitudeSample>[];
  for (var i = 0; i + 1 < samples.length; i++) {
    final a = samples[i], b = samples[i + 1];
    // Also refine the boundary intervals: a grazing window just after the
    // start or before the end can be invisible in the ten-minute samples.
    if (i == 0 || i + 2 == samples.length) {
      extrema.add(refine(a.time, b.time, true));
      extrema.add(refine(a.time, b.time, false));
    }
    if (i == 0) continue;
    final prev = samples[i - 1];
    final up = a.altitude > prev.altitude && a.altitude >= b.altitude;
    final down = a.altitude < prev.altitude && a.altitude <= b.altitude;
    if (up || down) extrema.add(refine(prev.time, b.time, up));
  }
  final ordered = [...samples, ...extrema]
    ..sort((a, b) => a.time.compareTo(b.time));
  final peak = ordered.reduce((a, b) => a.altitude >= b.altitude ? a : b);
  final crossings = <HorizonCrossing>[];
  AltitudeSample? previous;
  for (final current in ordered) {
    // Skip exact-zero samples: if a curve touches but does not cross
    // the horizon, the nonzero samples on either side have the same sign.
    if (current.altitude.abs() <= 1e-10) continue;
    final last = previous;
    previous = current;
    if (last == null || (last.altitude > 0) == (current.altitude > 0)) {
      continue;
    }
    final up = current.altitude > 0;
    var left = last.time, right = current.time;
    while (right.difference(left).inMicroseconds > 1000000) {
      final mid = left.add(right.difference(left) ~/ 2);
      if ((altitude(mid) > 0) == up) {
        right = mid;
      } else {
        left = mid;
      }
    }
    crossings.add((
      time: left.add(right.difference(left) ~/ 2),
      kind: up ? CrossingKind.rise : CrossingKind.set,
    ));
  }
  return ObservingWindow(
    peak,
    List.unmodifiable(crossings),
    samples: List.unmodifiable(ordered),
  );
}
