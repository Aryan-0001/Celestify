# Celestify Android smoke check

Use a verified New Version debug APK. Record the source commit, Android
version, phone model, and the first step that fails. Avoid sharing precise
observer coordinates, personal photographs, or general device logs.

1. **Launch:** Install the test APK and open it from the launcher. Expect
   separate Sky and Stacking tiles. If installing over an older test copy
   fails, don't uninstall it just to proceed if you want to retain its data.
2. **Offline Sky:** Turn on airplane mode and ensure Wi-Fi is off. Open
   Sky and search for Polaris using the default New Delhi coordinates.
   Expect **Above geometric horizon · Live map** in the result. Select it,
   tap **Show on map**, and open the 24-hour planner. Rotate while zoomed and
   check that the same part of the sky stays in view. Pause, return to live
   time, and check that the clock advances after leaving and returning.
3. **Saved observer:** Enter non-personal test coordinates such as
   `-33.87, 151.21`, apply, close the app and reopen it. Confirm Sky kept
   them while still offline. Pause the map and search for Polaris again.
   Expect **Below geometric horizon · Paused map**. Confirm the 24-hour
   planner still opens and **Show on map** is absent. Resume live time and
   reset to New Delhi if desired.
4. **Native picker and export:** Use the Android file picker in Stacking to
   select the two matching synthetic PNGs described below, or matching
   JPEG/PNG sky frames you already have. Use **Average**, check that two
   frames were used, save the output, and reopen the resulting PNG in Files.
   Restore your original connectivity settings when you're done.

Generate non-personal fixtures on a computer with Flutter:

```sh
flutter pub get
dart run qa/make_android_test_frames.dart /tmp/celestify-test-frames
```

Use a new output directory. The fixture generator checks that the two frames
align and stack before writing. Copy the PNGs to a folder on the phone you can
open from the picker; do not use the in-app demo for this picker check.

Optional [ADB launch preflight](https://developer.android.com/tools/adb) for a
test phone you have authorized for debugging:

```sh
adb devices
bash qa/android_device_preflight.sh DEVICE_SERIAL
bash qa/android_device_preflight.sh DEVICE_SERIAL --launch
```

The first call just checks that the selected phone has the app. The second
starts Celestify and checks that its process stays up for two seconds. Neither
installs, deletes data, changes settings, or proves the Flutter UI works.
Perform the on-screen steps even if the launch preflight passes.

### Device location and compass

- Open Sky with app location permission revoked. Opening Sky must not prompt.
  Open the location dialog, choose **Use my location**, deny access, then enter
  valid manual coordinates and apply. Repeat with approximate and precise
  permissions; a fix must wait for **Apply location** before saving.
- Try with system Location off. Verify a clear fallback and manual entry.
- Outdoors, with a known observer location, compare the compass crosshair to a
  known direction and altitude. Rotate the display at the same physical aim:
  aim stays centered and roll follows the screen. Aim north, through the
  northeast, across north again, directly upward, straight downward, and back
  above the horizon. The view must keep moving in every case; the crosshair
  and view-altitude readout should stay active, with ground tinted when
  below the horizon. Try near metal and verify the low-accuracy notice when
  Android reports it.
- Toggle the compass off, then confirm manual gestures work again. Background
  and resume the app in compass mode. Repeat on a device without a suitable
  rotation sensor if available.

### Manual full-sphere map

- With compass mode off, reset to 1×. The horizon should run straight through
  the center. Start a horizontal drag away from center; the horizon should not
  tilt or change height. Drag vertically and diagonally to look below it and
  back above. Near straight up or down, the horizon should leave the view and
  return without flipping as you reverse the drag. A drag that starts inside
  the map must not scroll the page.
- Scroll from outside the map, pinch in and out, and rotate the screen. The
  camera orientation stays put on layout changes. Search a below-horizon
  object and tap **Show on map**; it should center but stay marked below
  the horizon in its details.
- Try long continuous drags with star magnitude 6.5 and deep-sky markers on.
  Watch for jumps at north, overhead, and straight down, and for dropped
  frames on a midrange device. Report model/Android version and worst case.
