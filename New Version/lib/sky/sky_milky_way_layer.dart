import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'sky_camera.dart';
import 'sky_math.dart';

const skyMilkyWayAsset = 'assets/sky_milky_way_gaia.png';

class _GalacticFrame {
  _GalacticFrame(SkyFrame frame)
    : x = frame.direction(_galacticX),
      y = frame.direction(_galacticY),
      z = frame.direction(_galacticZ);

  // Positive Galactic axes, from the rows of Gaia DR4's ICRS-to-Galactic
  // rotation, eq. 4.84. Using the chart frame's fixed-object transform keeps
  // the survey aligned with stars for any observer, time or camera roll.
  static const _galacticX = SkyObject(
    '',
    '',
    '',
    Equatorial(266.40499480196, -28.93617395695),
    0,
  );
  static const _galacticY = SkyObject(
    '',
    '',
    '',
    Equatorial(318.00438681387, 48.32964242184),
    0,
  );
  static const _galacticZ = SkyObject(
    '',
    '',
    '',
    Equatorial(192.85948, 27.12825),
    0,
  );

  final SkyDirection x, y, z;

  SkyDirection toGalactic(SkyDirection local) =>
      SkyDirection(x.dot(local), y.dot(local), z.dot(local));

  // A Gaia plate carrée map is north at top, the galactic center in the
  // middle, and increasing longitude to the left (east-left sky convention).
  static Offset textureAt(double x, double y, double z) => Offset(
    .5 - math.atan2(y, x) / (2 * math.pi),
    .5 - math.atan2(z, math.sqrt(x * x + y * y)) / math.pi,
  );
}

/// Normalized survey-texture coordinates for the same local vector used by
/// the sky camera. A seam at x=0/1 lies at Galactic longitude 180°.
Offset skyMilkyWayTextureCoordinate(SkyFrame frame, SkyDirection direction) {
  final galactic = _GalacticFrame(frame).toGalactic(direction);
  return _GalacticFrame.textureAt(galactic.x, galactic.y, galactic.z);
}

/// Offline Gaia DR4 backdrop. Only one texture and one small GPU mesh are
/// needed, rather than adding background objects to the chart's star loop.
class SkyMilkyWayLayer {
  SkyMilkyWayLayer({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  Future<void>? _loading;
  bool _disposed = false;
  Image? _image;
  ImageShader? _shader;
  SkyFrame? _frame;
  _GalacticFrame? _galactic;
  SkyCamera? _camera;
  Size? _size;
  Vertices? _mesh;
  final _paint = Paint()..isAntiAlias = false;

  bool get ready => _shader != null;

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (_disposed) return;
    Codec? codec;
    Image? image;
    try {
      final bytes = await _bundle.load(skyMilkyWayAsset);
      codec = await instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      image = (await codec.getNextFrame()).image;
      if (_disposed) return;
      _shader = ImageShader(
        image,
        TileMode.repeated,
        TileMode.clamp,
        Float64List.fromList(const [
          1,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          0,
          1,
        ]),
        filterQuality: FilterQuality.low,
      );
      _image = image;
      image = null;
    } catch (_) {
      // An optional layer must never keep the chart from opening.
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  void paint(
    Canvas canvas,
    SkyCamera view,
    Size size, {
    required SkyFrame frame,
    bool nightRed = false,
  }) {
    final shader = _shader, image = _image;
    if (_disposed || shader == null || image == null || size.isEmpty) return;
    if (!identical(frame, _frame) ||
        !identical(view, _camera) ||
        size != _size) {
      if (!identical(frame, _frame)) {
        _frame = frame;
        _galactic = _GalacticFrame(frame);
      }
      _camera = view;
      _size = size;
      _mesh?.dispose();
      _mesh = _buildMesh(_galactic!, view, size, image.width, image.height);
    }
    final mesh = _mesh;
    if (mesh == null) return;
    _paint
      ..shader = shader
      ..colorFilter = ColorFilter.mode(
        nightRed ? const Color(0xffb92f2f) : const Color(0xffaebbd7),
        BlendMode.srcIn,
      );
    canvas.drawVertices(mesh, BlendMode.src, _paint);
  }

  static Vertices? _buildMesh(
    _GalacticFrame frame,
    SkyCamera view,
    Size size,
    int imageWidth,
    int imageHeight,
  ) {
    final forward = frame.toGalactic(view.forward);
    final right = frame.toGalactic(view.right);
    final up = frame.toGalactic(view.up);
    final focal = view.focalLength(size);
    final cap = math.atan(size.center(Offset.zero).distance / focal);
    // The adapted texture tapers to transparent at |latitude| >= 88°.
    if (math.asin(forward.z.abs().clamp(0, 1)) - cap > 88 * math.pi / 180) {
      return null;
    }

    // At most 37x37 shared vertices. Screen-space tessellation limits
    // texture interpolation error even when panning wide fields.
    final cols = (size.width / size.longestSide * 36).ceil().clamp(3, 36);
    final rows = (size.height / size.longestSide * 36).ceil().clamp(3, 36);
    final stride = cols + 1;
    final baseCount = stride * (rows + 1);
    final positions = Float32List(baseCount * 4);
    final texCoords = Float32List(baseCount * 4);
    final indices = Uint16List(cols * rows * 6);
    final xStep = size.width / cols, yStep = size.height / rows;
    for (var row = 0; row <= rows; row++) {
      final y = row * yStep;
      final t = (size.height * .5 - y) / focal;
      final fx = forward.x + up.x * t;
      final fy = forward.y + up.y * t;
      final fz = forward.z + up.z * t;
      for (var col = 0; col <= cols; col++) {
        final x = col * xStep;
        final s = (x - size.width * .5) / focal;
        final uv = _GalacticFrame.textureAt(
          fx + right.x * s,
          fy + right.y * s,
          fz + right.z * s,
        );
        final vertex = (row * stride + col) * 2;
        positions[vertex] = x;
        positions[vertex + 1] = y;
        texCoords[vertex] = uv.dx * imageWidth;
        texCoords[vertex + 1] = uv.dy * imageHeight;
      }
    }

    final wrapped = Uint16List(baseCount);
    var count = baseCount, index = 0;
    int wrap(int vertex) {
      if (texCoords[vertex * 2] >= imageWidth * .5) return vertex;
      final existing = wrapped[vertex];
      if (existing != 0) return existing;
      final extra = count++;
      wrapped[vertex] = extra;
      positions[extra * 2] = positions[vertex * 2];
      positions[extra * 2 + 1] = positions[vertex * 2 + 1];
      texCoords[extra * 2] = texCoords[vertex * 2] + imageWidth;
      texCoords[extra * 2 + 1] = texCoords[vertex * 2 + 1];
      return extra;
    }

    void triangle(int a, int b, int c) {
      final u = texCoords[a * 2], v = texCoords[b * 2], w = texCoords[c * 2];
      final min = math.min(u, math.min(v, w));
      final max = math.max(u, math.max(v, w));
      final crossesSeam = max - min > imageWidth * .5;
      // Do not interpolate through the galactic centre when a triangle
      // crosses the longitude seam. The ImageShader repeats horizontally.
      indices[index++] = crossesSeam ? wrap(a) : a;
      indices[index++] = crossesSeam ? wrap(b) : b;
      indices[index++] = crossesSeam ? wrap(c) : c;
    }

    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        final a = y * stride + x;
        triangle(a, a + 1, a + stride);
        triangle(a + 1, a + stride + 1, a + stride);
      }
    }
    return Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(positions, 0, count * 2),
      textureCoordinates: Float32List.sublistView(texCoords, 0, count * 2),
      indices: indices,
    );
  }

  void dispose() {
    _disposed = true;
    _mesh?.dispose();
    _mesh = null;
    _paint.shader = null;
    _shader?.dispose();
    _shader = null;
    _image?.dispose();
    _image = null;
    _frame = null;
    _galactic = null;
    _camera = null;
  }
}
