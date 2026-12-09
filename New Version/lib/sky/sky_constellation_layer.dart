import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'sky_camera.dart';
import 'sky_constellation_figures.dart';
import 'sky_math.dart';

const _rad = math.pi / 180;

class _ChartProjection {
  _ChartProjection(this.camera, Size size)
    : center = size.center(Offset.zero),
      focal = camera.focalLength(size);

  final SkyCamera camera;
  final Offset center;
  final double focal;

  // Retain perspective depth so we can clip correctly even when both
  // endpoints are off screen or one is behind the camera.
  (double, double, double) _cameraPoint(SkyDirection v) => (
    v.dot(camera.right) * focal,
    v.dot(camera.up) * -focal,
    v.dot(camera.forward),
  );

  (Offset, Offset)? clip(SkyDirection a, SkyDirection b) {
    final (x0, y0, z0) = _cameraPoint(a);
    final (x1, y1, z1) = _cameraPoint(b);
    final w = center.dx + 1, h = center.dy + 1;
    var start = 0.0, end = 1.0;
    bool halfPlane(double d0, double d1) {
      if (d0 < 0) {
        if (d1 < 0) return false;
        start = math.max(start, d0 / (d0 - d1));
      } else if (d1 < 0) {
        end = math.min(end, d0 / (d0 - d1));
      }
      return start < end;
    }

    if (!halfPlane(z0 - .001, z1 - .001) ||
        !halfPlane(w * z0 + x0, w * z1 + x1) ||
        !halfPlane(w * z0 - x0, w * z1 - x1) ||
        !halfPlane(h * z0 + y0, h * z1 + y1) ||
        !halfPlane(h * z0 - y0, h * z1 - y1)) {
      return null;
    }

    Offset at(double t) {
      final depth = z0 + (z1 - z0) * t;
      return center +
          Offset((x0 + (x1 - x0) * t) / depth, (y0 + (y1 - y0) * t) / depth);
    }

    return (at(start), at(end));
  }
}

/// Spherical minor-arc segment in the map's rectilinear projection.
/// This projection maps great circles to straight screen-space lines.
(Offset, Offset)? projectConstellationSegment(
  SkyCamera camera,
  Size size,
  SkyDirection a,
  SkyDirection b,
) => size.isEmpty ? null : _ChartProjection(camera, size).clip(a, b);

typedef _Figure = ({
  String name,
  SkyDirection label,
  SkyDirection cap,
  double radius,
  List<List<SkyDirection>> paths,
});

final _sortedFigures = [...skyConstellationFigures]
  ..sort((a, b) {
    final byRank = a.rank.compareTo(b.rank);
    return byRank != 0 ? byRank : a.name.compareTo(b.name);
  });

typedef _EquatorialFigure = ({
  String name,
  SkyObject label,
  SkyObject cap,
  double radius,
  List<List<SkyObject>> paths,
});

SkyObject _fixed(Equatorial p) => SkyObject('', '', '', p, 0);

SkyDirection _sphere(Equatorial point) {
  final a = point.ra * _rad, d = point.dec * _rad;
  return SkyDirection(
    math.cos(a) * math.cos(d),
    math.sin(a) * math.cos(d),
    math.sin(d),
  );
}

Equatorial _equatorial(SkyDirection v) => Equatorial(
  math.atan2(v.y, v.x) / _rad,
  math.atan2(v.z, math.sqrt(v.x * v.x + v.y * v.y)) / _rad,
);

double _angle(SkyDirection a, SkyDirection b) =>
    math.atan2(a.cross(b).length, a.dot(b));

final _preparedFigures = _sortedFigures
    .map<_EquatorialFigure>((figure) {
      final paths = figure.paths;
      var mean = const SkyDirection(0, 0, 0);
      for (final point in paths.expand((path) => path)) {
        mean += _sphere(point);
      }
      final cap = mean.unit;
      var radius = _angle(cap, _sphere(figure.label));
      for (final point in paths.expand((path) => path)) {
        radius = math.max(radius, _angle(cap, _sphere(point)));
      }
      return (
        name: figure.name,
        label: _fixed(figure.label),
        cap: _fixed(_equatorial(cap)),
        // A sub-hemisphere cap is convex and contains the great-circle segments
        // when it contains their endpoints. Use an uncullable cap otherwise.
        radius: radius < math.pi / 2 ? radius + 1e-6 : math.pi,
        paths: [
          for (final path in paths) [for (final p in path) _fixed(p)],
        ],
      );
    })
    .toList(growable: false);

/// Optional all-sky figure overlay. One frame transform is reused on each
/// gesture repaint; text layouts are reused until the scaled font size changes.
class SkyConstellationLayer {
  SkyFrame? _frame;
  var _figures = const <_Figure>[];
  var _sketches = const <_Figure>[];
  final _labels = <String, TextPainter>{};
  double? _fontSize;

  static _Figure _transform(_EquatorialFigure source, SkyFrame frame) => (
    name: source.name,
    label: frame.direction(source.label),
    cap: frame.direction(source.cap),
    radius: source.radius,
    paths: [
      for (final path in source.paths)
        [for (final point in path) frame.direction(point)],
    ],
  );

  void paint(
    Canvas canvas,
    SkyCamera view,
    Size size,
    List<Rect> occupied, {
    required SkyFrame frame,
    required double fontSize,
    bool showArtwork = false,
  }) {
    if (size.isEmpty) return;
    if (!identical(_frame, frame)) {
      _frame = frame;
      _figures = _preparedFigures.map((f) => _transform(f, frame)).toList();
      _sketches = const [];
    }
    if (showArtwork && view.zoom < 8 && _sketches.isEmpty) {
      _sketches = _preparedSketches.map((f) => _transform(f, frame)).toList();
    }
    final projection = _ChartProjection(view, size);
    final cameraRadius = math.atan(
      (projection.center.distance + 2) / projection.focal,
    );
    bool visible(_Figure f) =>
        cameraRadius + f.radius >= math.pi ||
        view.forward.dot(f.cap) >= math.cos(cameraRadius + f.radius);

    final clippedBounds = Offset.zero & size;
    canvas.save();
    canvas.clipRect(clippedBounds);
    final artOpacity = ((8 - view.zoom) / 6).clamp(0.0, 1.0);
    if (showArtwork && artOpacity > 0) {
      final ink = Path();
      for (final sketch in _sketches.where(visible)) {
        _appendSegments(projection, ink, sketch.paths);
      }
      canvas.drawPath(
        ink,
        Paint()
          ..color = const Color(0xffbf925b).withValues(alpha: .43 * artOpacity)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }

    final labelSize = fontSize.clamp(9.0, 21.0);
    if (_fontSize != labelSize) {
      _clearLabels();
      _fontSize = labelSize;
    }
    final ink = Path();
    final labels = <(TextPainter, Offset)>[];
    for (final figure in _figures.where(visible)) {
      final hasInk = _appendSegments(projection, ink, figure.paths);
      if (!hasInk && view.zoom > 2) continue;
      final anchor = view.project(figure.label, size);
      if (anchor == null) continue;
      final text = _labels.putIfAbsent(
        figure.name,
        () => TextPainter(
          text: TextSpan(
            text: figure.name,
            style: TextStyle(
              color: const Color(0xffabcee0),
              fontSize: labelSize,
              fontWeight: FontWeight.w600,
              shadows: const [
                Shadow(blurRadius: 3, color: Color(0xff000000)),
                Shadow(blurRadius: 5, color: Color(0xff000000)),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(),
      );
      for (final shift in const [0.0, -1.25, 1.25]) {
        final p = Offset(
          anchor.dx - text.width / 2,
          anchor.dy - text.height / 2 + text.height * shift,
        );
        final rect = (p & text.size).inflate(3);
        if (!clippedBounds.deflate(2).contains(rect.topLeft) ||
            !clippedBounds.deflate(2).contains(rect.bottomRight) ||
            occupied.any(rect.overlaps)) {
          continue;
        }
        labels.add((text, p));
        occupied.add(rect);
        break;
      }
    }
    canvas.drawPath(
      ink,
      Paint()
        ..color = const Color(0x997aabc1)
        ..strokeWidth = 1.05
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    for (final (text, origin) in labels) {
      text.paint(canvas, origin);
    }
    canvas.restore();
  }

  static bool _appendSegments(
    _ChartProjection projection,
    Path ink,
    List<List<SkyDirection>> paths,
  ) {
    var hasInk = false;
    for (final path in paths) {
      for (var index = 1; index < path.length; index++) {
        if (projection.clip(path[index - 1], path[index]) case (
          final a,
          final b,
        )) {
          ink
            ..moveTo(a.dx, a.dy)
            ..lineTo(b.dx, b.dy);
          hasInk = true;
        }
      }
    }
    return hasInk;
  }

  void _clearLabels() {
    for (final label in _labels.values) {
      label.dispose();
    }
    _labels.clear();
  }

  void dispose() => _clearLabels();
}

typedef _Sketch = ({
  Equatorial center,
  double scale,
  List<List<(double, double)>> strokes,
});

final _preparedSketches = _sketches.entries
    .map<_EquatorialFigure>((entry) {
      final sketch = entry.value;
      final center = _sphere(sketch.center);
      final ra = sketch.center.ra * _rad;
      final west = SkyDirection(math.sin(ra), -math.cos(ra), 0);
      final north = west.cross(center);
      final scale = math.tan(sketch.scale * _rad);
      var radius = 0.0;
      final paths = [
        for (final stroke in sketch.strokes)
          [
            for (final (x, y) in stroke)
              () {
                final point = (center + (west * x + north * -y) * scale).unit;
                radius = math.max(radius, _angle(center, point));
                return _fixed(_equatorial(point));
              }(),
          ],
      ];
      return (
        name: entry.key,
        cap: _fixed(sketch.center),
        label: _fixed(sketch.center),
        radius: radius + 1e-6,
        paths: paths,
      );
    })
    .toList(growable: false);

// Original line-art silhouettes anchored in the constellation's tangent
// plane. Deliberately schematic; separate from the scientific catalog.
const _sketches = <String, _Sketch>{
  'Orion': (
    center: Equatorial(84, 1),
    scale: 14,
    strokes: [
      [
        (-.22, -.68),
        (-.31, -.83),
        (-.18, -.99),
        (.02, -.95),
        (.1, -.76),
        (-.02, -.65),
        (-.22, -.68),
      ],
      [
        (-.22, -.68),
        (-.55, -.47),
        (-.86, -.56),
        (-.89, -.84),
        (-.81, -.94),
        (-.7, -.78),
        (-.66, -.67),
        (-.44, -.66),
        (-.15, -.53),
      ],
      [
        (.1, -.76),
        (.4, -.51),
        (.62, -.26),
        (.75, -.14),
        (.65, -.05),
        (.51, -.14),
        (.28, -.28),
        (.17, -.42),
        (.21, -.02),
        (.28, .25),
        (.48, .82),
        (.7, .92),
        (.68, 1),
        (.36, .97),
        (.05, .52),
        (-.01, .28),
        (-.2, .61),
        (-.48, .95),
        (-.76, .96),
        (-.72, .86),
        (-.56, .8),
        (-.43, .37),
        (-.31, .1),
        (-.32, -.26),
        (-.44, -.44),
      ],
      [(-.31, -.03), (.21, -.08), (.25, .05), (-.33, .12), (-.31, -.03)],
      [
        (.73, -.8),
        (.97, -.58),
        (1.01, -.26),
        (.91, .07),
        (.69, .3),
        (.73, -.8),
      ],
    ],
  ),
  'Cygnus': (
    center: Equatorial(302, 42),
    scale: 13,
    strokes: [
      [
        (-.84, -.35),
        (-.6, -.48),
        (-.32, -.45),
        (-.08, -.29),
        (.15, -.2),
        (.38, -.22),
        (.64, -.41),
        (.89, -.46),
        (.79, -.24),
        (.68, -.1),
        (.66, .05),
        (.54, .22),
        (.35, .35),
        (.17, .33),
        (.11, .49),
        (.18, .7),
        (.29, .83),
        (.14, .81),
        (-.03, .69),
        (-.15, .54),
        (-.15, .36),
        (-.28, .32),
        (-.49, .25),
        (-.62, .13),
        (-.67, -.03),
        (-.84, -.35),
      ],
      [(-.59, -.31), (-.37, -.17), (-.19, -.11), (-.1, .08)],
      [(.69, -.24), (.46, -.1), (.31, -.03), (.22, .1)],
    ],
  ),
  'Leo': (
    center: Equatorial(158, 16),
    scale: 17,
    strokes: [
      [
        (-.93, .01),
        (-.84, -.36),
        (-.61, -.64),
        (-.39, -.58),
        (-.27, -.32),
        (-.26, -.11),
        (.08, -.03),
        (.46, -.05),
        (.7, .07),
        (.81, .25),
        (.88, .12),
        (.93, -.15),
        (.85, -.48),
        (.7, -.62),
        (.61, -.56),
        (.63, -.45),
      ],
      [
        (.81, .25),
        (.73, .5),
        (.5, .76),
        (.34, .76),
        (.4, .63),
        (.52, .53),
        (.47, .37),
        (.18, .49),
        (-.3, .46),
        (-.46, .82),
        (-.68, .82),
        (-.62, .69),
        (-.53, .62),
        (-.53, .38),
        (-.69, .26),
        (-.73, .09),
        (-.87, .1),
        (-.93, .01),
      ],
      [
        (-.67, -.37),
        (-.54, -.43),
        (-.41, -.32),
        (-.38, -.16),
        (-.42, .02),
        (-.56, .12),
        (-.69, .09),
      ],
      [(-.82, -.05), (-.77, -.09), (-.72, -.05)],
    ],
  ),
  'Taurus': (
    center: Equatorial(66, 18),
    scale: 13,
    strokes: [
      [
        (-.25, -.01),
        (-.61, -.26),
        (-.91, -.6),
        (-.96, -.82),
        (-.74, -.57),
        (-.5, -.43),
        (-.23, -.36),
        (.09, -.43),
        (.37, -.62),
        (.65, -.93),
        (.58, -.63),
        (.43, -.34),
        (.24, -.1),
        (.31, .16),
        (.15, .38),
        (.02, .68),
        (-.15, .78),
        (-.38, .7),
        (-.49, .53),
        (-.44, .28),
        (-.25, -.01),
      ],
      [(-.5, -.09), (-.79, -.07), (-.93, -.23), (-.68, -.19), (-.5, -.09)],
      [(.28, -.01), (.61, -.17), (.77, -.15), (.56, .02), (.28, -.01)],
      [(-.43, .48), (-.19, .42), (.02, .51)],
      [(-.26, .1), (-.12, .07), (-.05, .13)],
      [(.12, .12), (.23, .08), (.28, .13)],
    ],
  ),
  'Ursa Major': (
    center: Equatorial(165, 55),
    scale: 18,
    strokes: [
      [
        (-1, .2),
        (-.93, .01),
        (-.73, -.16),
        (-.7, -.32),
        (-.57, -.35),
        (-.47, -.23),
        (-.17, -.34),
        (.36, -.36),
        (.61, -.2),
        (.77, -.12),
        (.94, -.18),
        (.93, -.05),
        (.73, .05),
        (.63, .29),
        (.52, .62),
        (.28, .65),
        (.3, .52),
        (.4, .38),
        (.34, .2),
        (.06, .22),
        (-.19, .17),
        (-.31, .37),
        (-.38, .65),
        (-.66, .67),
        (-.69, .56),
        (-.56, .53),
        (-.54, .27),
        (-.7, .17),
        (-.82, .22),
        (-1, .2),
      ],
      [(-.75, .08), (-.7, .04), (-.65, .06)],
      [(-.96, .14), (-.89, .15), (-.88, .18)],
    ],
  ),
  'Scorpius': (
    center: Equatorial(249, -29),
    scale: 15,
    strokes: [
      [
        (-.78, -.51),
        (-.9, -.66),
        (-.82, -.82),
        (-.9, -.8),
        (-1, -.7),
        (-.97, -.51),
        (-.75, -.37),
        (-.48, -.35),
        (-.25, -.13),
      ],
      [
        (-.21, -.1),
        (.02, -.34),
        (.22, -.54),
        (.26, -.74),
        (.17, -.88),
        (.32, -.85),
        (.44, -.7),
        (.4, -.51),
        (.16, -.26),
        (.02, -.04),
      ],
      [
        (-.25, -.13),
        (-.42, .05),
        (-.34, .31),
        (-.15, .48),
        (.07, .44),
        (.27, .64),
        (.52, .63),
        (.76, .47),
        (.88, .22),
        (.87, .01),
        (.72, -.14),
        (.56, -.12),
        (.52, -.01),
        (.69, -.05),
        (.77, .06),
        (.72, .26),
        (.55, .43),
        (.36, .47),
        (.22, .32),
        (.13, .06),
        (.02, -.04),
      ],
      [(-.4, .11), (-.6, .06), (-.78, .18)],
      [(-.31, .3), (-.48, .34), (-.58, .47)],
      [(-.18, .41), (-.3, .54), (-.34, .7)],
    ],
  ),
};
