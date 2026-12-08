import 'dart:math' as math;
import 'dart:ui';

import 'package:celestify_features/ui/celestify_theme.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final light = math.max(a.computeLuminance(), b.computeLuminance());
  final dark = math.min(a.computeLuminance(), b.computeLuminance());
  return (light + .05) / (dark + .05);
}

void main() {
  test('night palette supports small-print contrast on content surfaces', () {
    final c = celestifyTheme().colorScheme;
    for (final surface in [
      c.surface,
      c.surfaceContainerLow,
      c.surfaceContainer,
    ]) {
      expect(contrast(c.onSurface, surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.onSurfaceVariant, surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.primary, surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.secondary, surface), greaterThanOrEqualTo(4.5));
    }
    expect(contrast(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
    expect(
      contrast(c.onPrimaryContainer, c.primaryContainer),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(c.onSurfaceVariant, const Color(0xff193344)),
      greaterThanOrEqualTo(4.5),
    );
  });
}
