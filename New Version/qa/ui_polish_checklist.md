# Visual release checks

Check these on small phones, landscape, and at enlarged system text size.
Do not change observer data or photography settings just to run a visual test.

- Home: icon, title, and explanatory text render without clipping. Both
  tool cards remain reachable by touch and in keyboard/screen-reader order.
- Sky: the live/preview time and location are easy to distinguish. On wide
  displays at standard text size the time and zoom controls share a row;
  on smaller displays or with enlarged text they wrap. Verify search,
  time controls, zoom, and the compass remain available in their existing
  states. The chart frame must not intercept a drag.
- Sky chart: the horizon, symbol colors, default names, and label tap targets
  should match the previous version. Check selected objects, the planner,
  and the observer dialog with the system keyboard shown.
- Stacking: image picker, demo, blend choices, processing/error state, PNG
  action, and output preview remain in their previous order. Check that a
  long filename ellipsizes and that blend choices wrap without clipping.
- Android: the launcher should show **Celestify**, not the Flutter template
  name. Verify adaptive icon masks and the splash in both system light and
  dark mode. This is a device check, not implied by a valid APK signature.

The icon source is `web/icons/celestify-mark.svg`. Android uses the matching
vector in `android/app/src/main/res/drawable/celestify_mark.xml`, plus density
PNGs for older launchers. No package identifier or permissions changed.
