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

## Sky

Set the observer latitude and longitude, then explore the current sky. Search
for an object to see its coordinates even when it is below the horizon. The
map updates once a second using the device clock. The star and Solar System
calculations do not require your location to be shared with an external app.
The bundled catalogs include 8,920 stars and 12,099 deep-sky objects.
The Sun, Moon, and all seven other major planets are calculated separately.
You can zoom, change the observer coordinates, and preview up to 24 hours
before or after the current time. See the bundled catalog attribution.

This is an observing aid, not a telescope pointing solution or an exhaustive
catalog. The coordinates are approximate; atmospheric refraction, terrain,
weather, and light pollution are not modeled. Solar System positions use
[JPL's approximate planetary elements](https://ssd.jpl.nasa.gov/planets/approx_pos.html)
and an approximate lunar model, not a live data feed.

## Stacking

Choose JPEG or PNG exposures of the same sky field, at matching dimensions
and scale, or try the labeled synthetic demo. The stacker detects stars and
estimates translation and rotation relative to the reference frame before
blending. It reports frames it could not align. Average is the default for
combining repeated exposures. Brighten and Darken take the maximum and
minimum channel samples, and Overlay applies a contrast blend in frame order.
Save the result as a real PNG.

Select 2–10 frames, up to 12.5 megapixels each. For memory safety, images
above 6 megapixels are downsampled for processing and output; the result
shows that this happened. Input files are limited to 18 MiB each and 70 MiB
combined. No images are uploaded.

This release does not handle FITS/RAW, lens-distortion correction, changing
image scale, or calibration frames. Field rotation within a single exposure
cannot be undone. Keep the original captures for further processing.
