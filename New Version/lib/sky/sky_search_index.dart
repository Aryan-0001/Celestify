import 'sky_math.dart';

const _maxResults = 60;
const _aliasSeparator = '·';
final _identifier = RegExp(r'\b(messier|m|ngc|ic|hip)\s*0*(\d+)');

String _catalogKey(String text) => text.trim().toLowerCase().replaceAllMapped(
  _identifier,
  (match) => '${match[1] == 'messier' ? 'm' : match[1]}${match[2]}',
);

String _aliasKeys(String raw) {
  if (raw.isEmpty) return '';
  final normalized = raw.contains(_aliasSeparator)
      ? raw.split(_aliasSeparator).map(_catalogKey).join(_aliasSeparator)
      : _catalogKey(raw);
  return '$_aliasSeparator$normalized$_aliasSeparator';
}

/// Search ordering is exact name/alias first, then substring matches, both
/// in display order. Solar-system targets precede the static catalog. The
/// catalog keys are lazy so opening or animating the map does not build them.
class SkySearchIndex {
  SkySearchIndex(Iterable<SkyObject> objects)
    : _objects = List.unmodifiable(objects);

  final List<SkyObject> _objects;
  // Two parallel arrays avoid retaining a row object and an alias list for
  // every star and galaxy. Delimiters keep exact alias checks token-bounded.
  late final _names = [for (final object in _objects) _catalogKey(object.name)];
  late final _aliases = [
    for (final object in _objects) _aliasKeys(object.alias),
  ];

  List<SkyObject> search(String query, {List<SkyObject> bodies = const []}) {
    final needle = _catalogKey(query);
    if (needle.isEmpty) {
      return bodies.followedBy(_objects).take(_maxResults).toList();
    }

    final exact = <SkyObject>[], partial = <SkyObject>[];
    final useAliases = !needle.contains(_aliasSeparator);
    final exactAlias = '$_aliasSeparator$needle$_aliasSeparator';
    void collect(SkyObject object, String name, String aliases) {
      if (name == needle || (useAliases && aliases.contains(exactAlias))) {
        exact.add(object);
      } else if (partial.length < _maxResults &&
          (name.contains(needle) || (useAliases && aliases.contains(needle)))) {
        partial.add(object);
      }
    }

    for (final body in bodies) {
      collect(body, _catalogKey(body.name), _aliasKeys(body.alias));
      if (exact.length == _maxResults) return exact;
    }
    for (var i = 0; i < _objects.length; i++) {
      collect(_objects[i], _names[i], _aliases[i]);
      if (exact.length == _maxResults) return exact;
    }
    return exact.followedBy(partial).take(_maxResults).toList();
  }
}
