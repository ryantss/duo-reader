#!/usr/bin/env bash
# Generate, test, and capture the DuoReader library screen on the iPhone Duo simulator.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
# shellcheck source=env.sh
. "$ROOT/scripts/verify/env.sh"

EVIDENCE="$ROOT/artifacts/verify"
SUMMARY="$EVIDENCE/summary.txt"
SESSION="$EVIDENCE/session.env"
LOCK="$EVIDENCE/lock"
mkdir -p "$EVIDENCE"

current_step=start

on_exit() {
  status=$?
  if [ "$status" -ne 0 ]; then
    printf 'FAIL %s\n' "$current_step" | tee -a "$SUMMARY"
  fi
  if [ -f "$LOCK" ] && [ "$(cat "$LOCK" 2>/dev/null || true)" = "$$" ]; then
    rm -f "$LOCK"
  fi
  "$ROOT/scripts/verify/cleanup.sh" || true
  exit "$status"
}

if [ -f "$LOCK" ]; then
  old=$(cat "$LOCK")
  if kill -0 "$old" 2>/dev/null; then
    printf 'FAIL lock: verification pid %s is still running\n' "$old"
    exit 1
  fi
fi

printf '%s\n' "$$" > "$LOCK"
: > "$SUMMARY"
trap on_exit EXIT

pass() {
  printf 'PASS %s\n' "$1" | tee -a "$SUMMARY"
}

current_step=doctor
"$ROOT/scripts/verify/doctor.sh"
pass doctor

current_step=generate
xcodegen generate --spec "$ROOT/project.yml"
test -d "$ROOT/DuoReader.xcodeproj"
pass generate

current_step=simulator
choice=$(python3 "$ROOT/scripts/verify/find_duo.py")
UDID=$(printf '%s\n' "$choice" | cut -f1)
DEVICE_NAME=$(printf '%s\n' "$choice" | cut -f2)
RUNTIME=$(printf '%s\n' "$choice" | cut -f3)
STATE=$(printf '%s\n' "$choice" | cut -f4)
{
  printf 'simulator_device=%s\n' "$DEVICE_NAME"
  printf 'simulator_runtime=%s\n' "$RUNTIME"
  printf 'simulator_udid=%s\n' "$UDID"
  printf 'simulator_state=%s\n' "$STATE"
} | tee -a "$SUMMARY"

BOOTED_BY_US=0
if [ "$STATE" != "Booted" ]; then
  BOOTED_BY_US=1
fi
cat > "$SESSION" <<EOF
BOOTED_BY_US=$BOOTED_BY_US
UDID=$UDID
DEVICE_NAME='$DEVICE_NAME'
RUNTIME='$RUNTIME'
EOF

if [ "$BOOTED_BY_US" = "1" ]; then
  xcrun simctl boot "$UDID"
fi

current_step=boot
python3 - "$UDID" <<'PY'
import subprocess
import sys

udid = sys.argv[1]
try:
    subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True, timeout=180)
except subprocess.TimeoutExpired:
    print("simulator did not finish booting within 180 seconds", file=sys.stderr)
    sys.exit(1)
PY
pass "boot $DEVICE_NAME ($UDID)"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  printf -- '- Simulator: %s, runtime %s, udid %s\n' "$DEVICE_NAME" "$RUNTIME" "$UDID" >> "$GITHUB_STEP_SUMMARY"
fi

current_step=test
rm -rf "$ROOT/artifacts/DuoReader.xcresult"
xcodebuild test \
  -project "$ROOT/DuoReader.xcodeproj" \
  -scheme DuoReader \
  -destination "platform=iOS Simulator,id=$UDID" \
  -derivedDataPath "$ROOT/artifacts/DerivedData" \
  -resultBundlePath "$ROOT/artifacts/DuoReader.xcresult" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY= \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  DEVELOPMENT_TEAM=
pass test

APP=$(find "$ROOT/artifacts/DerivedData/Build/Products" -type d -name 'DuoReader.app' -print -quit)
if [ -z "${APP:-}" ]; then
  echo "DuoReader.app was not produced" >&2
  exit 1
fi

current_step=orientation-portrait
xcrun simctl ui "$UDID" orientation portrait

current_step=launch
xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader
sleep 2
pass launch

booted_count=$(xcrun simctl list devices | grep -c '(Booted)' || true)
if [ "${booted_count:-0}" -eq 1 ]; then
  IO_TARGET=booted
else
  printf 'simctl booted is ambiguous (%s devices); using udid %s\n' "$booted_count" "$UDID"
  IO_TARGET=$UDID
fi

current_step=screenshot-portrait
PORTRAIT="$EVIDENCE/library-portrait.png"
xcrun simctl io "$IO_TARGET" screenshot "$PORTRAIT"
python3 "$ROOT/scripts/verify/check_capture.py" png-portrait "$PORTRAIT"
pass "screenshot portrait"

current_step=video
VIDEO="$EVIDENCE/library-rotate.mp4"
rm -f "$VIDEO"
xcrun simctl io "$IO_TARGET" recordVideo --force "$VIDEO" &
VIDEO_PID=$!
sleep 1

current_step=orientation-landscape
xcrun simctl ui "$UDID" orientation landscapeLeft
sleep 2

current_step=screenshot-landscape
LANDSCAPE="$EVIDENCE/library-landscape.png"
xcrun simctl io "$IO_TARGET" screenshot "$LANDSCAPE"
python3 "$ROOT/scripts/verify/check_capture.py" png-landscape "$LANDSCAPE"
pass "screenshot landscape"

kill -INT "$VIDEO_PID" || true
wait "$VIDEO_PID" || true

current_step=video
python3 "$ROOT/scripts/verify/check_capture.py" mp4 "$VIDEO"
pass video

printf 'device=%s\nruntime=%s\nudid=%s\n' "$DEVICE_NAME" "$RUNTIME" "$UDID" > "$EVIDENCE/device.txt"
current_step=done
pass verify
