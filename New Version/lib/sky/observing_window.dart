import 'sky_math.dart';

enum CrossingKind { rise, set }

typedef HorizonCrossing = ({DateTime time, CrossingKind kind});
typedef AltitudeSample = ({DateTime time, double altitude});
typedef DarkObservingPeriod = ({DateTime start, DateTime end});

class ObservingWindow {
  const ObservingWindow(this.peak, this.crossings, {this.darkPeriods});
  final AltitudeSample peak;
  final List<HorizonCrossing> crossings;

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

  double darkness(DateTime instant) {
    final frame = SkyFrame(instant, latitude, longitude);
    final sun = frame.sun();
    if (sun == null) return double.nan;
    return astronomicalDarkSunAltitude - frame.position(sun).alt;
  }

  final daylightBoundary = scanAltitudeWindow(start, darkness);
  if (daylightBoundary == null) return geometric;

  // Both scans refine crossings independently, including short grazing
  // intervals. Combine boundaries before deciding if each interval is dark.
  final cuts = {
    start,
    ...geometric.crossings.map((event) => event.time),
    ...daylightBoundary.crossings.map((event) => event.time),
    start.add(const Duration(hours: 24)),
  }.toList()..sort();
  final darkPeriods = <DarkObservingPeriod>[];
  for (var i = 0; i + 1 < cuts.length; i++) {
    final a = cuts[i], b = cuts[i + 1];
    final mid = a.add(b.difference(a) ~/ 2);
    if (altitude(mid) <= 0 || darkness(mid) <= 0) continue;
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
  return ObservingWindow(peak, List.unmodifiable(crossings));
}
