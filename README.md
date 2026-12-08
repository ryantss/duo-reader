# DuoReader

Native comic and ebook reader for iPhone Duo. The agreed plan is [docs/plan.md](docs/plan.md).

This repository is the base later work builds on: a Foundation-only Swift package, a small SwiftUI app, and a way to prove the app on the iPhone Duo simulator.

## Core package

`DuoReaderCore` holds the domain types (`Book`, `BookFormat`, `PageSource`, `Library`, `ReadingProgress`). Format detection reads file bytes and ignores the file name. The package does not import UIKit.

From the repository root, on Linux or a Mac:

```sh
swift test
```

Swift 6.4 or newer is required (`// swift-tools-version: 6.4`).

## App on a Mac

The app target is generated. Do not commit `DuoReader.xcodeproj`.

You need:

- macOS with Xcode 27.1 at `/Applications/Xcode_27.1.app`
- XcodeGen 2.49.0 and hinge 0.3.1. `scripts/verify/verify.sh` installs those pins from `scripts/ci/homebrew/`. Xcode 27.1's `simctl` has no orientation command, and `devicectl device orientation set` does not rotate this simulator.
- the iPhone Duo simulator for iOS 27.1 (it ships with Xcode 27.1)

```sh
export DEVELOPER_DIR=/Applications/Xcode_27.1.app/Contents/Developer
xcodegen generate
open DuoReader.xcodeproj
```

Run the `DuoReader` scheme on the **iPhone Duo** simulator, OS 27.1. The bundle id is `com.ryantss.duoreader`. The project has no signing team. The first screen is an empty library.

iOS 27.1's simulator runtime only includes iPhone Duo. Other iPhone models are on a different runtime.

## Verification

On a Mac that meets the requirements above:

```sh
scripts/verify/doctor.sh
scripts/verify/verify.sh
```

`doctor.sh` is read-only and exits non-zero when the machine cannot drive the simulator. `verify.sh` installs the pinned formulae, generates the Xcode project, builds and tests on the iPhone Duo simulator, boots it if needed (the boot call itself times out after 90 seconds), launches the app folded and unfolded, then writes:

- `artifacts/verify/library-portrait.png` (cover, 1398x2034)
- `artifacts/verify/library-landscape.png` (cover, 2034x1398)
- `artifacts/verify/library-inner-portrait.png` (inner display, after portrait settles, at the size `hinge posture` measures)
- `artifacts/verify/library-inner-landscape.png` (inner display, after landscape settles, at the size `hinge posture` measures)
- `artifacts/verify/library-rotate.mp4`
- `artifacts/verify/summary.txt`
- `artifacts/DuoReader.xcresult`

The script prints `PASS` or `FAIL` for each step and exits non-zero on failure. It is safe to run again. It will not boot a second copy of the simulator, and it shuts the simulator down only when this run was the one that booted it. Proof files are left in `artifacts/`.

```sh
scripts/verify/cleanup.sh
```

Agents driving the app should follow `.cursor/skills/verify-duo-reader/SKILL.md`.

On Linux, `doctor.sh` exits non-zero. Use `swift test` there. GitHub Actions runs that on Ubuntu, and runs `scripts/verify/verify.sh` on the `xcode-27` runner for pull requests and for pushes to `main`.
