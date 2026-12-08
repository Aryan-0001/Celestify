import 'sky_math.dart';

const skyProfileExtras = <SkyObject>[
  // Region profiles are searchable but never projected as point targets.
  SkyObject(
    'milky-way',
    'Milky Way',
    'Our galaxy',
    Equatorial(0, 0),
    double.infinity,
  ),
  SkyObject(
    'const-Orion',
    'Orion constellation',
    'Orion · The Hunter',
    Equatorial(0, 0),
    double.infinity,
  ),
  SkyObject(
    'leo-triplet',
    'Leo Triplet',
    'M65 · M66 · NGC 3628',
    Equatorial(169.95, 13.3),
    double.infinity,
    deepSkyType: 'Galaxy group',
  ),
  SkyObject(
    'barnard-33',
    'Horsehead Nebula',
    'Barnard 33 · B33',
    Equatorial(85.248, -2.458),
    double.infinity,
    deepSkyType: 'Dark nebula',
  ),
];

String? skyRegionKind(String id) => switch (id) {
  'const-Orion' => 'Constellation',
  'milky-way' => 'Our galaxy',
  _ => null,
};

const _friendlyNames = <String, (String, String)>{
  'NGC7635': ('Bubble Nebula', 'Caldwell 11'),
  'NGC6888': ('Crescent Nebula', 'Caldwell 27'),
  'NGC6960': ('Western Veil Nebula', 'Caldwell 34 · Witch’s Broom'),
  'NGC6992': ('Eastern Veil Nebula', 'Caldwell 33'),
  'NGC6656': ('M22', 'Sagittarius Cluster'),
  'NGC2359': ('Thor’s Helmet Nebula', "Thor's Helmet"),
  'NGC2068': ('M78', "Casper’s Ghost Nebula · Casper's Ghost"),
  'NGC2174': ('Monkey Head Nebula', 'Monkey Head'),
  'NGC891': ('Silver Sliver Galaxy', 'Caldwell 23'),
  'NGC2392': ('Lion Nebula', 'Caldwell 39 · Clown Face Nebula'),
};

SkyObject skyProfileCatalogObject(List<dynamic> row) {
  final preferred = _friendlyNames[row.first];
  if (preferred == null) return SkyObject.fromOpenNgc(row);
  final copy = [...row];
  copy[1] = preferred.$1;
  copy[2] = {
    preferred.$2,
    '${row[0]}',
    if (row[2] != '') '${row[2]}',
  }.join(' · ');
  return SkyObject.fromOpenNgc(copy);
}

const _photoNames = <String, String>{
  'milky-way': 'milky-way',
  'const-Orion': 'orion-constellation',
  'ngc-NGC7635': 'bubble',
  'ngc-NGC6888': 'crescent',
  'ngc-NGC6960': 'western-veil',
  'ngc-NGC6992': 'eastern-veil',
  'ngc-NGC6995': 'eastern-veil',
  'ngc-NGC6656': 'm22',
  'ngc-NGC5236': 'm83',
  'leo-triplet': 'leo-triplet',
  'ngc-NGC2359': 'thors-helmet',
  'ngc-NGC2068': 'caspers-ghost',
  'ngc-NGC2174': 'monkey-head',
  'ngc-NGC1976': 'm42',
  'moon': 'moon',
  'ngc-NGC224': 'm31',
  'ngc-NGC891': 'ngc891',
  'sun': 'sun',
  'ngc-NGC2903': 'ngc2903',
  'ngc-NGC2392': 'lion',
  'barnard-33': 'horsehead',
};

const skyPhotoCredit = '@astro_.0101';

String? skyPhotoAsset(String id, Set<String> available) {
  final name = _photoNames[id];
  if (name == null) return null;
  final path = 'assets/sky_photos/$name.jpg';
  return available.contains(path) ? path : null;
}

Iterable<String> skyPhotographedIds(Set<String> available) =>
    _photoNames.keys.where((id) => skyPhotoAsset(id, available) != null);
