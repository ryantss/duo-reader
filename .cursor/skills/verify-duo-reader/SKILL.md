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

The UI test `LibraryScreenTests.testEmptyLibrary` launches the app and asserts those handles. `verify.sh` runs that test, folds the simulator closed with `hinge -d <udid> close` so the cover display hosts the UI, then rotates with `hinge -d <udid> orient portrait` and `hinge -d <udid> orient landscape-left`.

`simctl ui` on Xcode 27.1 has no orientation command. `devicectl device orientation set` reports success and does not rotate iPhone Duo. `hinge` sends the Device Hub orientation event. Install it with `brew install artemnovichkov/tap/hinge`. `verify.sh` does that when `hinge` is missing and Homebrew is present.

iPhone Duo has two displays. `xcrun simctl io booted screenshot` without `--display` fails with `Invalid argument`. The script adds `--display` for the display `hinge posture --json` marks active (the cover is `LCD`, the inner display is `LCD-1`). When exactly one simulator is booted, the device argument is `booted`. Otherwise the script passes the iPhone Duo udid.

## Evidence

`verify.sh` writes proof to `artifacts/verify/` (gitignored):

- `library-portrait.png` - portrait framebuffer, taller than it is wide
- `library-landscape.png` - landscape framebuffer, wider than it is tall
- `library-rotate.mp4` - short `simctl io recordVideo` clip that covers the rotation
- `summary.txt` - `PASS` / `FAIL` lines and the simulator name, runtime, and udid
- `device.txt` - `device`, `runtime`, and `udid`
- `../DuoReader.xcresult` - the xcodebuild test bundle

`scripts/verify/check_capture.py` rejects a missing file, a tiny file, a portrait PNG that is not taller than wide, and a landscape PNG that is not wider than tall. The UI test is what asserts the words on screen. The screenshots are the before-and-after of the rotation, not a substitute for that assertion.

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
- `scripts/verify/check_capture.py png-portrait|png-landscape|mp4 PATH` - check an artifact; `--self-test` checks the checker
- `scripts/verify/env.sh` - sourced by the shell helpers; sets `DEVELOPER_DIR` to Xcode 27.1 when that app exists
- `hinge` - rotates iPhone Duo and reports which display is active. Not bundled. Homebrew formula `artemnovichkov/tap/hinge`.

Keep this map honest with `/maintain-verification-skill` as the app gains screens.
