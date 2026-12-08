import 'package:celestify_features/sky/sky_constellations.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_profile_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'IAU constellation lookup handles poles, RA wrap, and famous objects',
    () {
      expect(skyConstellation(const Equatorial(0, 90)), 'Ursa Minor');
      expect(skyConstellation(const Equatorial(359.999, -90)), 'Octans');
      expect(
        skyConstellation(const Equatorial(101.2872, -16.7161)),
        'Canis Major',
      );
      expect(skyConstellation(const Equatorial(10.6848, 41.2691)), 'Andromeda');
      expect(skyConstellation(const Equatorial(83.8187, -5.3897)), 'Orion');
      expect(skyConstellation(const Equatorial(0, 100)), isNull);
    },
  );

  test('region entries are distinct from point objects', () {
    expect(skyRegionKind('milky-way'), 'Our galaxy');
    expect(skyRegionKind('const-Orion'), 'Constellation');
    expect(skyRegionKind('ngc-NGC1976'), isNull);
    expect(
      skyProfileExtras.map((o) => o.id).toSet().length,
      skyProfileExtras.length,
    );
  });

  test('an absent photo is never confused with another object’s asset', () {
    const bundled = {'assets/sky_photos/orion-constellation.jpg'};
    expect(skyPhotoAsset('const-Orion', bundled), bundled.single);
    expect(skyPhotoAsset('ngc-NGC1976', bundled), isNull);
    expect(skyPhotoAsset('unrecognized', bundled), isNull);
  });
}
