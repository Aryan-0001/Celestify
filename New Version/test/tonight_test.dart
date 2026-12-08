import 'package:celestify_features/sky/observer_location.dart';
import 'package:celestify_features/sky/sky_math.dart';
import 'package:celestify_features/sky/tonight.dart';
import 'package:flutter_test/flutter_test.dart';

const orion = SkyObject(
  'm42',
  'Orion Nebula',
  'M42',
  Equatorial(83.8187, -5.3897),
  4,
  deepSkyType: 'Nebula',
);
const southern = SkyObject('south', 'Southern pole', '', Equatorial(0, -90), 0);

void main() {
  test(
    'Delhi winter night gives Orion a dark window but excludes southern pole',
    () {
      final observer = ObserverLocation.newDelhi;
      final plan = planTonight(DateTime.utc(2026, 12, 8, 11), observer, [
        orion,
        southern,
      ]);
      expect(plan.ephemerisAvailable, isTrue);
      expect(plan.darkStart, isNotNull);
      expect(plan.darkEnd!.isAfter(plan.darkStart!), isTrue);
      final target = plan.targets.singleWhere((row) => row.object.id == 'm42');
      final frame = SkyFrame(
        target.best,
        observer.latitude,
        observer.longitude,
      );
      expect(frame.position(frame.sun()!).alt, lessThan(-18));
      expect(target.altitude, greaterThan(30));
      expect(target.moonPenalty, inInclusiveRange(0, 1));
      expect(plan.targets.any((row) => row.object.id == 'south'), isFalse);
    },
  );

  test('no artificial target window in polar summer', () {
    final plan = planTonight(
      DateTime.utc(2026, 6, 21),
      ObserverLocation.tryCreate(78, 16)!,
      [orion],
    );
    expect(plan.ephemerisAvailable, isTrue);
    expect(plan.darkStart, isNull);
    expect(plan.targets, isEmpty);
  });

  test(
    'ranks qualifying targets stably and gives 10 minute or longer windows',
    () {
      final plan = planTonight(
        DateTime.utc(2026, 12, 8, 12),
        ObserverLocation.newDelhi,
        [orion],
      );
      for (var i = 0; i < plan.targets.length; i++) {
        final row = plan.targets[i];
        expect(
          row.end.difference(row.start).inMinutes,
          greaterThanOrEqualTo(10),
        );
        expect(row.best.isBefore(row.start), isFalse);
        expect(row.best.isAfter(row.end), isFalse);
        if (i > 0)
          expect(plan.targets[i - 1].score, greaterThanOrEqualTo(row.score));
      }
    },
  );
}
