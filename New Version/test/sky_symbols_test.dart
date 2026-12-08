import 'dart:ui';

import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_symbols.dart';
import 'package:flutter_test/flutter_test.dart';

SkySymbol symbol(String? type, {bool moving = false}) => SkySymbol.of(
  SkyObject(
    'id',
    'name',
    '',
    const Equatorial(0, 0),
    6,
    deepSkyType: type,
    isPlanetary: moving,
  ),
);

void main() {
  test('stellar, galactic and other chart symbols use their catalog class', () {
    expect(symbol(null), SkySymbol.star);
    expect(symbol(null, moving: true), SkySymbol.solarSystem);
    for (final kind in [
      'Galaxy',
      'Galaxy pair',
      'Galaxy triplet',
      'Galaxy group',
    ]) {
      expect(symbol(kind), SkySymbol.galaxy);
    }
    expect(symbol('Open cluster'), SkySymbol.otherDeepSky);
  });

  test('nebular entries use individual subtype colors and larger markers', () {
    final classes = {
      'Cluster with nebula': SkySymbol.nebula,
      'H II region': SkySymbol.emissionNebula,
      'Reflection nebula': SkySymbol.reflectionNebula,
      'Planetary nebula': SkySymbol.planetaryNebula,
      'Supernova remnant': SkySymbol.remnant,
    };
    for (final entry in classes.entries) {
      final actual = symbol(entry.key);
      expect(actual, entry.value);
      expect(actual.isNebular, isTrue);
      expect(actual.labelClearance, greaterThan(SkySymbol.star.labelClearance));
    }
    expect(
      classes.values.map((s) => s.color).toSet(),
      hasLength(classes.length),
    );
  });
  test('galaxies draw an oval and nebulae a filled irregular path', () {
    const center = Offset(30, 42);
    final fill = Paint();
    final line = Paint()..style = PaintingStyle.stroke;
    final galaxies = TestRecordingCanvas();
    SkySymbol.galaxy.paintDeepSky(galaxies, center, fill, line);
    final oval = galaxies.invocations.first.invocation;
    expect(oval.memberName, #drawOval);
    final ellipse = oval.positionalArguments.first as Rect;
    expect(ellipse.center, center);
    expect(ellipse.width, greaterThan(ellipse.height));

    final nebulae = TestRecordingCanvas();
    SkySymbol.emissionNebula.paintDeepSky(nebulae, center, fill, line);
    final calls = nebulae.invocations.map((entry) => entry.invocation).toList();
    expect(calls.map((call) => call.memberName), [#drawPath, #drawPath]);
    final cloud = calls.first.positionalArguments.first as Path;
    expect(cloud.contains(center), isTrue);
    expect(cloud.contains(cloud.getBounds().topLeft), isFalse);
    expect(
      fill.color.toARGB32(),
      SkySymbol.emissionNebula.color.withAlpha(75).toARGB32(),
    );
  });
}
