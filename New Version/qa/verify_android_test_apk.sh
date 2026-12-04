#!/usr/bin/env bash
# Check the exact APK being handed to a tester, not just Gradle's exit code.
set -euo pipefail

if [[ $# != 1 || ! -f "$1" ]]; then
  echo "Usage: bash qa/verify_android_test_apk.sh path/to/app-debug.apk" >&2
  exit 2
fi

apk="$1"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$sdk" || ! -d "$sdk" ]]; then
  echo "Set ANDROID_HOME to your Android SDK directory." >&2
  exit 2
fi
analyzer="${APKANALYZER:-$sdk/cmdline-tools/latest/bin/apkanalyzer}"
signer="${APKSIGNER:-$sdk/build-tools/36.0.0/apksigner}"
for tool in "$analyzer" "$signer"; do
  if [[ ! -x "$tool" ]]; then
    echo "Missing Android SDK tool: $tool" >&2
    exit 2
  fi
done

unzip -tq "$apk"
"$signer" verify "$apk"
if [[ "$("$analyzer" manifest debuggable "$apk")" != "true" ]]; then
  echo "Expected a debug test APK, not a release artifact." >&2
  exit 1
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unzip -Z1 "$apk" > "$tmp/entries.txt"
abis="$(awk -F/ '$1=="lib" && NF==3 && $3 ~ /\.so$/ {print $2}' "$tmp/entries.txt" | sort -u)"
if [[ -z "$abis" ]]; then
  echo "APK has no packaged native libraries." >&2
  exit 1
fi
while IFS= read -r abi; do
  for library in libflutter.so libdartjni.so; do
    if ! grep -Fxq "lib/$abi/$library" "$tmp/entries.txt"; then
      echo "APK advertises $abi but is missing $library for it." >&2
      echo "Use --split-per-abi for a single-architecture test APK." >&2
      exit 1
    fi
  done
done <<< "$abis"
"$analyzer" dex packages --defined-only "$apk" > "$tmp/classes.txt"
plugins=(
  io.flutter.plugins.GeneratedPluginRegistrant
  io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin
  com.mr.flutter.plugin.filepicker.FilePickerPlugin
  com.github.dart_lang.jni.JniPlugin
)
for plugin in "${plugins[@]}"; do
  if ! grep -Fq "$plugin" "$tmp/classes.txt"; then
    echo "APK is missing $plugin. Rebuild after flutter pub get." >&2
    exit 1
  fi
done
"$analyzer" dex code --class "${plugins[0]}" "$apk" > "$tmp/registrant.txt"
for plugin in "${plugins[@]:1}"; do
  descriptor="${plugin//./\/}"
  if ! grep -Fq "$descriptor" "$tmp/registrant.txt"; then
    echo "APK does not register $plugin. Rebuild after flutter pub get." >&2
    exit 1
  fi
done
echo "APK signature and native plugin registration verified. Device behavior is not tested."
