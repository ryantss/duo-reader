---
name: verify-duo-reader
description: Drive the DuoReader iOS app on the iPhone Duo simulator and prove the library screen. Use when changing the app shell, the library screen, project generation, or simulator verification.
---

# Verify DuoReader

DuoReader is a native SwiftUI app for iPhone Duo. The user-facing surface today is one screen: an empty library. The core package `DuoReaderCore` has no UI and is proven with `swift test` on Linux or Mac. Simulator proof needs a Mac.

There is one iPhone Duo simulator on the iOS 27.1 runtime. Do not run two verifications at once. A second `scripts/verify/verify.sh` exits non-zero while the first pid is alive.

## Launch

From the repository root on a Mac with Xcode 27.1:

```sh
export DEVELOPER_DIR=/Applications/Xcode_27.1.app/Contents/Developer
scripts/verify/verify.sh
```

Ready means the script printed `PASS launch` and `PASS verify`, and `artifacts/verify/summary.txt` contains those lines. The app process was installed and launched as `com.ryantss.duoreader`. The library screen shows the title `Library` and the text `No books yet`. There is no seed data and no account.

The script generates `DuoReader.xcodeproj` (gitignored), builds with XcodeGen's project, runs the `DuoReader` tests, boots the simulator when it is shut down, and captures evidence under `artifacts/verify/`. Running it again overwrites that evidence and the generated project.

Teardown is `scripts/verify/cleanup.sh`. The launch script calls it on the way out.

## Doctor

```sh
scripts/verify/doctor.sh
```

Read-only. Exit 0 prints `doctor: ready`. Exit non-zero means this machine should not be driven. On Linux the message tells you to run `swift test` instead. On a Mac it checks Xcode 27.1, `xcodegen`, `python3`, and an available iPhone Duo on iOS 27.1. It also checks that `hinge` is installed, or that Homebrew can install it.

These checks do not boot a simulator and do not prove the screen:

```sh
python3 scripts/verify/find_duo.py --self-test
python3 scripts/verify/check_capture.py --self-test
swift test
```

## Drive

The harness is `scripts/verify/verify.sh`. Feature steps and commands are in [features/README.md](features/README.md).

Stable handles in the app:

- accessibility identifier `library-screen`
- visible title `Library`
- visible empty-state text `No books yet`
- bundle id `com.ryantss.duoreader`

The UI test `LibraryScreenTests.testEmptyLibrary` launches the app and asserts those handles. `verify.sh` runs that test, then captures two postures.

Folded cover (`hinge -d <udid> close`, active display `LCD`):

- portrait `library-portrait.png` at 1398x2034
- landscape `library-landscape.png` at 2034x1398
- `library-rotate.mp4` across that rotation

Unfolded inner display (`hinge -d <udid> open`, active display `LCD-1`):

- landscape `library-inner-landscape.png` at 2853x2007
- portrait `library-inner-portrait.png` at 2007x2853

Those are the sizes `xcrun simctl io screenshot --display=LCD-1` writes on the iOS 27.1 simulator. The physical panel in `docs/plan.md` is 1878x2670. `devicectl` reports the inner display's native size as 2007x2853 at scale 3, and the panel is mounted at a right angle to the cover (`rotation` `rot90` while the device orientation is portrait). simctl therefore writes 2853x2007 for device portrait, which is the landscape interface the phone opens into, and 2007x2853 for device landscape, which is the portrait interface. A check for 1878x2670 fails on a real inner capture. The script does not scale, pad, or rename a cover screenshot to invent that size.

`hinge posture --json` must name that display before the screenshot. `hinge open` is asked to confirm 180 degrees for 8 seconds and is retried once. If the angle still does not move, or `open` leaves the UI on `LCD`, the script exits non-zero and writes hinge's message and the posture into `summary.txt`. It does not copy the cover screenshot and call it the inner display.

`simctl ui` on Xcode 27.1 has no orientation command. `devicectl device orientation set` reports success and does not rotate iPhone Duo. `hinge` 0.3.1 sends the Device Hub orientation event. `verify.sh` installs that pin from `scripts/ci/homebrew/hinge.rb` (homebrew-tap commit `a6279e7a5118e595b3342791658586373f021ff7`).

iPhone Duo has two displays. `xcrun simctl io booted screenshot` without `--display` fails with `Invalid argument`. The script passes `--display` for the display that is active. When exactly one simulator is booted, the device argument is `booted`. Otherwise the script passes the iPhone Duo udid.

## Evidence

`verify.sh` writes proof to `artifacts/verify/` (gitignored):

- `library-portrait.png` - folded cover, 1398x2034
- `library-landscape.png` - folded cover, 2034x1398
- `library-inner-landscape.png` - unfolded inner display, device portrait, 2853x2007
- `library-inner-portrait.png` - unfolded inner display, device landscape, 2007x2853
- `library-rotate.mp4` - cover rotation, with the static tail removed and timestamps rewritten so none are negative
- `summary.txt` - `PASS` / `FAIL` lines, the simulator, and the active display for each posture
- `device.txt` - `device`, `runtime`, `udid`, cover display, inner display
- `../DuoReader.xcresult` - the xcodebuild test bundle

`scripts/verify/check_capture.py` rejects a missing file, a PNG that is not the expected size, and a near-uniform, black, or white frame. It also requires the video to contain two distinct frames. The UI test is what asserts the words on screen.

Do not treat `find_duo.py --self-test` or a Linux `swift test` as proof of the library screen.

## Cleanup

```sh
scripts/verify/cleanup.sh
```

Shuts down the simulator only when `artifacts/verify/session.env` says this verification booted it (`BOOTED_BY_US=1`). If a verification pid is still alive, cleanup exits non-zero and does not touch the simulator. Cleanup never deletes `artifacts/verify/` or the xcresult.

## Helpers

- `scripts/verify/doctor.sh` - read-only readiness check
- `scripts/verify/verify.sh` - generate, test, boot, launch, capture, print pass/fail
- `scripts/verify/cleanup.sh` - shut down a simulator this run booted
- `scripts/verify/find_duo.py` - choose the iOS 27.1 iPhone Duo; `--self-test` checks the picker with fixture JSON
- `scripts/verify/check_capture.py png-portrait|png-landscape|mp4 PATH [WIDTHxHEIGHT]` - check an artifact; `--self-test` checks the checker
- `scripts/verify/pins.sh` - installs pinned hinge 0.3.1 and xcodegen 2.49.0
- `scripts/verify/env.sh` - sourced by the shell helpers; sets `DEVELOPER_DIR` to Xcode 27.1 when that app exists
- `hinge` - folds and rotates iPhone Duo and reports which display is active. Not bundled. Pinned formula `scripts/ci/homebrew/hinge.rb`.

Keep this map honest with `/maintain-verification-skill` as the app gains screens.
