#!/usr/bin/env bash
# Exercises the preflight command's behavior without accessing any phone.
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export ADB="$tmp/adb" ADB_CALLS="$tmp/calls"
cat > "$ADB" <<'ADB_MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$ADB_CALLS"
[[ "$1" == '-s' && "$2" == 'qa-device' ]] || exit 2
shift 2
case "$*" in
  'get-state')
    [[ "${SCENARIO:-pass}" != unauthorized ]] || exit 1
    echo device ;;
  'shell pm path com.aryannair.celestify_features')
    [[ "${SCENARIO:-pass}" != not_installed ]] || exit 1
    echo package:/data/app/base.apk ;;
  'shell getprop ro.build.version.sdk') echo 36 ;;
  'shell getprop ro.product.cpu.abi') echo arm64-v8a ;;
  'shell am start -W -n com.aryannair.celestify_features/.MainActivity')
    case "${SCENARIO:-pass}" in
      launch_error) printf 'Error: Activity class does not exist\n' ;;
      wrong_activity) printf 'Status: ok\nActivity: com.example.other/.Main\n' ;;
      *) printf 'Status: ok\r\nActivity: com.aryannair.celestify_features/.MainActivity\r\n' ;;
    esac ;;
  'shell pidof com.aryannair.celestify_features')
    [[ "${SCENARIO:-pass}" != process_exited ]] || exit 1
    printf '1234\r\n' ;;
  *) echo 'Unexpected ADB command' >&2; exit 2 ;;
esac
ADB_MOCK
chmod +x "$ADB"

run() { bash "$root/android_device_preflight.sh" qa-device "$@"; }
failure() {
  local scenario="$1" text="$2"; shift 2
  if SCENARIO="$scenario" run "$@" > "$tmp/output" 2>&1; then
    echo "Expected failure for $scenario" >&2; exit 1
  fi
  grep -Fq "$text" "$tmp/output"
}

if bash "$root/android_device_preflight.sh" > "$tmp/output" 2>&1; then
  echo 'Expected an explicit device argument' >&2; exit 1
fi
grep -Fq 'Usage:' "$tmp/output"
run > "$tmp/output"
grep -Fq 'No app was opened' "$tmp/output"
if grep -Fq 'am start' "$ADB_CALLS"; then
  echo 'Read-only preflight unexpectedly started the app' >&2; exit 1
fi
failure unauthorized 'unavailable or has not authorized'
failure not_installed 'not installed'
failure launch_error 'No confirmed Celestify launch' --launch
failure wrong_activity 'No confirmed Celestify launch' --launch
failure process_exited 'was not running' --launch
run --launch > "$tmp/output"
grep -Fq 'was running after two seconds' "$tmp/output"
echo 'All eight preflight cases passed against a fake ADB. No phone was used.'
