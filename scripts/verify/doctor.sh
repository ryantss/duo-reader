#!/usr/bin/env bash
# Read-only check: is this Mac able to drive the DuoReader simulator?
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck source=env.sh
. "$ROOT/scripts/verify/env.sh"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "doctor: not ready: DuoReader UI verification needs macOS, Xcode 27.1, and the iPhone Duo simulator (iOS 27.1). On this machine run: swift test"
  exit 1
fi

version=$(xcodebuild -version)
printf '%s\n' "$version"
if ! printf '%s\n' "$version" | grep -q '^Xcode 27.1'; then
  echo "doctor: not ready: need Xcode 27.1. DEVELOPER_DIR=${DEVELOPER_DIR:-unset}"
  exit 1
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "doctor: not ready: xcodegen is not on PATH. Install the pinned formula with: scripts/verify/verify.sh (or source scripts/verify/pins.sh and run install_xcodegen)"
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "doctor: not ready: python3 is not on PATH"
  exit 1
fi

if ! command -v hinge >/dev/null 2>&1; then
  if ! command -v brew >/dev/null 2>&1; then
    echo "doctor: not ready: hinge is not installed and Homebrew is not available. verify.sh installs pinned hinge 0.3.1."
    exit 1
  fi
  echo "doctor: hinge is not installed. verify.sh will install it with Homebrew."
fi

python3 "$ROOT/scripts/verify/find_duo.py" >/dev/null
echo "doctor: ready"
