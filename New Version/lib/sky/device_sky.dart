import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'observer_location.dart';

typedef SkyAim = ({double azimuth, double altitude, bool reliable});

abstract interface class SkyDevice {
  bool get supported;
  Future<ObserverLocation> locate();
  Stream<SkyAim> aim(ObserverLocation location);
}

class AndroidSkyDevice implements SkyDevice {
  const AndroidSkyDevice();

  @override
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<ObserverLocation> locate() async {
    final value = await const MethodChannel(
      'celestify/observer',
    ).invokeMapMethod<String, num>('locate');
    return ObserverLocation.tryCreate(
          value?['latitude']?.toDouble(),
          value?['longitude']?.toDouble(),
        ) ??
        (throw const FormatException('Invalid observer coordinates'));
  }

  @override
  Stream<SkyAim> aim(ObserverLocation location) =>
      const EventChannel('celestify/aim')
          .receiveBroadcastStream({
            'latitude': location.latitude,
            'longitude': location.longitude,
          })
          .map((value) {
            final row = value as Map;
            final az = (row['azimuth'] as num).toDouble();
            final alt = (row['altitude'] as num).toDouble();
            if (!az.isFinite ||
                az < 0 ||
                az >= 360 ||
                !alt.isFinite ||
                alt.abs() > 90) {
              throw const FormatException('Invalid pointing coordinates');
            }
            return (
              azimuth: az,
              altitude: alt,
              reliable: row['reliable'] == true,
            );
          });
}
