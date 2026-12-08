import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

enum StackBlend {
  lighten,
  darken,
  overlay,
  average,
  cleanAverage;

  int get minimumFrames => this == cleanAverage ? 3 : 2;
  bool get _usesAverage => this == average || this == cleanAverage;
}

class StackInput {
  const StackInput(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class StackFrameUse {
  const StackFrameUse({
    required this.name,
    required this.number,
    required this.detectedStars,
    this.alignment,
  });

  final String name;
  final int number, detectedStars;
  final StarAlignment? alignment;
}

class StackResult {
  const StackResult(
    this.png,
    this.usedFrames,
    this.rejected,
    this.width,
    this.height,
    this.wasResized,
    this.filteredBrightPixels,
  );
  final Uint8List png;
  final int width, height, filteredBrightPixels;
  final List<StackFrameUse> usedFrames;
  int get used => usedFrames.length;
  final List<String> rejected;
  final bool wasResized;
}

class StackingException implements Exception {
  const StackingException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Star {
  const Star(this.x, this.y, this.strength);
  final double x, y, strength;
}

/// Maps a point in the reference frame into the input frame.
class StarAlignment {
  const StarAlignment(
    this.cos,
    this.sin,
    this.dx,
    this.dy,
    this.matches,
    this.rms, {
    this.scale = 1,
  });
  final double cos, sin, dx, dy, rms, scale;
  final int matches;

  double x(double x, double y) => scale * (cos * x - sin * y) + dx;
  double y(double x, double y) => scale * (sin * x + cos * y) + dy;
}

/// Detects isolated stellar peaks above the frame's median background.
List<Star> detectStars(im.Image image) {
  final w = image.width, h = image.height;
  final gray = Uint8List(w * h);
  final bins = List<int>.filled(256, 0);
  for (final p in image) {
    final v = ((54 * p.r.toInt() + 183 * p.g.toInt() + 19 * p.b.toInt()) >> 8)
        .clamp(0, 255);
    gray[p.y * w + p.x] = v;
    bins[v]++;
  }
  int middle(List<int> histogram) {
    var sum = 0;
    for (var i = 0; i < histogram.length; i++) {
      sum += histogram[i];
      if (sum * 2 >= gray.length) return i;
    }
    return 0;
  }

  final bg = middle(bins);
  final deviations = List<int>.filled(256, 0);
  for (var i = 0; i < 256; i++) {
    deviations[(i - bg).abs()] += bins[i];
  }
  final noise = middle(deviations) * 1.4826;
  final cutoff = bg + math.max(12.0, 5.0 * noise);
  final brightest = <Star>[];
  for (var y = 3; y < h - 3; y++) {
    for (var x = 3; x < w - 3; x++) {
      final value = gray[y * w + x];
      if (value < cutoff ||
          (brightest.length == 55 && value - bg < brightest.last.strength)) {
        continue;
      }

      var peak = true;
      for (var dy = -2; dy <= 2 && peak; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          final other = gray[(y + dy) * w + x + dx];
          if (other > value ||
              (other == value && (dy < 0 || (dy == 0 && dx < 0)))) {
            peak = false;
            break;
          }
        }
      }
      if (!peak) continue;

      var weight = 0.0, sx = 0.0, sy = 0.0, support = 0;
      final core = bg + math.max(3.0, math.max(2 * noise, (value - bg) * .22));
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          final sample = gray[(y + dy) * w + x + dx];
          if (sample <= core) continue;
          support++;
          final starWeight = sample - core;
          weight += starWeight;
          sx += dx * starWeight;
          sy += dy * starWeight;
        }
      }
      if (support < 4 || weight <= 0) continue;
      final star = Star(
        x + sx / weight,
        y + sy / weight,
        (value - bg).toDouble(),
      );
      if (brightest.any(
        (s) =>
            (s.x - star.x) * (s.x - star.x) + (s.y - star.y) * (s.y - star.y) <
            16,
      )) {
        continue;
      }
      final index = brightest.indexWhere((s) => s.strength < star.strength);
      if (index < 0) {
        brightest.add(star);
      } else {
        brightest.insert(index, star);
      }
      if (brightest.length > 55) brightest.removeLast();
    }
  }
  return brightest;
}

typedef _Match = ({Star a, Star b, double squared});

// Keep the fit close to the same focal length. Wide zoom and lens changes
// may require distortion or perspective correction, not just scaling.
const _minAlignmentScale = .92;
const _maxAlignmentScale = 1.08;

/// Similarity registration with bounded scale, rotation and translation.
/// Uses star pairs to propose alignment and a separate inlier check to accept it.
StarAlignment? alignStars(List<Star> reference, List<Star> input) {
  if (reference.length < 5 || input.length < 5) return null;
  final a = reference.take(38).toList(), b = input.take(38).toList();
  final seedsA = a.take(20).toList(), seedsB = b.take(20).toList();
  final required = math.max(5, (math.min(a.length, b.length) * .32).ceil());
  const tile = 4.0;
  final grid = <(int, int), List<Star>>{};
  for (final star in b) {
    (grid[((star.x / tile).floor(), (star.y / tile).floor())] ??= []).add(star);
  }

  List<_Match> match(
    double c,
    double s,
    double tx,
    double ty,
    double tolerance,
  ) {
    final matches = <_Match>[];
    for (final star in a) {
      final x = c * star.x - s * star.y + tx, y = s * star.x + c * star.y + ty;
      final gx = (x / tile).floor(), gy = (y / tile).floor();
      Star? nearest;
      var best = tolerance * tolerance;
      for (var cy = gy - 1; cy <= gy + 1; cy++) {
        for (var cx = gx - 1; cx <= gx + 1; cx++) {
          final cells = grid[(cx, cy)];
          if (cells == null) continue;
          for (final candidate in cells) {
            final dx = candidate.x - x, dy = candidate.y - y;
            final d2 = dx * dx + dy * dy;
            if (d2 < best) {
              best = d2;
              nearest = candidate;
            }
          }
        }
      }
      if (nearest != null) matches.add((a: star, b: nearest, squared: best));
    }
    matches.sort((a, b) => a.squared.compareTo(b.squared));
    final assigned = <Star>{};
    return matches.where((m) => assigned.add(m.b)).toList();
  }

  StarAlignment? fit(List<_Match> matches) {
    var ax = 0.0, ay = 0.0, bx = 0.0, by = 0.0;
    for (final m in matches) {
      ax += m.a.x;
      ay += m.a.y;
      bx += m.b.x;
      by += m.b.y;
    }
    final n = matches.length;
    ax /= n;
    ay /= n;
    bx /= n;
    by /= n;
    var dot = 0.0, cross = 0.0, spread = 0.0;
    for (final m in matches) {
      final x = m.a.x - ax, y = m.a.y - ay, u = m.b.x - bx, v = m.b.y - by;
      dot += x * u + y * v;
      cross += x * v - y * u;
      spread += x * x + y * y;
    }
    if (spread / n < 36) return null;
    // Fit scaled complex coefficients directly; normalizing them would
    // discard the scale and undo the correction for focus breathing.
    final c = dot / spread, s = cross / spread;
    final scale = math.sqrt(c * c + s * s);
    if (scale < _minAlignmentScale || scale > _maxAlignmentScale) return null;
    final tx = bx - c * ax + s * ay, ty = by - s * ax - c * ay;
    final finalMatches = match(c, s, tx, ty, 1.5);
    // A scaled fit has an extra degree of freedom. Require an extra star
    // when the scale correction is appreciable to avoid matching sparse noise.
    final minMatches = (scale - 1).abs() > .01
        ? math.max(required, 6)
        : required;
    if (finalMatches.length < minMatches) return null;
    final rms = math.sqrt(
      finalMatches.fold(0.0, (sum, m) => sum + m.squared) / finalMatches.length,
    );
    if (rms > 0.95) return null;
    return StarAlignment(
      c / scale,
      s / scale,
      tx,
      ty,
      finalMatches.length,
      rms,
      scale: scale,
    );
  }

  final candidates = <({Star first, double dx, double dy, double length})>[];
  for (final first in seedsB) {
    for (final second in seedsB) {
      final dx = second.x - first.x, dy = second.y - first.y;
      final length = math.sqrt(dx * dx + dy * dy);
      if (length >= 10) {
        candidates.add((first: first, dx: dx, dy: dy, length: length));
      }
    }
  }

  StarAlignment? best;
  for (var i = 0; i < seedsA.length; i++) {
    final first = seedsA[i];
    for (var j = i + 1; j < seedsA.length; j++) {
      final dx = seedsA[j].x - first.x, dy = seedsA[j].y - first.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 10) continue;
      for (final candidate in candidates) {
        final pairScale = candidate.length / len;
        // Allow 0.5 pixels of centroid error on either endpoint.
        final tolerance = 1 / len;
        if (pairScale < _minAlignmentScale - tolerance ||
            pairScale > _maxAlignmentScale + tolerance) {
          continue;
        }
        final denom = len * len;
        final c = (dx * candidate.dx + dy * candidate.dy) / denom;
        final s = (dx * candidate.dy - dy * candidate.dx) / denom;
        final tx = candidate.first.x - c * first.x + s * first.y;
        final ty = candidate.first.y - s * first.x - c * first.y;
        final initial = match(c, s, tx, ty, 2.5);
        if (initial.length < required ||
            (best != null && initial.length + 2 < best.matches)) {
          continue;
        }
        final refined = fit(initial);
        if (refined != null &&
            (best == null ||
                refined.matches > best.matches ||
                (refined.matches == best.matches && refined.rms < best.rms))) {
          best = refined;
          if (best.matches == math.min(a.length, b.length) && best.rms < .35) {
            return best;
          }
        }
      }
    }
  }
  return best;
}

const maximumStackPixels = 6000000;
const maximumSourcePixels = 12500000;
const maximumStackFrames = 10;
const maximumStackFileBytes = 18 * 1024 * 1024;
const maximumStackInputBytes = 70 * 1024 * 1024;

(int, int) workingDimensions(int width, int height) {
  if (width * height <= maximumStackPixels) return (width, height);
  final scale = math.sqrt(maximumStackPixels / (width * height));
  return (
    math.max(1, (width * scale).floor()),
    math.max(1, (height * scale).floor()),
  );
}

typedef _Decoded = ({im.Image image, int originalWidth, int originalHeight});
_Decoded _decode(StackInput input) {
  if (input.bytes.length > maximumStackFileBytes) {
    throw const StackingException('File exceeds 18 MiB.');
  }
  final decoder = im.findDecoderForData(input.bytes);
  if (decoder == null ||
      (decoder is! im.PngDecoder && decoder is! im.JpegDecoder)) {
    throw const StackingException('Use a JPEG or PNG frame.');
  }
  final info = decoder.startDecode(input.bytes);
  if (info == null || info.width < 12 || info.height < 12) {
    throw const StackingException(
      'The frame could not be read or is too small.',
    );
  }
  if (info.width * info.height > maximumSourcePixels ||
      info.width > 10000 ||
      info.height > 10000) {
    throw const StackingException(
      'Frame exceeds 12.5 megapixels or 10,000 pixels on one side.',
    );
  }
  if (decoder.numFrames() > 1) {
    throw const StackingException(
      'Use a single-exposure image, not an animation.',
    );
  }
  final decoded = decoder.decodeFrame(0);
  if (decoded == null) {
    throw const StackingException('The frame could not be decoded.');
  }
  if (decoded.hasAlpha && decoded.any((pixel) => pixel.aNormalized < 1)) {
    throw const StackingException('Transparent PNGs must be flattened first.');
  }
  final orientation = decoded.exif.imageIfd.orientation ?? 1;
  final needsOrientation = orientation >= 2 && orientation <= 8;
  final originalWidth = orientation >= 5 && orientation <= 8
      ? decoded.height
      : decoded.width;
  final originalHeight = orientation >= 5 && orientation <= 8
      ? decoded.width
      : decoded.height;
  final (width, height) = workingDimensions(originalWidth, originalHeight);
  final resized = (width != originalWidth || height != originalHeight);
  if (width < 12 || height < 12) {
    throw const StackingException('Frame is too narrow to register safely.');
  }
  // Strip an indexed palette before averaging; interpolating palette indices
  // would not combine the actual pixel colors.
  final prepared = decoded.hasPalette && resized
      ? decoded.convert(format: im.Format.uint8, numChannels: 3)
      : decoded;
  final oriented = resized
      ? im.copyResize(
          prepared,
          width: width,
          height: height,
          interpolation: im.Interpolation.average,
        )
      : needsOrientation
      ? im.bakeOrientation(prepared)
      : prepared;
  final image =
      oriented.format == im.Format.uint8 &&
          oriented.numChannels == 3 &&
          oriented.palette == null
      ? oriented
      : oriented.convert(format: im.Format.uint8, numChannels: 3);
  return (
    image: image,
    originalWidth: originalWidth,
    originalHeight: originalHeight,
  );
}

/// Local blend of aligned JPEG/PNG frames. Images beyond 6 MP are reduced
/// to a common scale. The first usable frame is the reference. Non-overlapping
/// edges retain available pixels.
StackResult stackStarFrames(List<StackInput> inputs, StackBlend blend) {
  if (inputs.length < blend.minimumFrames ||
      inputs.length > maximumStackFrames) {
    throw StackingException(
      'Choose ${blend.minimumFrames} to $maximumStackFrames frames.',
    );
  }
  if (inputs.fold(0, (sum, i) => sum + i.bytes.length) >
      maximumStackInputBytes) {
    throw const StackingException('The selected files exceed 70 MiB in total.');
  }
  var width = 0, height = 0, sourceWidth = 0, sourceHeight = 0;
  List<Star>? referenceStars;
  final rejected = <String>[];
  List<int>? channels;
  Uint8List? counts;
  // Four extra bytes per output pixel regardless of frame count:
  // brightest sample RGB and the next brightest sample's luminance.
  Uint8List? brightest, nextBrightest;
  final usedFrames = <StackFrameUse>[];

  for (final (index, input) in inputs.indexed) {
    late final _Decoded decoded;
    try {
      decoded = _decode(input);
    } catch (error) {
      rejected.add(
        '${input.name}: ${error is StackingException ? error.message : 'Could not decode image.'}',
      );
      continue;
    }
    final frame = decoded.image;
    if (referenceStars != null &&
        (decoded.originalWidth != sourceWidth ||
            decoded.originalHeight != sourceHeight)) {
      rejected.add('${input.name}: Dimensions differ from the reference.');
      continue;
    }
    final stars = detectStars(frame);
    if (stars.length < 5) {
      rejected.add('${input.name}: Fewer than five distinct stars detected.');
      continue;
    }

    if (referenceStars == null) {
      width = frame.width;
      height = frame.height;
      sourceWidth = decoded.originalWidth;
      sourceHeight = decoded.originalHeight;
      referenceStars = stars;
      channels = blend._usesAverage
          ? Uint16List(width * height * 3)
          : Uint8List(width * height * 3);
      counts = blend._usesAverage ? Uint8List(width * height) : null;
      if (blend == StackBlend.cleanAverage) {
        brightest = Uint8List(width * height * 3);
        nextBrightest = Uint8List(width * height);
      }
      for (final pixel in frame) {
        final index = pixel.y * frame.width + pixel.x, offset = index * 3;
        channels[offset] = pixel.r.toInt();
        channels[offset + 1] = pixel.g.toInt();
        channels[offset + 2] = pixel.b.toInt();
        if (counts != null) counts[index] = 1;
        if (brightest != null) {
          brightest[offset] = channels[offset];
          brightest[offset + 1] = channels[offset + 1];
          brightest[offset + 2] = channels[offset + 2];
        }
      }
      usedFrames.add(
        StackFrameUse(
          name: input.name,
          number: index + 1,
          detectedStars: stars.length,
        ),
      );
      continue;
    }

    final alignment = alignStars(referenceStars, stars);
    if (alignment == null) {
      rejected.add('${input.name}: Star positions did not align reliably.');
      continue;
    }
    _blend(
      frame,
      alignment,
      channels!,
      counts,
      blend,
      brightest,
      nextBrightest,
    );
    usedFrames.add(
      StackFrameUse(
        name: input.name,
        number: index + 1,
        detectedStars: stars.length,
        alignment: alignment,
      ),
    );
  }

  if (usedFrames.length < blend.minimumFrames) {
    final message = blend == StackBlend.cleanAverage
        ? 'Clean Average needs at least three aligned frames. Try Average for two.'
        : 'Fewer than two frames aligned.';
    throw StackingException(
      '$message Use the same sky field and image dimensions, with only small changes in zoom. ${rejected.join(' ')}',
    );
  }
  var filteredBrightPixels = 0;
  final output = im.Image(width: width, height: height, numChannels: 3);
  for (final pixel in output) {
    final index = pixel.y * output.width + pixel.x, offset = index * 3;
    var n = counts == null ? 1 : counts[index];
    var r = channels![offset],
        g = channels[offset + 1],
        b = channels[offset + 2];
    if (brightest != null && n >= 3) {
      final peakR = brightest[offset],
          peakG = brightest[offset + 1],
          peakB = brightest[offset + 2];
      final peak = _luma(peakR, peakG, peakB);
      final otherMean = (_luma(r, g, b) - peak) / (n - 1);
      final runnerUp = nextBrightest![index] * 256;
      if (peak - runnerUp > math.max(18 * 256, otherMean * .20)) {
        // Remove only one distinctly bright sample, as opposed to darkening
        // the whole stack or discarding a different channel from each frame.
        r -= peakR;
        g -= peakG;
        b -= peakB;
        n--;
        filteredBrightPixels++;
      }
    }
    pixel.setRgb((r / n).round(), (g / n).round(), (b / n).round());
  }
  return StackResult(
    im.encodePng(output, level: 2),
    List.unmodifiable(usedFrames),
    List.unmodifiable(rejected),
    output.width,
    output.height,
    width != sourceWidth || height != sourceHeight,
    filteredBrightPixels,
  );
}

int _luma(int r, int g, int b) => 54 * r + 183 * g + 19 * b;

void _blend(
  im.Image frame,
  StarAlignment t,
  List<int> channels,
  Uint8List? counts,
  StackBlend blend,
  Uint8List? brightest,
  Uint8List? nextBrightest,
) {
  final width = frame.width, height = frame.height;
  final pixels = frame.getBytes(order: im.ChannelOrder.rgb);
  for (var y = 0; y < height; y++) {
    var sx = t.x(0, y.toDouble()), sy = t.y(0, y.toDouble());
    final stepX = t.scale * t.cos, stepY = t.scale * t.sin;
    for (var x = 0; x < width; x++, sx += stepX, sy += stepY) {
      if (sx < 0 || sy < 0 || sx > width - 1 || sy > height - 1) continue;
      final xi = sx.floor(), yi = sy.floor(), fx = sx - xi, fy = sy - yi;
      final dx = xi == width - 1 ? 0 : 3, dy = yi == height - 1 ? 0 : width * 3;
      final src = (yi * width + xi) * 3, pixel = y * width + x, dst = pixel * 3;
      int sample(int c) {
        final i = src + c;
        return ((pixels[i] * (1 - fx) + pixels[i + dx] * fx) * (1 - fy) +
                (pixels[i + dy] * (1 - fx) + pixels[i + dy + dx] * fx) * fy)
            .round();
      }

      final r = sample(0), g = sample(1), b = sample(2);
      if (counts != null) {
        channels[dst] += r;
        channels[dst + 1] += g;
        channels[dst + 2] += b;
        counts[pixel]++;
        if (brightest != null) {
          final incoming = _luma(r, g, b);
          final current = _luma(
            brightest[dst],
            brightest[dst + 1],
            brightest[dst + 2],
          );
          if (incoming > current) {
            nextBrightest![pixel] = (current + 128) >> 8;
            brightest[dst] = r;
            brightest[dst + 1] = g;
            brightest[dst + 2] = b;
          } else {
            final luminance = (incoming + 128) >> 8;
            if (luminance > nextBrightest![pixel]) {
              nextBrightest[pixel] = luminance;
            }
          }
        }
      } else if (blend == StackBlend.overlay) {
        channels[dst] = overlayChannel(channels[dst], r);
        channels[dst + 1] = overlayChannel(channels[dst + 1], g);
        channels[dst + 2] = overlayChannel(channels[dst + 2], b);
      } else if (blend == StackBlend.lighten) {
        channels[dst] = math.max(channels[dst], r);
        channels[dst + 1] = math.max(channels[dst + 1], g);
        channels[dst + 2] = math.max(channels[dst + 2], b);
      } else {
        channels[dst] = math.min(channels[dst], r);
        channels[dst + 1] = math.min(channels[dst + 1], g);
        channels[dst + 2] = math.min(channels[dst + 2], b);
      }
    }
  }
}

/// Standard sRGB-channel contrast overlay, with [base] below [incoming].
int overlayChannel(int base, int incoming) => base < 128
    ? (2 * base * incoming / 255).round()
    : (255 - 2 * (255 - base) * (255 - incoming) / 255).round();
