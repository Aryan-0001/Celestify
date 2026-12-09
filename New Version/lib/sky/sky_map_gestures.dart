import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'sky_camera.dart';

/// Own pointer gestures that start on the chart, even for mostly vertical
/// drags inside the scrollable Sky page. Outside the chart, scroll is normal.
class SkyMapGestures extends StatefulWidget {
  const SkyMapGestures({
    super.key,
    required this.camera,
    required this.size,
    required this.manual,
    this.centeredZoom = false,
    required this.onTap,
    required this.child,
  });

  final ValueNotifier<SkyCamera> camera;
  final Size size;
  final bool manual;
  final bool centeredZoom;
  final ValueChanged<Offset> onTap;
  final Widget child;

  @override
  State<SkyMapGestures> createState() => _SkyMapGesturesState();
}

class _SkyMapGesturesState extends State<SkyMapGestures> {
  final _pointers = <int, Offset>{};
  bool _dragged = false;
  Offset? _start;

  @override
  void didUpdateWidget(SkyMapGestures oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.manual != oldWidget.manual ||
        widget.centeredZoom != oldWidget.centeredZoom ||
        widget.size != oldWidget.size) {
      _pointers.clear();
      _start = null;
    }
  }

  void _down(PointerDownEvent event) {
    if (_pointers.isEmpty) {
      _start = event.localPosition;
      _dragged = false;
    }
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length > 1) _dragged = true;
  }

  void _move(PointerMoveEvent event) {
    final previous = _pointers[event.pointer];
    if (previous == null) return;
    final now = event.localPosition;
    final before = _pointers.values.take(2).toList(growable: false);
    _pointers[event.pointer] = now;
    if (!_dragged && _start != null && (now - _start!).distanceSquared <= 25)
      return;
    final from = _dragged ? previous : _start ?? previous;
    _dragged = true;
    if (!widget.manual) return;
    final camera = widget.camera.value;
    if (before.length == 1) {
      if (widget.centeredZoom) return;
      widget.camera.value = camera.pan(
        from,
        now,
        widget.size,
        targetZoom: camera.zoom,
      );
      return;
    }
    final after = _pointers.values.take(2).toList(growable: false);
    final oldDistance = (before[0] - before[1]).distance;
    final newDistance = (after[0] - after[1]).distance;
    final ratio = oldDistance > 1 ? newDistance / oldDistance : 1.0;
    if (widget.centeredZoom) {
      widget.camera.value = camera.withZoom(camera.zoom * ratio);
      return;
    }
    widget.camera.value = camera.pan(
      (before[0] + before[1]) / 2,
      (after[0] + after[1]) / 2,
      widget.size,
      targetZoom: camera.zoom * ratio,
    );
  }

  void _end(PointerEvent event) {
    final used = _pointers.remove(event.pointer);
    if (used == null || _pointers.isNotEmpty) return;
    if (!_dragged && event is PointerUpEvent) widget.onTap(event.localPosition);
    _start = null;
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      if (widget.manual)
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _end,
      onPointerCancel: _end,
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent || !widget.manual) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          final camera = widget.camera.value;
          final target =
              camera.zoom * (event.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15);
          widget.camera.value = widget.centeredZoom
              ? camera.withZoom(target)
              : camera.pan(
                  event.localPosition,
                  event.localPosition,
                  widget.size,
                  targetZoom: target,
                );
        });
      },
      child: Semantics(
        // Keep tap/keyboard handling available outside the drawing surface.
        label: widget.centeredZoom
            ? 'Full sky map. Object tracking keeps the target centered.'
            : 'Full sky map. Drag in any direction, including below the horizon.',
        child: widget.child,
      ),
    ),
  );
}
