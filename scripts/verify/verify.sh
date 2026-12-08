#!/usr/bin/env bash
# Generate, test, and capture the DuoReader library and comic reader on the iPhone Duo simulator.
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

current_step=hinge
# shellcheck source=pins.sh
. "$ROOT/scripts/verify/pins.sh"
install_hinge
command -v hinge
pass hinge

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

current_step=boot
python3 - "$UDID" "$BOOTED_BY_US" <<'PY'
import subprocess
import sys

udid = sys.argv[1]
booted_by_us = sys.argv[2] == "1"

def boot(status_timeout):
    global booted_by_us
    if booted_by_us:
        try:
            subprocess.run(["xcrun", "simctl", "boot", udid], check=True, timeout=120)
        except subprocess.TimeoutExpired:
            print("simctl boot did not return within 120 seconds", file=sys.stderr)
            return False
    try:
        subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True, timeout=status_timeout)
    except subprocess.TimeoutExpired:
        print(f"simulator did not finish booting within {status_timeout} seconds", file=sys.stderr)
        return False
    return True

if not boot(240):
    print("retrying simulator boot", file=sys.stderr)
    subprocess.run(["xcrun", "simctl", "shutdown", udid], check=False, timeout=60)
    booted_by_us = True
    if not boot(240):
        sys.exit(1)
PY
pass "boot $DEVICE_NAME ($UDID)"

prove_reader_pages() {
  current_step=reader-pages
  xcodebuild test-without-building \
    -project "$ROOT/DuoReader.xcodeproj" \
    -scheme DuoReader \
    -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath "$ROOT/artifacts/DerivedData" \
    -only-testing:DuoReaderUITests/ReaderScreenTests \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY= \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    DEVELOPMENT_TEAM=
  pass "reader page labels on the active display"
}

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
  DEVELOPMENT_TEAM= \
  2>&1 | tee "$EVIDENCE/xcodebuild.log"
container=$(xcrun simctl get_app_container "$UDID" com.ryantss.duoreader data 2>/dev/null || true)
if [ -n "$container" ] && [ -f "$container/Documents/large-file.txt" ]; then
  cp "$container/Documents/large-file.txt" "$EVIDENCE/large-file.txt"
fi
if ! grep -q LARGE_FILE "$EVIDENCE/large-file.txt" 2>/dev/null; then
  found=$(find "$HOME/Library/Developer/CoreSimulator/Devices/$UDID" -name large-file.txt -print -quit 2>/dev/null || true)
  if [ -n "$found" ]; then
    cp "$found" "$EVIDENCE/large-file.txt"
  fi
fi
if ! grep -q LARGE_FILE "$EVIDENCE/large-file.txt" 2>/dev/null; then
  grep LARGE_FILE "$EVIDENCE/xcodebuild.log" > "$EVIDENCE/large-file.txt" || true
fi
grep -q LARGE_FILE "$EVIDENCE/large-file.txt"
pass test

APP=$(find "$ROOT/artifacts/DerivedData/Build/Products" -type d -name 'DuoReader.app' -print -quit)
if [ -z "${APP:-}" ]; then
  echo "DuoReader.app was not produced" >&2
  exit 1
fi

# Xcode 27.1 simctl has no orientation command, and devicectl's orientation
# set does not rotate iPhone Duo. hinge sends the Device Hub orientation event.
# The active display switches 1-2.5s after the hinge angle changes.
read_posture() {
  hinge -d "$UDID" posture --json | python3 -c '
import json, sys
raw = sys.stdin.read()
start = raw.find("{")
data = json.loads(raw[start:] if start >= 0 else raw)
name = data.get("activeDisplay") or ""
if not name:
    names = [item.get("name") for item in data.get("displays") or [] if item.get("active") and item.get("name")]
    name = names[0] if names else ""
angle = data.get("angle")
print("{0}\t{1}".format(name, "" if angle is None else angle))
'
}

require_display() {
  expected="$1"
  posture=$(read_posture)
  SIM_DISPLAY=$(printf '%s' "$posture" | cut -f1)
  SIM_ANGLE=$(printf '%s' "$posture" | cut -f2)
  printf 'simulator_display=%s angle=%s expected=%s\n' "$SIM_DISPLAY" "$SIM_ANGLE" "$expected" | tee -a "$SUMMARY"
  if [ "$SIM_DISPLAY" != "$expected" ]; then
    echo "hinge posture did not put the UI on ${expected}; refusing to capture another display" >&2
    hinge -d "$UDID" posture >&2 || true
    exit 1
  fi
}

# Cover landscape only. The inner display measures its own framebuffer instead.
shoot_matching() {
  destination="$1"
  kind="$2"
  size="$3"
  shift 3
  previous=""
  for orient in "$@"; do
    if [ -n "$previous" ]; then
      echo "${previous} did not match ${size}; trying ${orient}"
    fi
    previous=$orient
    hinge -d "$UDID" orient "$orient"
    sleep 2
    xcrun simctl io "$IO_TARGET" screenshot --display="$SIM_DISPLAY" "$destination"
    if python3 "$ROOT/scripts/verify/check_capture.py" "$kind" "$destination" "$size"; then
      printf 'orientation=%s size=%s\n' "$orient" "$size" | tee -a "$SUMMARY"
      return 0
    fi
  done
  return 1
}

# hinge posture --json -> orientation, display, rotation, native size, screenshot size.
measure_posture() {
  hinge -d "$UDID" posture --json > "$EVIDENCE/posture.json"
  python3 "$ROOT/scripts/verify/measure_display.py" "$EVIDENCE/posture.json"
}

# Force a device orientation and wait until two reads agree on it, on LCD-1,
# and on the derived screenshot size. Prints that size.
wait_settled() {
  wanted="$1"
  hinge -d "$UDID" orient "$wanted"
  previous=""
  attempt=0
  while [ "$attempt" -lt 12 ]; do
    attempt=$((attempt + 1))
    line=$(measure_posture)
    orientation=$(printf '%s' "$line" | cut -f1)
    display=$(printf '%s' "$line" | cut -f2)
    rotation=$(printf '%s' "$line" | cut -f3)
    native=$(printf '%s' "$line" | cut -f4)
    shot=$(printf '%s' "$line" | cut -f5)
    printf 'posture orientation=%s display=%s rotation=%s native=%s screenshot=%s\n' \
      "$orientation" "$display" "$rotation" "$native" "$shot" | tee -a "$SUMMARY" >&2
    if [ "$orientation" = "$wanted" ] && [ "$display" = "LCD-1" ] && [ -n "$shot" ] && [ "$shot" = "$previous" ]; then
      printf '%s\n' "$shot"
      return 0
    fi
    previous=$shot
    sleep 1
  done
  echo "inner display did not settle at ${wanted}" >&2
  cat "$EVIDENCE/posture.json" >&2 || true
  return 1
}

booted_count=$(xcrun simctl list devices | grep -c '(Booted)' || true)
if [ "${booted_count:-0}" -eq 1 ]; then
  IO_TARGET=booted
else
  printf 'simctl booted is ambiguous (%s devices); using udid %s\n' "$booted_count" "$UDID"
  IO_TARGET=$UDID
fi

current_step=cover-portrait
hinge -d "$UDID" close
sleep 3
hinge -d "$UDID" orient portrait
sleep 2
xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader
sleep 2
require_display LCD
PORTRAIT="$EVIDENCE/library-portrait.png"
xcrun simctl io "$IO_TARGET" screenshot --display="$SIM_DISPLAY" "$PORTRAIT"
python3 "$ROOT/scripts/verify/check_capture.py" png-portrait "$PORTRAIT" 1398x2034
pass "screenshot cover portrait"
pass launch

current_step=video
VIDEO="$EVIDENCE/library-rotate.mp4"
rm -f "$VIDEO"
xcrun simctl io "$IO_TARGET" recordVideo --display="$SIM_DISPLAY" --force "$VIDEO" &
VIDEO_PID=$!
sleep 1

current_step=cover-landscape
LANDSCAPE="$EVIDENCE/library-landscape.png"
shoot_matching "$LANDSCAPE" png-landscape 2034x1398 landscape-left landscape-right
pass "screenshot cover landscape"

kill -INT "$VIDEO_PID" || true
wait "$VIDEO_PID" || true

current_step=video
python3 "$ROOT/scripts/verify/check_capture.py" mp4 "$VIDEO"
pass video

# Unfold onto the inner display. Do not reuse the cover screenshot if this does not happen.
# The default confirmation window is 2s. On this simulator the angle often needs longer.
current_step=unfold
if ! hinge -d "$UDID" -t 8 open >"$EVIDENCE/hinge-open.txt" 2>&1; then
  echo "hinge open did not confirm 180 degrees within 8s; retrying once" | tee -a "$SUMMARY"
  cat "$EVIDENCE/hinge-open.txt" | tee -a "$SUMMARY"
  sleep 2
  if ! hinge -d "$UDID" -t 8 open >"$EVIDENCE/hinge-open.txt" 2>&1; then
    echo "unfold failed; the inner display was not captured" | tee -a "$SUMMARY"
    cat "$EVIDENCE/hinge-open.txt" | tee -a "$SUMMARY"
    hinge -d "$UDID" posture | tee -a "$SUMMARY" || true
    exit 1
  fi
fi
cat "$EVIDENCE/hinge-open.txt"
sleep 3
require_display LCD-1

# Portrait first, and do not shoot until hinge's own readback stays on portrait.
# On run 47953228246, `hinge orient portrait` had already returned (it exits
# non-zero unless devicectl reads that orientation back) and simctl still wrote
# 2853x2007. That is the inner framebuffer, not the cover left in landscape:
# the cover landscape file is 2034x1398. The size checked below is derived from
# this run's posture (native size swapped when rotation is 90 or 270), not from
# the physical 1878x2670 panel.
current_step=inner-portrait
INNER_PORTRAIT_SIZE=$(wait_settled portrait)
xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader
sleep 2
INNER_PORTRAIT="$EVIDENCE/library-inner-portrait.png"
xcrun simctl io "$IO_TARGET" screenshot --display=LCD-1 "$INNER_PORTRAIT"
python3 "$ROOT/scripts/verify/check_capture.py" png "$INNER_PORTRAIT" "$INNER_PORTRAIT_SIZE"
pass "screenshot inner portrait"

current_step=inner-landscape
INNER_LANDSCAPE="$EVIDENCE/library-inner-landscape.png"
INNER_LANDSCAPE_SIZE=""
for orient in landscape-left landscape-right; do
  if ! candidate=$(wait_settled "$orient"); then
    echo "${orient} did not settle" | tee -a "$SUMMARY"
    continue
  fi
  if [ "$candidate" = "$INNER_PORTRAIT_SIZE" ]; then
    echo "${orient} left the inner framebuffer at ${candidate}" | tee -a "$SUMMARY"
    continue
  fi
  xcrun simctl io "$IO_TARGET" screenshot --display=LCD-1 "$INNER_LANDSCAPE"
  python3 "$ROOT/scripts/verify/check_capture.py" png "$INNER_LANDSCAPE" "$candidate"
  INNER_LANDSCAPE_SIZE=$candidate
  break
done
if [ -z "$INNER_LANDSCAPE_SIZE" ]; then
  echo "landscape orientation did not change the inner framebuffer from ${INNER_PORTRAIT_SIZE}" | tee -a "$SUMMARY"
  exit 1
fi
pass "screenshot inner landscape"

current_step=reader-inner
for fmt in cbz cbr cb7 cbt folder pdf epub; do
  xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader --fixture "$fmt"
  sleep 2
  shot="$EVIDENCE/reader-${fmt}-inner.png"
  xcrun simctl io "$IO_TARGET" screenshot --display=LCD-1 "$shot"
  python3 "$ROOT/scripts/verify/check_capture.py" png "$shot" "$INNER_LANDSCAPE_SIZE"
  pass "screenshot reader ${fmt} inner"
done
prove_reader_pages

current_step=reader-video
READER_VIDEO="$EVIDENCE/reader-paging.mp4"
rm -f "$READER_VIDEO"
xcrun simctl io "$IO_TARGET" recordVideo --display=LCD-1 --force "$READER_VIDEO" &
READER_VIDEO_PID=$!
sleep 1
xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader --fixture cbz --demo-pages
sleep 4
kill -INT "$READER_VIDEO_PID" || true
wait "$READER_VIDEO_PID" || true
python3 "$ROOT/scripts/verify/check_capture.py" mp4 "$READER_VIDEO"
pass "video reader paging"

current_step=reader-cover
hinge -d "$UDID" close
sleep 3
hinge -d "$UDID" orient portrait
sleep 2
require_display LCD
for fmt in cbz cbr cb7 cbt folder pdf epub; do
  xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader --fixture "$fmt"
  sleep 2
  shot="$EVIDENCE/reader-${fmt}-cover.png"
  xcrun simctl io "$IO_TARGET" screenshot --display=LCD "$shot"
  python3 "$ROOT/scripts/verify/check_capture.py" png-portrait "$shot" 1398x2034
  pass "screenshot reader ${fmt} cover"
done
prove_reader_pages

printf 'device=%s\nruntime=%s\nudid=%s\ncover_display=LCD\ninner_display=LCD-1\ninner_portrait=%s\ninner_landscape=%s\n' \
  "$DEVICE_NAME" "$RUNTIME" "$UDID" "$INNER_PORTRAIT_SIZE" "$INNER_LANDSCAPE_SIZE" > "$EVIDENCE/device.txt"
current_step=done
pass verify
