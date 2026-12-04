#!/usr/bin/env bash
# Test how a bundle splits for representative Android device configurations.
# A throwaway key signs local splits; this never signs or uploads the bundle.
set -euo pipefail

if [[ $# != 1 || ! -f "$1" ]]; then
  echo 'Usage: bash qa/verify_android_device_splits.sh path/to/app-release.aab' >&2
  exit 2
fi
bundle="$1"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
bundletool="${BUNDLETOOL:-bundletool}"
build_tools="${ANDROID_BUILD_TOOLS:-$sdk/build-tools/36.0.0}"
keytool="${JAVA_HOME:+$JAVA_HOME/bin/}keytool"
if [[ -z "$sdk" || ! -d "$sdk" ]]; then
  echo 'Set ANDROID_HOME to your Android SDK directory.' >&2
  exit 2
fi
for tool in "$bundletool" "$keytool" "$build_tools/aapt2" \
            "$build_tools/zipalign" "$build_tools/apksigner"; do
  if ! command -v "$tool" >/dev/null; then
    echo "Missing tool: $tool" >&2
    exit 2
  fi
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
"$bundletool" validate --bundle="$bundle" > "$tmp/validation.txt"
"$keytool" -genkeypair -keystore "$tmp/qa.p12" -storetype PKCS12 \
  -storepass local-test-only -keypass local-test-only -alias celestify-qa \
  -keyalg RSA -keysize 2048 -validity 2 -dname 'CN=Celestify transient QA' \
  > "$tmp/keytool.txt" 2>&1

for spec in arm64-v8a:36 armeabi-v7a:24 x86_64:36; do
  abi="${spec%%:*}"
  api="${spec##*:}"
  printf '{"supportedAbis":["%s"],"supportedLocales":["en"],"screenDensity":420,"sdkVersion":%s}\n' \
    "$abi" "$api" > "$tmp/spec.json"
  "$bundletool" build-apks --bundle="$bundle" --device-spec="$tmp/spec.json" \
    --output="$tmp/$abi.apks" --aapt2="$build_tools/aapt2" --ks="$tmp/qa.p12" \
    --ks-pass=pass:local-test-only --ks-key-alias=celestify-qa \
    --key-pass=pass:local-test-only
  mkdir "$tmp/$abi"
  unzip -q "$tmp/$abi.apks" 'splits/*.apk' -d "$tmp/$abi"

  native_splits=0
  while IFS= read -r -d '' apk; do
    "$build_tools/apksigner" verify "$apk"
    unzip -Z1 "$apk" > "$tmp/entries"
    if grep -q '^lib/' "$tmp/entries"; then
      for library in libapp.so libflutter.so libdartjni.so libdatastore_shared_counter.so; do
        if ! grep -Fxq "lib/$abi/$library" "$tmp/entries"; then
          echo "Missing $library in the $abi configuration APK." >&2
          exit 1
        fi
      done
      "$build_tools/zipalign" -c -P 16 4 "$apk"
      native_splits=$((native_splits + 1))
    fi
  done < <(find "$tmp/$abi" -name '*.apk' -type f -print0)
  if [[ "$native_splits" != 1 ]]; then
    echo "Expected one native configuration APK for $abi." >&2
    exit 1
  fi
  echo "Generated split verified for $abi (Android API $api)."
done

echo 'Generated packages only. Installation and runtime behavior were not tested.'
