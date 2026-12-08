import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../sky/observer_location.dart';
import '../sky/sky_math.dart';
import '../sky/tonight.dart';

typedef TonightPreview = ({ObserverLocation location, TonightPlan plan});

Future<List<SkyObject>>? _catalog;

List<SkyObject> _shortlist(List<String> sources) {
  final stars = (jsonDecode(sources.first) as List)
      .cast<List<dynamic>>()
      .where((row) => (row[5] as num) <= 2.5)
      .map(SkyObject.fromHyg);
  final deep =
      (jsonDecode(sources.last) as List)
          .cast<List<dynamic>>()
          .where((row) => (row[5] as num?) != null && (row[5] as num) <= 9)
          .map(SkyObject.fromOpenNgc)
          .toList()
        ..sort((a, b) {
          final brightness = a.magnitude.compareTo(b.magnitude);
          return brightness != 0 ? brightness : a.id.compareTo(b.id);
        });
  return List.unmodifiable(stars.followedBy(deep).take(400));
}

Future<List<SkyObject>> _loadCatalog() async {
  const assets = ['assets/sky_stars.json', 'assets/sky_deep_sky.json'];
  try {
    final sources = await Future.wait(
      assets.map(rootBundle.loadString),
    ).timeout(const Duration(seconds: 10));
    return await compute(_shortlist, sources);
  } catch (_) {
    for (final asset in assets) {
      rootBundle.evict(asset);
    }
    _catalog = null;
    rethrow;
  }
}

TonightPlan _plan((DateTime, ObserverLocation, List<SkyObject>) input) =>
    planTonight(input.$1, input.$2, input.$3);

Future<ObserverLocation> _observer() async {
  try {
    final saved = await DeviceObserverLocationStore.instance.load().timeout(
      const Duration(seconds: 5),
    );
    return saved ?? ObserverLocation.newDelhi;
  } catch (_) {
    return ObserverLocation.newDelhi;
  }
}

Future<TonightPreview> loadTonightPreview() async {
  final (catalog, observer) = await (
    _catalog ??= _loadCatalog(),
    _observer(),
  ).wait;
  final plan = await compute(_plan, (DateTime.now(), observer, catalog));
  return (location: observer, plan: plan);
}
