import 'package:celestify_features/sky/observer_location.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('observer coordinates round-trip without losing decimal precision', () {
    final original = ObserverLocation.tryCreate(-33.86881234, 151.2093456)!;
    final loaded = ObserverLocation.tryDecode(original.encode())!;
    expect(loaded.latitude, original.latitude);
    expect(loaded.longitude, original.longitude);
  });

  test('supports equator, poles and both sides of the date line', () {
    for (final coordinates in [
      [0, 0],
      [90, 180],
      [-90, -180],
    ]) {
      final location = ObserverLocation.tryDecode(coordinates.toString())!;
      expect(location.latitude, coordinates[0]);
      expect(location.longitude, coordinates[1]);
    }
  });

  test('rejects missing, malformed, wrong-type and out-of-bounds storage', () {
    for (final value in [
      null,
      '',
      '{',
      'null',
      '[1]',
      '[1, 2, 3]',
      '[11, "22"]',
      '[91, 0]',
      '[0, -180.01]',
      '[1e999, 1]',
      '{"lat": 10, "lon": 20}',
    ]) {
      expect(ObserverLocation.tryDecode(value), isNull, reason: '$value');
    }
    expect(ObserverLocation.tryCreate(double.nan, 0), isNull);
    expect(ObserverLocation.tryCreate(0, double.infinity), isNull);
  });
}
