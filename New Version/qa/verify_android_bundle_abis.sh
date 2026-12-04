#!/usr/bin/env bash
# Check library completeness in every ABI the Android bundle advertises.
# This does not validate signing, installation, or Play Store eligibility.
set -euo pipefail

if [[ $# != 1 || ! -f "$1" ]]; then
  echo "Usage: bash qa/verify_android_bundle_abis.sh path/to/app-release.aab" >&2
  exit 2
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
unzip -tq "$1"
unzip -Z1 "$1" > "$tmp"
abis="$(awk -F/ '$1=="base" && $2=="lib" && NF==4 && $4 ~ /\.so$/ {print $3}' "$tmp" | sort -u)"
if [[ -z "$abis" ]]; then
  echo "Android App Bundle has no native libraries in the base module." >&2
  exit 1
fi

failed=0
while IFS= read -r abi; do
  for library in libapp.so libflutter.so libdartjni.so libdatastore_shared_counter.so; do
    if ! grep -Fxq "base/lib/$abi/$library" "$tmp"; then
      echo "Bundle advertises $abi but is missing $library for it." >&2
      failed=1
    fi
  done
done <<< "$abis"
if [[ "$failed" != 0 ]]; then
  echo "Use Flutter's default app bundle architecture selection and recheck." >&2
  exit 1
fi
printf 'Bundle native libraries verified for: %s\n' "$(tr '\n' ' ' <<< "$abis")"
