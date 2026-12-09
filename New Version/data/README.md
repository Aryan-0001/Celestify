# Offline star and deep-sky catalogs

With Python 3.11+ run this from `New Version/` using the exact snapshots below.
The generator checks the SHA-256 of each input before reading it.

```sh
hyg_ref=c7f7f883fe678cc7680169a50ccd7dcc49b060ce
ngc_ref=be3cd6c5498806a2fbb2f7e0452ef802dbb02be0
curl -fL "https://raw.githubusercontent.com/astronexus/HYG-Database/$hyg_ref/hyg/CURRENT/hygdata_v41.csv" -o /tmp/hyg-v41.csv
curl -fL "https://raw.githubusercontent.com/mattiaverga/OpenNGC/$ngc_ref/database_files/NGC.csv" -o /tmp/OpenNGC.csv
curl -fL "https://raw.githubusercontent.com/mattiaverga/OpenNGC/$ngc_ref/database_files/addendum.csv" -o /tmp/OpenNGC-addendum.csv
python3 data/refresh_catalogs.py /tmp/hyg-v41.csv /tmp/OpenNGC.csv /tmp/OpenNGC-addendum.csv
```

The HYG rows are ID, name, optional HIP ID (empty when absent), J2000 right
ascension in degrees, J2000 declination in degrees, apparent visual magnitude,
and estimated distance in parsecs (or null for missing/dubious values).
The magnitude cap is 7.0, not an observing claim. These are catalog coordinates
rather than a proper-motion or distance solution.

The OpenNGC rows are ID, name, aliases, J2000 right ascension and declination in
degrees, apparent V magnitude (or null), type, and major/minor angular axes in
arcminutes (each nullable). Physical diameter and distance cannot be inferred
from angular size alone. Some entries are group centers, distinct from their
individual members. The addendum Horsehead is not reimported because Celestify
already includes the photo-backed Horsehead profile.

See `assets/sky_catalog_attribution.txt` for bundled source credits and license
details.
