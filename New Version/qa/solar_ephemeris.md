# Offline solar-system position and metadata checks

The Sky chart models the Sun, Moon, and Mercury through Neptune (excluding the
observer planet Earth) from 1800 through 2050. The planetary position series
(VSOP87B) and Improved Lunar Ephemeris are adapted from [Astronomy Engine
v2.1.19](https://github.com/cosinekitty/astronomy/tree/v2.1.19), MIT. Planet
positions include approximate light travel time; topocentric altitude and
azimuth include sea-level WGS84 observer parallax. The app uses mean-of-date
coordinates and models neither atmospheric refraction, mountains, apparent
aberration and nutation, nor variations in Earth rotation beyond its sidereal
time and ΔT models. Positions are for sky viewing and planning, not precision
telescope alignment or occultation predictions.

## Independent check against NASA/JPL Horizons

`test/fixtures/solar_horizons_topocentric.csv` contains 144 samples from the
[NASA/JPL Horizons API](https://ssd-api.jpl.nasa.gov/doc/horizons.html): all
9 bodies at 16 instants spanning 1800 to 2050, including positions above and
below the horizon, from New Delhi (+28.6667°, +77.2167°) and Sydney
(−33.8688°, +151.2093°). Celestify does not call the service at runtime.
To reproduce, use the distinct UTC times at each site in the fixture as
individually quoted entries in `TLIST` and query each target with these settings:

```
EPHEM_TYPE=OBSERVER
CENTER='coord@399'
COORD_TYPE='GEODETIC'
SITE_COORD='<longitude degrees east>,<latitude degrees north>,0'
QUANTITIES='1,4,9,13,20'
ANG_FORMAT='DEG'
CSV_FORMAT='YES'
EXTRA_PREC='YES'
APPARENT='AIRLESS'
```

COMMAND IDs: Sun 10, Moon 301, Mercury 199, Venus 299, Mars 499, Jupiter
599, Saturn 699, Uranus 799, Neptune system barycenter 8 for historical
coverage and Neptune center 899 for the three New Delhi dates from 2026
onward. Columns are date, site,
object, apparent airless azimuth/elevation, angular diameter, observer range,
and visual magnitude. Magnitude and diameter are absent where not supplied
by JPL. Neptune's physical diameter and modeled magnitude are distinct from
those of the system barycenter used for the directional regression.

The test compares unit-vector separation rather than raw azimuth error
(the latter can grow near the zenith even when the map position is close).
Reference angular diameter and distance are from a particular observing
site; Celestify displays a standard geocentric estimate. Parallax affects
this comparison most for the Moon. These are sampled errors only, not
accuracy bounds over every time or observer location.

| Target | Before, sampled max | After, sampled max |
| --- | ---: | ---: |
| Sun | 0.01159° | 0.00779° |
| Moon | 0.04867° | 0.00314° |
| Mercury | 0.01879° | 0.00761° |
| Venus | 0.01575° | 0.00684° |
| Mars | 0.01794° | 0.00706° |
| Jupiter | 0.09816° | 0.00703° |
| Saturn | 0.17139° | 0.00905° |
| Uranus | 0.03013° | 0.00734° |
| Neptune | 0.01966° | 0.00983° |

## Further sources

- [NASA GSFC, Espenak and Meeus ΔT polynomials](https://eclipse.gsfc.nasa.gov/SEcat5/deltatpoly.html).
- [IAU B2/B3 nominal quantities (Prša et al.)](https://doi.org/10.3847/0004-6256/152/2/41), including the solar radius and astronomical unit.
- [JPL planetary radii](https://ssd.jpl.nasa.gov/planets/phys_par.html),
  [NASA lunar radius](https://nssdc.gsfc.nasa.gov/planetary/factsheet/moonfact.html)
  and [NAIF planetary pole directions](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/pck00011.tpc).
- [Mallama and Hilton, 2018](https://doi.org/10.1016/j.ascom.2018.08.002)
  for visual magnitudes. Celestify includes Saturn's rings in estimated
  brightness when supported by the model, but angular diameter is for
  the planet's equatorial disk only. Mars's rotational/seasonal terms
  are omitted, Uranus uses a planetocentric approximation, and uncertain
  extrapolations near Mercury/Venus conjunctions are omitted.
- [Krisciunas and Schaefer, 1991](https://doi.org/10.1086/132921) for the
  approximate Moon magnitude. The values do not account for atmospheric
  extinction, eclipses, or irregular variation in the appearance of an
  extended disk.
