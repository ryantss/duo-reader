#!/usr/bin/env bash
# Shut down a simulator this verification booted. Leaves screenshots, video, and logs in place.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck source=env.sh
. "$ROOT/scripts/verify/env.sh"

EVIDENCE="$ROOT/artifacts/verify"
LOCK="$EVIDENCE/lock"
SESSION="$EVIDENCE/session.env"

if [ -f "$LOCK" ]; then
  old=$(cat "$LOCK")
  if kill -0 "$old" 2>/dev/null; then
    echo "cleanup: verification pid $old is still running"
    exit 1
  fi
  rm -f "$LOCK"
fi

if [ -f "$SESSION" ]; then
  # shellcheck disable=SC1090
  . "$SESSION"
  if [ "${BOOTED_BY_US:-0}" = "1" ] && [ -n "${UDID:-}" ]; then
    xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
  fi
fi

echo "cleanup: done"
