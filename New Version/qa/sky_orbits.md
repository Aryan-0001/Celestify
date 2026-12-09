# Offline moving-object data and validation

Celestify makes no network requests for these objects. It calculates the
geometric position at the selected map time for a sea-level WGS84 observer.
Below-horizon markers are positions, not visibility predictions. Brightness,
terrain, clouds, refraction, and illumination are not modeled here.

## International Space Station

- Public source: [CelesTrak GP TLE, NORAD 25544](https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=TLE).
- The bundled TLE epoch is **2026-12-08 13:14:10.748256 UTC**. Positions are
  hidden outside **±72 hours** of that epoch, including in simulation or
  an observing search. No silent extrapolation or automatic data refresh.
- A new two- or three-line ISS TLE can be copied from a reputable public
  source and pasted into the app. The importer checks both NORAD IDs, the
  original 69-column checksums, a valid epoch, and plausible ISS elements.
  A checksum verifies copy integrity, not the publisher or orbit accuracy.
  The same ±72-hour cutoff applies to imported sets. Use the latest TLE
  available if planning an observation: a maneuver can invalidate a TLE
  even within the cutoff.
- Algorithm: [satellite_observer 1.0.1](https://pub.dev/packages/satellite_observer/versions/1.0.1)
  (MIT, Maciej Starosielec); pure-Dart Vallado SGP4/SDP4 and WGS84 horizon
  rotation. Flutter bundles the package license with application notices.

`test/fixtures/satellite_iss_reference.csv` uses two separate references.
The orbital trajectory comes from the
[NASA/JSC TOPO operational Orbit Ephemeris Message](https://nasa-public-data.s3.amazonaws.com/iss-coords/current/ISS_OEM/ISS.OEM_J2K_EPH.txt),
generated **2026-12-07 16:49:34.896 UTC** in EME2000. Take the exact NASA
state-vector rows for the included UTC times. From the EME2000 position,
subtract the sea-level WGS84 observer position and rotate to the local
north/east/up frame using [Skyfield 1.54](https://rhodesmill.org/skyfield/),
approximating EME2000 as GCRS at the sub-arcsecond chart level. Use the norm
of the resulting vector for range and the geometric spherical angles for
azimuth/elevation. For the second reference, construct Skyfield's
`EarthSatellite` from the identical CelesTrak TLE and use its independent
SGP4 and alt/az conversion.

At 21 samples from New Delhi, Sydney, and London, including above- and
below-horizon points and dates on each side of the TLE epoch, angular
separation was at most **0.183°** and slant range differed by up to **2.46
km** from NASA JSC's predicted trajectory. Against Skyfield using the same
TLE, angular separation was at most **0.0045°**, with slant range within
**0.030 km**. These are sampled comparisons, not promises about actual
future position or the full validity interval.

## Hubble Space Telescope

Hubble (NORAD 20580) uses the same SGP4 pipeline and ±72-hour hard stop.
The [CelesTrak TLE](https://celestrak.org/NORAD/elements/gp.php?CATNR=20580&FORMAT=TLE)
epoch is **2026-12-08 15:15:32.402016 UTC**, so the bundled last plotted
instant is **2026-12-11 15:15:32.402016 UTC**. Manual TLE import is ISS-only
in this release: Hubble disappears after its sample ages, rather than
showing a guessed position.

`test/fixtures/satellite_hubble_reference.csv` compares 18 geometric
alt/az points in New Delhi, Honolulu, and Nairobi against independent
Skyfield SGP4 with the same TLE, including near-overhead and below-horizon
points across several days. The sampled maximum angular difference was
**0.0045°** and slant range difference **0.023 km**. This checks the
calculation, not the accuracy of the source TLE against independently
measured Hubble positions.

## Ceres, Vesta, and Comet 2P/Encke

Fixed daily [NASA/JPL Horizons](https://ssd.jpl.nasa.gov/horizons/) vectors
cover **2026-11-10 00:00 UTC to 2027-03-20 00:00 UTC**, inclusive. Ceres
is a dwarf planet in the asteroid belt; Vesta is an asteroid. The plots
use cubic interpolation of geocentric J2000 equatorial vectors, not
long-term two-body extrapolation. Coordinates are unavailable outside the
data interval. A plot marker does not mean an object can be seen unaided.

Replay through the [Horizons API](https://ssd-api.jpl.nasa.gov/doc/horizons.html)
with the following query settings. Check the returned target identity before
transcribing: a bare comet nickname or number may match a different body.

```
COMMAND='1;'                 # 1 Ceres; JPL solution 48
COMMAND='4;'                 # 4 Vesta; JPL solution 36
COMMAND='DES=2P;CAP;NOFRAG'   # 2P/Encke; JPL solution K273/34
EPHEM_TYPE='VECTORS'
CENTER='500@399'
REF_PLANE='FRAME'
REF_SYSTEM='ICRF'
OUT_UNITS='AU-D'
VEC_CORR='LT'
VEC_TABLE='1'
TIME_TYPE='UT'
START_TIME='2026-11-10 00:00'
STOP_TIME='2027-03-20 00:00'
STEP_SIZE='1 d'
CSV_FORMAT='YES'
```

For independent horizon checks, use the same objects but a separate
`OBSERVER` table with `CENTER='coord@399'`, `COORD_TYPE='GEODETIC'`,
`SITE_COORD='77.2167,28.6667,0'`, `QUANTITIES='1,4,9,20'`,
`APPARENT='AIRLESS'`, `EXTRA_PREC='YES'`, `ANG_FORMAT='DEG'`, and the
separately quoted `TLIST` sample UTC times in
`test/fixtures/minor_body_horizons_reference.csv`. These samples are between
the daily knots, including near both endpoints. Maximum angular difference
in 15 samples was **0.0068°**. The small nonzero residual includes the
distinction between approximate mean-of-date positions in Celestify and
apparent airless positions from JPL.
