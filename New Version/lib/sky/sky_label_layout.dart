import 'dart:math' as math;
import 'dart:ui';

/// At wide fields, fewer catalog labels let landmarks stand out. The
/// selected target and moving bodies are budgeted separately by the painter.
int skyLabelBudget(Size viewport, double zoom, {double textScale = 1}) {
  final density =
      .42 + .58 * (math.log(math.max(1, zoom)) / math.log(8)).clamp(0, 1);
  final scale = math.max(1, textScale);
  return (viewport.width * viewport.height / 3550 * density / scale)
      .round()
      .clamp(9, 100);
}

typedef SkyLabelRequest = ({
  String id,
  Offset anchor,
  Size textSize,
  bool selected,
});

typedef SkyLabelPlacement = ({Rect rect, bool leader});

enum _Side { above, below, right, left }

typedef _Slot = ({_Side side, double extra});

/// Places labels without moving any astronomical marker. The last valid
/// side is preferred until it collides, so a one-second update does not
/// immediately flip a label back as a conjunction separates.
class SkyLabelLayout {
  Map<String, _Slot> _previous = {};
  Map<String, SkyLabelPlacement> _placed = {};

  String? hit(Offset point) {
    for (final entry in _placed.entries) {
      if (entry.value.rect.contains(point)) return entry.key;
    }
    return null;
  }

  Map<String, SkyLabelPlacement> place({
    required Rect bounds,
    required List<SkyLabelRequest> requests,
    List<Rect> fixedLabels = const [],
    List<Rect> markers = const [],
  }) {
    final placed = <String, SkyLabelPlacement>{};
    final next = <String, _Slot>{};
    final occupied = [...fixedLabels, ...markers];
    final ordered = [
      ...requests.where((r) => r.selected),
      ...requests.where((r) => !r.selected),
    ];

    for (final r in ordered) {
      if (bounds.isEmpty ||
          r.textSize.isEmpty ||
          r.textSize.width > bounds.width ||
          r.textSize.height > bounds.height) {
        continue;
      }
      final previous = _previous[r.id];
      final slots = [
        if (previous != null) previous,
        for (final extra in [0.0, 8.0])
          for (final side in _Side.values)
            if (previous != (side: side, extra: extra))
              (side: side, extra: extra),
      ];
      Rect? fallback;
      _Slot? fallbackSlot;
      double fallbackScore = double.infinity;
      for (final slot in slots) {
        final wanted = _candidate(r, slot);
        final rect = wanted.shift(
          Offset(
            wanted.left.clamp(bounds.left, bounds.right - wanted.width) -
                wanted.left,
            wanted.top.clamp(bounds.top, bounds.bottom - wanted.height) -
                wanted.top,
          ),
        );
        // Returning labels can keep existing slots with slightly less
        // clearance than is needed to occupy a new slot.
        final clearance = slot == previous ? 1.0 : 3.0;
        final padded = rect.inflate(clearance);
        if (occupied.every((other) => !padded.overlaps(other))) {
          final moved = (rect.center - wanted.center).distanceSquared > 9;
          placed[r.id] = (
            rect: rect,
            leader: slot.side != _Side.above || slot.extra > 0 || moved,
          );
          next[r.id] = slot;
          occupied.add(rect);
          break;
        }
        if (r.selected) {
          // On a very small or crowded chart keep the selection readable.
          // Choose the least overlapping in-bounds rectangle; lower-priority
          // labels will still avoid it.
          var score = 0.0;
          for (final reserved in occupied) {
            final intersection = rect.intersect(reserved);
            if (!intersection.isEmpty) {
              score += intersection.width * intersection.height;
            }
          }
          if (score < fallbackScore) {
            fallbackScore = score;
            fallback = rect;
            fallbackSlot = slot;
          }
        }
      }
      if (!placed.containsKey(r.id) && fallback != null) {
        placed[r.id] = (rect: fallback, leader: true);
        next[r.id] = fallbackSlot!;
        occupied.add(fallback);
      }
    }
    _previous = next;
    _placed = placed;
    return placed;
  }

  static Rect _candidate(SkyLabelRequest r, _Slot slot) {
    final gap = (r.selected ? 12.0 : 8.0) + slot.extra;
    final w = r.textSize.width, h = r.textSize.height;
    final x = r.anchor.dx, y = r.anchor.dy;
    return switch (slot.side) {
      _Side.above => Rect.fromLTWH(x - w / 2, y - gap - h, w, h),
      _Side.below => Rect.fromLTWH(x - w / 2, y + gap, w, h),
      _Side.right => Rect.fromLTWH(x + gap, y - h / 2, w, h),
      _Side.left => Rect.fromLTWH(x - gap - w, y - h / 2, w, h),
    };
  }
}
