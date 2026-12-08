import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class ObserverLocation {
  const ObserverLocation._(this.latitude, this.longitude);

  static const newDelhi = ObserverLocation._(28.6139, 77.2090);

  final double latitude;
  final double longitude;

  static ObserverLocation? tryCreate(double? latitude, double? longitude) {
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    return ObserverLocation._(latitude, longitude);
  }

  static ObserverLocation? tryDecode(String? value) {
    if (value == null) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is List && decoded.length == 2) {
        final [latitude, longitude] = decoded;
        if (latitude is num && longitude is num) {
          return tryCreate(latitude.toDouble(), longitude.toDouble());
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String encode() => jsonEncode([latitude, longitude]);
}

abstract interface class ObserverLocationStore {
  Future<ObserverLocation?> load();
  Future<void> save(ObserverLocation? location);
}

class DeviceObserverLocationStore implements ObserverLocationStore {
  static final instance = DeviceObserverLocationStore();
  static const key = 'celestify.sky.observer.v1';

  // Avoid reading stale data when the map is closed during a write and
  // immediately reopened. This store is shared across map routes.
  Future<void>? _pending;

  @override
  Future<ObserverLocation?> load() async {
    await _pending;
    final value = (await SharedPreferencesAsync().getAll(
      allowList: {key},
    ))[key];
    return ObserverLocation.tryDecode(value is String ? value : null);
  }

  @override
  Future<void> save(ObserverLocation? location) {
    final operation = (_pending ?? Future<void>.value()).then((_) {
      final preferences = SharedPreferencesAsync();
      return location == null
          ? preferences.remove(key)
          : preferences.setString(key, location.encode());
    });
    // A failed operation is reported to its caller without poisoning the queue.
    _pending = operation.then((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }
}
