# Celestify Sky and Stacking

This is a runnable Flutter project for the two new Celestify tools. It is
separate from the existing APK and from the GitHub source snapshot, which
contains `main.dart` but not the rest of the original Flutter project.

## Run locally

With the Flutter SDK installed (verified with Flutter 3.50.1), from this folder:

```sh
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run -d chrome
```

Android runtime testing is separate. To integrate with the full Celestify
app, copy the `lib/sky/` and `lib/stacking/` directories, assets, and catalog
notices into it. Add the asset and dependency entries from this project's
`pubspec.yaml`, then point your Sky and Stacking navigation actions at
`SkyScreen` and `StackingScreen`. Retest on the target Android device before
shipping.

The source uses Flutter's existing Material imports to match the legacy
Celestify code; Flutter 3.50 emits informational migration notices for them.

## Home

**Tonight’s top targets** uses the saved observer location (New Delhi until
you set one) and the next period of astronomical darkness. Tap a target to
preview its best time on Sky. Suggestions are calculated offline and don’t
predict weather or local light pollution. The menu opens **About the
Developer**; its Instagram link opens externally only when tapped.

## Sky

Set the observer latitude and longitude, then explore the current sky.
Manual coordinates are kept locally on this device (in this site's
browser storage on web) and restored the next time you open Sky. If no
valid saved location is available, Sky shows New Delhi as an explicit
default. Open the location dialog to reset your coordinates. No GPS
permission or network connection is needed for manual coordinates. On Android,
**Use my location** in the location dialog asks for a one-time foreground device
fix; the coordinates are only saved when you tap **Apply location**. Denied
permission or an unavailable fix leaves manual entry available. The app does not
request background location.

Tap the compass button on Android to follow the direction the back of the phone
is pointing, using the rotation-vector sensor and local magnetic declination.
The view follows the back of the phone through the entire sphere, including
below the horizon, and accounts for phone roll and display rotation. The
crosshair stays centered, with short frame-by-frame smoothing between sensor
readings. Pointing is approximate. Check the low-accuracy warning or use the
manual chart if the device lacks a suitable sensor. Tap the compass again to
restore the previous manual view.

Android backup
rules exclude the observer settings from Auto Backup and Android device
transfer, so you can set them again on a new device. Search
for an object to see its coordinates even when it is below the horizon.
Search results label each target above or below the geometric horizon at
the map’s live or paused time and chosen location. Daylight and local
conditions can still prevent viewing. Search becomes available once the
local catalog finishes loading and reuses its index while Sky is open.
If the catalog does not load, Sky offers a retry without disabling Solar
System search or the observer controls.
The map updates once a second using the device clock, or four times a
second when orbital markers are enabled. The star and Solar System
calculations do not require your location to be shared with an external app.
The bundled catalogs include 15,598 stars and 12,159 deep-sky objects.
Sky labels plotted stars, bright deep-sky objects, and Solar System bodies
by default. Wide views give priority to the brightest landmarks and limit
labels in dense patches. Zoom in to reveal more names; no markers are
removed by the adaptive name budget. Stars are dots, galaxies are ovals, and nebular
objects are highlighted with irregular symbols whose colors indicate their
catalog class, not their measured shape, size, or color.
The Sun, Moon, and all seven other major planets are calculated separately.
Drag inside the map to look in any direction at 1×. Manual drags keep the
horizon level, and resetting the view centers the horizon facing north. Looking
up or down moves it naturally, including off-screen near zenith or nadir.
Sky opens edge to edge with compact controls over the map. Tap **Show Sky
controls** for the full observing tools, then **Expand sky map** to return
to the full chart without resetting your view or time. On the initial
fullscreen view, system Back returns Home. Pinch or use − and + to zoom up to 64×. Select an object and tap **Zoom to
selected object** to center its marker at maximum zoom. Close-up shapes
are schematic symbols, not the objects’ apparent size or appearance. Reset returns to the default north-facing view. Below-horizon
objects are drawn on a tinted background: these positions are for
exploration, not an indication the objects are currently observable.
Nearby planet names are repositioned when they would overlap. Tap a
marker or its name to select it, or use Search even when a name cannot
fit on the chart. If several markers nearly touch, the selected object’s
**Nearby objects** button lets you switch to another marker without
changing zoom or pan.
Tap **Show on map** to center and zoom once, or **Track object** in its
details to lock it at the center through live time and simulations, even
below the horizon. Zoom still works while tracking; unlock to pan again.
Starting phone compass mode releases a track lock.
Tap the clock icon in full-screen Sky (or the UTC clock in compact Sky)
to open **Time simulation**. Choose a date and time
from 1800 through 2050, rewind or fast-forward at 60×, 600× or 3,600×,
pause, or choose **Live now** to return to the actual time. The existing
compact scrubber still steps in 15-minute increments within ±24 hours.
Sky map times are UTC. The **Sky layers** menu beside the grid toggles
the 88 traditional constellation figures, optional schematic artwork for
six, the measured optical **Milky Way** backdrop from ESA/Gaia/DPAC,
and offline orbit markers. Constellation figures are not IAU boundaries.
The Milky Way layer is tone-mapped to show structure; it is not a forecast
of naked-eye visibility.
**Red night vision** tints the in-app display while on; it does not
change the phone brightness or change exported photos. Disable it in
the map layers menu or Home drawer. It starts off in a fresh session.

The **Offline orbit catalogue** shows which dates are supported for
each object. Select a fresh record to lock the chart to that moving
object; it won't plot a stale position. The bundled ISS and Hubble elements cover three days on each side of
their respective epochs. Paste newer CelesTrak ISS 2LE
lines in the app to extend coverage locally, without connecting to any
service. Older records can be explored by explicitly previewing their
epoch. The bundled Ceres, Vesta, and 2P/Encke trajectories interpolate
dated JPL samples within their stated coverage. In all cases, a plotted
above-horizon position does not establish that the object is illuminated
or visible. See [orbit data and validation](qa/sky_orbits.md).
Object details include type, map coordinates and approximate rise/set
crossings for the next 24 hours, plus distance, magnitude or apparent
angular size when the catalog or ephemeris has that information.
The separate 24-hour planner shows a full altitude graph, the horizon,
dark periods and peak altitude. Its graph and twilight times use the
device time zone, while the legacy rise/set list still uses UTC.
The planner lists when that object is above
the geometric horizon during
[astronomical darkness](https://aa.usno.navy.mil/faq/RST_defs).
This does not account for moonlight or light pollution. Times are UTC even
if you enter a location far from the device's timezone. See the bundled
catalog attribution.

**Tonight** ranks a shortlist of bright stars, deep-sky objects, and planets
in the next continuous astronomical dark window from the map time. It favors
higher targets and reduces the rank when the illuminated Moon is high and
nearby. The guide also gives the Moon phase and illumination and the
astronomical twilight crossings. Windows are approximate 10-minute
samples above 30° altitude. Times
are shown in the device's time zone (not inferred from observer coordinates).
Tap a result to preview and center the chart at its best sampled time.
Bookmarks save the target ID on the device; the Saved targets view shows
saved entries that qualify in the current observing window. No weather,
terrain, or light pollution forecast is implied.

This is an observing aid, not a telescope pointing solution or an exhaustive
catalog. The coordinates are approximate; atmospheric refraction, terrain,
weather, and light pollution are not modeled. Solar System positions use
[Astronomy Engine’s VSOP87B series](https://github.com/cosinekitty/astronomy)
and its Improved Lunar Ephemeris implementation. Solar System coordinates were checked
against sampled [NASA/JPL Horizons](https://ssd.jpl.nasa.gov/horizons/)
predictions; the app calculates the chart offline.

## Stacking

Choose JPEG or PNG exposures of the same sky field, at matching dimensions
and scale, or try the labeled synthetic demo. The stacker detects stars and
estimates translation, rotation, and modest uniform scale changes (within
about 8%) relative to the reference frame before blending. It reports frames it could not align. Average is the default for
combining repeated exposures. Brighten and Darken take the maximum and
minimum channel samples, and Overlay applies a contrast blend in frame order.
**Clean Average** needs at least three aligned frames and ignores a single
clearly brighter sample at a pixel to reduce isolated bright defects. Leave
it off if you want to preserve transient streaks. **Frame details** lists
the reference, the merged exposures, and any rejected files. Save the
result as a real PNG.

Select 2–10 frames, up to 12.5 megapixels each. For memory safety, images
above 6 megapixels are downsampled for processing and output; the result
shows that this happened. Input files are limited to 18 MiB each and 70 MiB
combined. No images are uploaded.

This release does not handle FITS/RAW, lens-distortion correction, large scale changes, mismatched dimensions, or calibration frames. Field rotation within a single exposure
cannot be undone. Keep the original captures for further processing.

For a repeatable desktop load check, compile
`dart compile exe qa/stacking_load_benchmark.dart -o /tmp/celestify-stacking-load`.
Run `/tmp/celestify-stacking-load make /tmp/celestify-load-inputs 10` once
with a new folder, then `/tmp/celestify-stacking-load run /tmp/celestify-load-inputs 10`.
The two steps keep fixture generation out of the timing. It checks that
synthetic 12 MP JPEGs align and stay within the output resolution limit,
and reports desktop process memory and time. It is not a measurement of
phone performance or a worst-case compressed file benchmark. Add `--clean`
to the run command to measure Clean Average with three or more frames.

## Repeat the web smoke check

Build with `flutter build web --no-web-resources-cdn` and serve `build/web`
on localhost. In a separate, disposable Chrome profile with a local remote
debugging port of 9222, run `node qa/web_smoke.mjs` (Node 22+).
It exercises live/paused time, the real catalog search and the planner,
and fails if the app makes non-local requests or throws JavaScript errors.
On a viewport at least 640 pixels tall, set `CELESTIFY_STALL_CATALOG=1` to
hold a catalog request open and test the fallback and retry in Chrome.
For the optional offline picker, alignment, and four-mode PNG download check, first
generate the fixtures from the [Android smoke checklist](qa/android_device_checklist.md),
then run the browser check with `CELESTIFY_STACK_FIXTURES` set to that folder
and a viewport at least 640 pixels high. To cover Clean Average too, generate
the fixtures with `--clean` and set `CELESTIFY_CLEAN_FIXTURES=1`.
This verifies the browser picker,
not Android's picker.

To measure the chart's catalog-coordinate calculation separately, run
`dart compile exe qa/sky_projection_benchmark.dart -o /tmp/sky-benchmark`
then `/tmp/sky-benchmark` from this directory. This uses the bundled
catalogs at maximum chart density and compares the chart's direct projection
with the general coordinate transform. It does not measure rendering,
battery use, or Android device performance.

Search benchmark (with the complete bundled catalogs): run
`dart compile exe qa/sky_search_benchmark.dart -o /tmp/sky-search` then
`/tmp/sky-search`. It checks result order and reports first-query and
repeat-query timings separately. This measures desktop search logic only,
not Android or rendered search latency.

## Android release gates

This is the standalone New Version project, not a drop-in replacement for
the old APK. Web and Flutter tests alone are not Android release evidence.

Start Android builds with `flutter pub get` (or
`flutter pub get --offline --enforce-lockfile` with a populated cache).
`dart pub get` alone does not generate Flutter's native plugin metadata.
For an ARM64-only test APK, use
`flutter build apk --debug --split-per-abi --target-platform android-arm64`.
The result is `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk`.
Use the [real-phone smoke checklist](qa/android_device_checklist.md) for
offline Sky, persistence, rotation, photo picking, and PNG export.
Before handing over a test APK, run
`bash qa/verify_android_test_apk.sh path/to/test.apk`
with the Android SDK and JDK configured. It checks the APK signature and
that every packaged architecture includes the Flutter engine and JNI library,
and that the observer preferences and Android file picker plugins are registered.
This is a packaging check, not a substitute for a phone test.
For a release candidate, use `flutter build appbundle --release` with its
default architecture selection. Some plugins package more architectures than
a narrowed Flutter build, leaving the app engine missing for one or more
advertised devices. Run
`bash qa/verify_android_bundle_abis.sh build/app/outputs/bundle/release/app-release.aab`
to check that each advertised architecture contains the app and plugin libraries.
To exercise [bundletool's device-specific packaging](https://developer.android.com/tools/bundletool),
run `bash qa/verify_android_device_splits.sh path/to/app-release.aab` with
the SDK, JDK and `bundletool` command configured. It creates local QA splits
with a temporary test key, verifies signatures and native-library alignment,
and does not install or upload anything.

- Test install and launch on a low/midrange Android phone and a current
  Android emulator or phone. Repeat offline, across pause/resume and rotation,
  and with large system text and TalkBack. Verify map input, pinch, and search.
- Use real same-field JPEG/PNG exposures from several phones. Test Android's
  document picker and confirm the exported PNG opens from Files and shares.
- Profile map scrolling, rendering and battery usage on device; profile
  peak stacking memory and verify recovery from interruptions.
- Confirm the application ID and release version before distributing. This
  project uses its own application ID and launcher assets.
  Release output is unsigned by default; it is not Play-uploadable. Configure
  a genuine upload key locally before building a signed Android App Bundle.
  Keep the key and credentials out of the repository. Use the debug APK for
  device checks until release signing is configured.
- Verify target API and 16 KB page-size compatibility in the actual bundle,
  add accurate store disclosures and assets, and pass internal testing before
  promoting to production. No Play Store upload is part of this project.

References: [Flutter Android release instructions](https://docs.flutter.dev/deployment/android),
[Google Play target SDK](https://developer.android.com/google/play/requirements/target-sdk),
[Android 16 KB compatibility](https://developer.android.com/guide/practices/page-sizes),
and [Google Play technical quality requirements](https://support.google.com/googleplay/android-developer/answer/17492799).

### Sky object profiles and photo packs

Tap a plotted marker or label to read its object profile. Search can also open
the Orion constellation and Milky Way profiles without assigning either an
artificial point on the map. Coordinates in a profile are a snapshot of the
map time and observer when opened. The optional credited astrophotographs are
reference photos, not live views or calibrated sky-survey tiles.

Private build photos are supplied locally under `assets/sky_photos/`; they
are not in the public repository. An ordinary repository build runs offline
without them and does not show empty photo slots. See
`assets/sky_catalog_attribution.txt` for boundary and catalog sources.
