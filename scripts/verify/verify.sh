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
if booted_by_us:
    try:
        subprocess.run(["xcrun", "simctl", "boot", udid], check=True, timeout=90)
    except subprocess.TimeoutExpired:
        print("simctl boot did not return within 90 seconds", file=sys.stderr)
        sys.exit(1)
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

# Try device orientations until the screenshot matches. hinge confirm means the
# device orientation changed; the inner panel is mounted sideways, so device
# portrait is a landscape inner image.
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
xcrun simctl launch --terminate-running-process "$UDID" com.ryantss.duoreader
sleep 2
require_display LCD-1
# The physical inner panel is 1878x2670. This simulator does not screenshot that.
# devicectl reports LCD-1 native size 2007x2853 at scale 3. simctl writes the
# rotated framebuffer: 2853x2007 while the device orientation is portrait (the
# interface is landscape, which is how the inner display opens) and 2007x2853
# while the device orientation is landscape (the interface is portrait).
printf 'inner_framebuffer=2853x2007 device-portrait (landscape interface); 2007x2853 device-landscape (portrait interface); physical panel 1878x2670 is not the simctl size\n' | tee -a "$SUMMARY"

current_step=inner-landscape
INNER_LANDSCAPE="$EVIDENCE/library-inner-landscape.png"
shoot_matching "$INNER_LANDSCAPE" png-landscape 2853x2007 portrait
pass "screenshot inner landscape"

current_step=inner-portrait
INNER_PORTRAIT="$EVIDENCE/library-inner-portrait.png"
shoot_matching "$INNER_PORTRAIT" png-portrait 2007x2853 landscape-left landscape-right
pass "screenshot inner portrait"

printf 'device=%s\nruntime=%s\nudid=%s\ncover_display=LCD\ninner_display=LCD-1\ninner_landscape=2853x2007\ninner_portrait=2007x2853\n' "$DEVICE_NAME" "$RUNTIME" "$UDID" > "$EVIDENCE/device.txt"
current_step=done
pass verify
