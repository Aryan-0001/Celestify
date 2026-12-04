#!/usr/bin/env bash
# Checks an already-installed Celestify debug APK on an explicitly chosen device.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || -z "$1" || "$1" == -* ||
      ( $# == 2 && "$2" != --launch ) ]]; then
  echo "Usage: bash qa/android_device_preflight.sh DEVICE_SERIAL [--launch]" >&2
  exit 2
fi

serial="$1"
adb_bin="${ADB:-adb}"
package=com.aryannair.celestify_features
activity="$package/.MainActivity"
command -v "$adb_bin" >/dev/null || { echo 'Android platform-tools (adb) required.' >&2; exit 2; }

device() { "$adb_bin" -s "$serial" "$@"; }
if [[ "$(device get-state)" != device ]]; then
  echo 'Selected device is unavailable or has not authorized ADB.' >&2
  exit 1
fi
if ! paths="$(device shell pm path "$package")" || [[ "$paths" != package:* ]]; then
  echo 'Celestify New Version is not installed on the selected device.' >&2
  exit 1
fi
printf 'Installed package found; Android API %s, primary ABI %s.\n' \
  "$(device shell getprop ro.build.version.sdk | tr -d '\r')" \
  "$(device shell getprop ro.product.cpu.abi | tr -d '\r')"

if [[ $# == 1 ]]; then
  echo 'No app was opened. Add --launch to run the launcher activity check.'
  exit 0
fi

if ! launch="$(device shell am start -W -n "$activity" | tr -d '\r')"; then
  echo 'Android could not start Celestify.' >&2
  exit 1
fi
if ! grep -Fxq 'Status: ok' <<< "$launch" ||
   ! grep -Fq "Activity: $package/" <<< "$launch"; then
  printf 'No confirmed Celestify launch:\n%s\n' "$launch" >&2
  exit 1
fi
# A successful activity start alone can miss an immediate process exit.
sleep 2
if ! pid="$(device shell pidof "$package" | tr -d '\r')" ||
   [[ ! "$pid" =~ ^[0-9]+([[:space:]][0-9]+)*$ ]]; then
  echo 'Celestify process was not running two seconds after launch.' >&2
  exit 1
fi
echo 'Launcher returned OK and the app process was running after two seconds.'
echo 'On screen, still verify Sky, offline use, rotation, saved coordinates, and photo picking.'
