import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'sky_profile_catalog.dart';

double _ease(double value) {
  final t = value.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// A gradual handoff from map symbol to photo, in both zoom and pan.
double skyPhotoMix(double zoom, double centerDistance) =>
    _ease((zoom - 11.5) / (25 - 11.5)) *
    (1 - _ease((centerDistance - .10) / (.22 - .10)));

/// Fit the original image and a separate caption; the image frame is never
/// larger than the image itself. The bounds exclude the map's controls.
({Rect photo, Rect caption})? skyPhotoPlacement({
  required Rect bounds,
  required Offset anchor,
  required Size original,
  required double zoom,
  required double captionHeight,
  required double captionMinWidth,
}) {
  const gap = 6.0;
  if (original.isEmpty ||
      bounds.width < 80 ||
      bounds.height < captionHeight + gap + 36)
    return null;
  final growth = ((zoom - 11.5) / (64 - 11.5)).clamp(0.0, 1.0);
  final fraction = .52 + .36 * math.sqrt(growth);
  final maxArea = Size(
    bounds.width * fraction,
    (bounds.height - captionHeight - gap) * fraction,
  );
  final image = applyBoxFit(BoxFit.contain, original, maxArea).destination;
  final captionWidth = math.min(
    bounds.width,
    math.max(image.width, captionMinWidth),
  );
  final top = (anchor.dy - image.height / 2).clamp(
    bounds.top,
    bounds.bottom - image.height - gap - captionHeight,
  );
  final center = anchor.dx.clamp(
    bounds.left + captionWidth / 2,
    bounds.right - captionWidth / 2,
  );
  return (
    photo: Rect.fromLTWH(
      center - image.width / 2,
      top,
      image.width,
      image.height,
    ),
    caption: Rect.fromLTWH(
      center - captionWidth / 2,
      top + image.height + gap,
      captionWidth,
      captionHeight,
    ),
  );
}

class SkyPhotoOverlay extends StatefulWidget {
  const SkyPhotoOverlay({
    super.key,
    required this.asset,
    required this.subject,
    required this.anchor,
    required this.bounds,
    required this.zoom,
    required this.mix,
    required this.archival,
  });

  final String asset, subject;
  final Offset anchor;
  final Rect bounds;
  final double zoom, mix;
  final bool archival;

  @override
  State<SkyPhotoOverlay> createState() => _SkyPhotoOverlayState();
}

class _SkyPhotoOverlayState extends State<SkyPhotoOverlay> {
  ImageStream? _stream;
  Size? _original;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      final next = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      if (mounted && next != _original) setState(() => _original = next);
    },
    onError: (error, stack) {
      if (mounted && _original != null) setState(() => _original = null);
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant SkyPhotoOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset != widget.asset) {
      _original = null;
      _resolve();
    }
  }

  void _resolve() {
    final next = AssetImage(
      widget.asset,
    ).resolve(createLocalImageConfiguration(context));
    if (next.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = next..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final original = _original;
    if (original == null) return const SizedBox.shrink();
    final scaler = MediaQuery.textScalerOf(context);
    final captionHeight =
        scaler.scale(16) * 2.45 + scaler.scale(12) * 1.25 + 11;
    final fit = skyPhotoPlacement(
      bounds: widget.bounds,
      anchor: widget.anchor,
      original: original,
      zoom: widget.zoom,
      captionHeight: captionHeight,
      captionMinWidth: 150 * scaler.scale(12) / 12,
    );
    if (fit == null) return const SizedBox.shrink();

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: widget.mix),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: Stack(
        children: [
          Positioned.fromRect(
            rect: fit.photo,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                widget.asset,
                key: const ValueKey('sky-close-up-image'),
                fit: BoxFit.contain,
                semanticLabel: 'Astrophotograph of ${widget.subject}',
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: fit.caption,
            child: Material(
              color: const Color(0xff111726),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.subject,
                      key: const ValueKey('sky-close-up-name'),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        height: 1.16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.archival ? 'Archival photo' : 'Photo'}: $skyPhotoCredit',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xffc9d5ea),
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
