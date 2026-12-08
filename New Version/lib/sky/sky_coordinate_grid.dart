import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'sky_camera.dart';
import 'sky_math.dart';

const _rad = math.pi / 180;
const _steps = <double>[
  1 / 60,
  2 / 60,
  5 / 60,
  10 / 60,
  .25,
  1 / 3,
  .5,
  1,
  2,
  5,
  10,
  15,
  20,
  30,
  45,
  60,
];

double _niceStep(double minimum) =>
    _steps.firstWhere((step) => step >= minimum, orElse: () => _steps.last);

typedef SkyGridCurve = ({
  bool isAltitude,
  double degrees,
  Path path,
  Offset? label,
});

/// Trace the observer's altitude/azimuth coordinates through the same
/// perspective as the stars. Only sample angles in the viewport's enclosing
/// spherical cap, which bounds the work even at extreme zoom.
List<SkyGridCurve> buildSkyCoordinateGrid(
  SkyCamera camera,
  Size size,
  Rect labelBounds,
) {
  if (size.isEmpty) return const [];
  final center = size.center(Offset.zero);
  final focal = camera.focalLength(size);
  final radius = math.atan(center.distance / focal);
  final pitch = math.asin(camera.forward.z.clamp(-1, 1));
  final bearing = math.atan2(camera.forward.x, camera.forward.y) / _rad;
  final altitudeMin = math.max(-90.0, (pitch - radius) / _rad);
  final altitudeMax = math.min(90.0, (pitch + radius) / _rad);
  final includesPole = pitch.abs() + radius >= math.pi / 2 - 1e-7;
  final azLimit = includesPole
      ? 180.0
      : math.asin((math.sin(radius) / math.cos(pitch)).clamp(0.0, 1.0)) / _rad;
  final azMin = includesPole ? 0.0 : bearing - azLimit;
  final azMax = includesPole ? 360.0 : bearing + azLimit;
  final altStep = _niceStep((altitudeMax - altitudeMin) / 8);
  final azStep = _niceStep((azMax - azMin) / (includesPole ? 12 : 8));
  final bounds = Offset.zero & size;
  final result = <SkyGridCurve>[];

  Offset? project(double az, double alt) {
    final direction = SkyDirection.fromHorizon(Horizon(az, alt));
    final depth = direction.dot(camera.forward);
    if (depth <= .001) return null;
    return Offset(
      center.dx + direction.dot(camera.right) * focal / depth,
      center.dy - direction.dot(camera.up) * focal / depth,
    );
  }

  void trace(bool altitude, double degrees, double start, double end) {
    final samples = ((end - start) / 3).ceil().clamp(28, 120);
    final path = Path();
    Offset? previous;
    Offset? label;
    var best = double.infinity;
    var hasInk = false;
    for (var i = 0; i <= samples; i++) {
      final angle = start + (end - start) * i / samples;
      final point = altitude
          ? project(angle, degrees)
          : project(degrees, angle);
      if (previous != null && point != null) {
        final segment = _clipSegment(bounds, previous, point);
        if (segment != null) {
          final (a, b) = segment;
          if ((a - b).distanceSquared > 1e-5) {
            path.moveTo(a.dx, a.dy);
            path.lineTo(b.dx, b.dy);
            hasInk = true;
          }
        }
        final interior = _clipSegment(labelBounds, previous, point);
        if (interior != null) {
          for (final p in [interior.$1, interior.$2]) {
            final score = altitude
                ? math.min(
                    (p.dx - labelBounds.left).abs(),
                    (labelBounds.right - p.dx).abs(),
                  )
                : math.min(
                    (p.dy - labelBounds.top).abs(),
                    (labelBounds.bottom - p.dy).abs(),
                  );
            if (score < best) {
              best = score;
              label = p;
            }
          }
        }
      }
      previous = point;
    }
    if (hasInk) {
      result.add((
        isAltitude: altitude,
        degrees: degrees,
        path: path,
        label: best <= 22 ? label : null,
      ));
    }
  }

  for (
    var i = (altitudeMin / altStep).ceil();
    i <= (altitudeMax / altStep).floor();
    i++
  ) {
    final angle = i * altStep;
    // Altitude zero already has a dedicated horizon line.
    if (i != 0 && angle.abs() < 89.99999) trace(true, angle, azMin, azMax);
  }
  for (var i = (azMin / azStep).ceil(); i <= (azMax / azStep).floor(); i++) {
    final angle = i * azStep;
    if (!includesPole || angle < 360 - 1e-8) {
      trace(false, wrapDegrees(angle), altitudeMin, altitudeMax);
    }
  }
  return result;
}

// Liang–Barsky line clipping. Keeping the finite front-hemisphere projection
// until clipping reaches the actual viewport edges without connecting the back.
(Offset, Offset)? _clipSegment(Rect rect, Offset a, Offset b) {
  if (rect.isEmpty) return null;
  final delta = b - a;
  var lo = 0.0;
  var hi = 1.0;
  bool edge(double p, double q) {
    if (p.abs() < 1e-10) return q >= 0;
    final t = q / p;
    if (p < 0) {
      lo = math.max(lo, t);
    } else {
      hi = math.min(hi, t);
    }
    return lo <= hi;
  }

  if (!edge(-delta.dx, a.dx - rect.left) ||
      !edge(delta.dx, rect.right - a.dx) ||
      !edge(-delta.dy, a.dy - rect.top) ||
      !edge(delta.dy, rect.bottom - a.dy))
    return null;
  return (a + delta * lo, a + delta * hi);
}

String formatSkyGridAngle(double degrees, {required bool altitude}) {
  final total = ((altitude ? degrees.abs() : wrapDegrees(degrees)) * 60)
      .round();
  final whole = altitude ? total ~/ 60 : (total ~/ 60) % 360;
  final minute = total % 60;
  final sign = !altitude || total == 0
      ? ''
      : degrees < 0
      ? '−'
      : '+';
  return minute == 0
      ? '$sign$whole°'
      : '$sign$whole°${minute.toString().padLeft(2, '0')}′';
}

/// Paint behind the catalog. Retain geometry until the camera/viewport moves
/// and reuse degree text across the continuous compass repaint.
class SkyCoordinateGrid {
  (SkyCamera, Size, Rect)? _frame;
  List<SkyGridCurve> _curves = const [];
  Path _path = Path();
  final _text = <(String, double), TextPainter>{};

  void paint(
    Canvas canvas,
    SkyCamera camera,
    Size size,
    List<Rect> reserved, {
    required double fontSize,
    required bool expanded,
  }) {
    if (size.width < 130 || size.height < 130) return;
    final labels = Rect.fromLTRB(
      25,
      expanded ? math.min(115.0, size.height * .23) : 36,
      size.width - 25,
      size.height - (expanded ? math.min(104.0, size.height * .22) : 28),
    );
    final current = (camera, size, labels);
    if (_frame != current) {
      _frame = current;
      _curves = buildSkyCoordinateGrid(camera, size, labels);
      _path = Path();
      for (final curve in _curves) {
        _path.addPath(curve.path, Offset.zero);
      }
    }
    canvas.drawPath(
      _path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .78
        ..color = const Color(0x9c825b44),
    );
    for (final curve in _curves) {
      final point = curve.label;
      if (point == null) continue;
      final label = formatSkyGridAngle(
        curve.degrees,
        altitude: curve.isAltitude,
      );
      final painter = _text.putIfAbsent(
        (label, fontSize),
        () => TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              fontSize: fontSize,
              color: const Color(0xffb89078),
              fontWeight: FontWeight.w500,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      );
      final rect = Rect.fromLTWH(
        (point.dx - painter.width / 2).clamp(
          5.0,
          math.max(5.0, size.width - painter.width - 5),
        ),
        (point.dy - painter.height - 3).clamp(labels.top - 14, labels.bottom),
        painter.width,
        painter.height,
      ).inflate(2);
      if (!reserved.any((entry) => entry.overlaps(rect))) {
        reserved.add(rect);
        painter.paint(canvas, rect.topLeft + const Offset(2, 2));
      }
    }
    while (_text.length > 128) {
      _text.remove(_text.keys.first)?.dispose();
    }
  }

  void dispose() {
    for (final painter in _text.values) {
      painter.dispose();
    }
    _text.clear();
  }
}
