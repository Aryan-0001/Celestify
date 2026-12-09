import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';

/// A session control, not a device-wide brightness setting. Closing the app
/// restores the normal palette; turning this on does not affect saved images.
class SkyNightVision extends StatefulWidget {
  const SkyNightVision({super.key, required this.child});

  final Widget child;

  static ValueNotifier<bool>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_NightVisionScope>()?.notifier;

  /// Display red-channel luminance without illuminating blue/green pixels.
  static const filter = ColorFilter.matrix([
    .23,
    .66,
    .10,
    0,
    0,
    .007,
    .021,
    .003,
    0,
    0,
    .005,
    .013,
    .002,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  State<SkyNightVision> createState() => _SkyNightVisionState();
}

class _SkyNightVisionState extends State<SkyNightVision> {
  final enabled = ValueNotifier(false);

  @override
  void dispose() {
    enabled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _NightVisionScope(
    notifier: enabled,
    child: ValueListenableBuilder(
      valueListenable: enabled,
      child: widget.child,
      builder: (context, on, child) {
        final theme = Theme.of(context);
        return _NightVisionRenderWidget(
          enabled: on,
          child: Theme(
            data: on
                ? theme.copyWith(
                    appBarTheme: theme.appBarTheme.copyWith(
                      systemOverlayStyle: skyNightSystemBars,
                    ),
                  )
                : theme,
            child: child!,
          ),
        );
      },
    ),
  );
}

/// Avoid an identity color layer in the ordinary (off) mode while keeping
/// routes, gesture state, focus and form contents mounted in both modes.
class _NightVisionRenderWidget extends SingleChildRenderObjectWidget {
  const _NightVisionRenderWidget({required this.enabled, required super.child});
  final bool enabled;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _NightVisionRenderBox(enabled);

  @override
  void updateRenderObject(
    BuildContext context,
    _NightVisionRenderBox renderObject,
  ) {
    renderObject.enabled = enabled;
  }
}

class _NightVisionRenderBox extends RenderProxyBox {
  _NightVisionRenderBox(this._enabled);
  bool _enabled;

  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _enabled && child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_enabled || child == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushColorFilter(
      offset,
      SkyNightVision.filter,
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}

class _NightVisionScope extends InheritedNotifier<ValueNotifier<bool>> {
  const _NightVisionScope({required super.notifier, required super.child});
}

/// System overlays aren't drawn by Flutter's color filter. Keep them dark
/// while the red display is active, without changing hardware brightness.
const skyNightSystemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.black,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.black,
  systemNavigationBarIconBrightness: Brightness.dark,
);
