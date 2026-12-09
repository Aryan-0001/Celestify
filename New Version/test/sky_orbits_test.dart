import 'dart:io';
import 'dart:math' as math;

import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/sky_orbits.dart';
import 'package:flutter_test/flutter_test.dart';

double angularDifference(Horizon a, Horizon b) {
  final chord =
      (SkyDirection.fromHorizon(a) - SkyDirection.fromHorizon(b)).length;
  return 2 * math.asin((chord / 2).clamp(0, 1)) * 180 / math.pi;
}

void main() {
  const eps = Duration(microseconds: 1);
  final tracks = {for (final t in defaultSkyOrbits) t.id: t};
  final iss = tracks[SkyOrbitTrack.issId]!;

  test(
    'Hubble look angles match independent Skyfield SGP4 on the same TLE',
    () {
      final hubble = tracks[SkyOrbitTrack.hubbleId]!;
      final lines = File(
        'test/fixtures/satellite_hubble_reference.csv',
      ).readAsLinesSync().skip(1).toList();
      expect(hubble.epoch, DateTime.utc(2026, 12, 8, 15, 15, 32, 402, 16));
      expect(hubble.kind, SkyOrbitKind.satellite);
      final sites = <(double, double)>{};
      final altitudes = <double>[];
      for (final line in lines) {
        final fields = line.split(',');
        double v(int i) => double.parse(fields[i]);
        final utc = DateTime.parse(fields[0]), lat = v(1), lon = v(2);
        sites.add((lat, lon));
        final app = hubble.positionAt(utc, lat, lon)!;
        altitudes.add(app.horizon.alt);
        expect(
          angularDifference(app.horizon, Horizon(v(4), v(5))),
          lessThan(.008),
          reason: '$utc, $lat, $lon',
        );
        expect(app.distanceKm, closeTo(v(6), .05));
      }
      expect(lines, hasLength(18));
      expect(sites, hasLength(3));
      expect(altitudes.any((a) => a > 60), isTrue);
      expect(altitudes.any((a) => a < -60), isTrue);
      expect(hubble.tleText, isNull, reason: 'manual refresh is ISS-only');
    },
  );

  test(
    'ISS agreement with NASA operational trajectory and independent SGP4',
    () {
      final lines = File(
        'test/fixtures/satellite_iss_reference.csv',
      ).readAsLinesSync().skip(1).toList();
      final sites = <(double, double)>{};
      var above = 0;
      var below = 0;
      for (final line in lines) {
        final f = line.split(',');
        final utc = DateTime.parse(f[0]);
        double v(int i) => double.parse(f[i]);
        final lat = v(1), lon = v(2);
        sites.add((lat, lon));
        final actual = iss.positionAt(utc, lat, lon)!;
        final oem = Horizon(v(4), v(5));
        final comparisonTle = Horizon(v(7), v(8));
        if (oem.alt > 5) above++;
        if (oem.alt < 0) below++;
        final label = '$utc at $lat, $lon';
        expect(
          angularDifference(actual.horizon, oem),
          lessThan(.25),
          reason: label,
        );
        expect(actual.distanceKm, closeTo(v(6), 4), reason: label);
        expect(
          angularDifference(actual.horizon, comparisonTle),
          lessThan(.007),
          reason: label,
        );
        expect(actual.distanceKm, closeTo(v(9), .05), reason: label);
        final roundTrip = SkyFrame(utc, lat, lon).local(actual.equatorial);
        expect(angularDifference(actual.horizon, roundTrip), lessThan(1e-8));
      }
      expect(lines, hasLength(21));
      expect(sites, hasLength(3));
      expect(above, greaterThan(10));
      expect(below, greaterThan(2));
    },
  );

  test(
    'minor bodies interpolate to separate NASA/JPL Horizons observer results',
    () {
      final lines = File(
        'test/fixtures/minor_body_horizons_reference.csv',
      ).readAsLinesSync().skip(1);
      final tested = <String, int>{};
      for (final line in lines) {
        final f = line.split(',');
        double v(int i) => double.parse(f[i]);
        final t = tracks[f[3]]!;
        final actual = t.positionAt(DateTime.parse(f[0]), v(1), v(2))!;
        final ref = Horizon(v(4), v(5));
        expect(
          angularDifference(actual.horizon, ref),
          lessThan(.012),
          reason: '${t.name} ${f[0]}',
        );
        expect(
          (actual.distanceKm / (149597870.7 * v(6)) - 1).abs(),
          lessThan(.0001),
          reason: '${t.name} slant range ${f[0]}',
        );
        tested.update(t.id, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(tested, {'orbit-ceres': 5, 'orbit-vesta': 5, 'orbit-encke': 5});
      expect(tracks['orbit-ceres']!.classification, 'Dwarf planet');
    },
  );

  test(
    'trusted dated tables do not extrapolate one microsecond past their bounds',
    () {
      expect(iss.epoch, DateTime.utc(2026, 12, 8, 13, 14, 10, 748, 256));
      for (final t in tracks.values) {
        expect(t.positionAt(t.validFrom, 28, 77), isNotNull, reason: t.id);
        expect(t.positionAt(t.validThrough, 28, 77), isNotNull, reason: t.id);
        expect(
          t.positionAt(t.validFrom.subtract(eps), 28, 77),
          isNull,
          reason: t.id,
        );
        expect(
          t.positionAt(t.validThrough.add(eps), 28, 77),
          isNull,
          reason: t.id,
        );
        expect(t.positionAt(t.epoch, double.nan, 77), isNull);
        expect(t.positionAt(t.epoch, 28, 185), isNull);
      }
      expect(tracks['orbit-encke']!.validFrom, DateTime.utc(2026, 11, 10));
      expect(tracks['orbit-vesta']!.validThrough, DateTime.utc(2027, 3, 20));
    },
  );

  test('pasting ISS TLE enforces checksums, ID, epoch, and refresh window', () {
    final rows = iss.tleText!.split('\n');
    final fromTwoLines = SkyOrbitTrack.parseTle(' ${rows[1]}\r\n${rows[2]} ');
    expect(fromTwoLines.epoch, iss.epoch);
    expect(fromTwoLines.tleText, iss.tleText);
    expect(() => SkyOrbitTrack.parseTle('unrelated'), throwsFormatException);
    expect(
      () => SkyOrbitTrack.parseTle('${rows[1]}\n${rows[2]}x'),
      throwsFormatException,
    );
    expect(
      () => SkyOrbitTrack.parseTle(
        '${rows[1]}\n${rows[2].replaceFirst('25544', '25545')}',
      ),
      throwsFormatException,
    );
    final badChecksum = rows[1].replaceFirst('16183', '06183');
    expect(
      () => SkyOrbitTrack.parseTle('$badChecksum\n${rows[2]}'),
      throwsFormatException,
    );
    String checksummed(String s) {
      final core = s.substring(0, 68);
      var sum = 0;
      for (final ch in core.split('')) {
        sum += ch == '-' ? 1 : int.tryParse(ch) ?? 0;
      }
      return '$core${sum % 10}';
    }

    final invalidEpoch = checksummed(rows[1].replaceFirst('26342.', '26367.'));
    expect(
      () => SkyOrbitTrack.parseTle('$invalidEpoch\n${rows[2]}'),
      throwsFormatException,
    );
    final newer = checksummed(rows[1].replaceFirst('26342.', '26344.'));
    final imported = SkyOrbitTrack.parseTle('ISS\n$newer\n${rows[2]}');
    expect(imported.source, 'Imported ISS TLE');
    expect(imported.epoch, iss.epoch.add(const Duration(days: 2)));
    final later = iss.validThrough.add(eps);
    expect(iss.positionAt(later, 28, 77), isNull);
    expect(imported.positionAt(later, 28, 77), isNotNull);
  });
}
