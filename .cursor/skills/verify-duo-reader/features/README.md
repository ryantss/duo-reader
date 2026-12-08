# DuoReader verification map

This directory is the maintained source for verifying DuoReader's user-facing behavior. Read the index before driving the app, then use the matching feature file as the recipe.

## Baseline preconditions

- A Mac with Xcode 27.1 (`/Applications/Xcode_27.1.app`), Python 3, Homebrew, and the iPhone Duo simulator for iOS 27.1. `verify.sh` installs pinned xcodegen 2.49.0 and hinge 0.3.1.
- `scripts/verify/doctor.sh` prints `doctor: ready`.
- No other `scripts/verify/verify.sh` is running. One iPhone Duo simulator is shared.
- The app has no seeded books. The first screen is an empty library.
- Do not drive a simulator this run did not select. `scripts/verify/find_duo.py` prints the udid.

## Driving conventions

- Start from the repository root.
- Prefer `scripts/verify/verify.sh` for a full proof.
- The UI test queries accessibility identifier `library-screen`, static text `No books yet`, and the title `Library`.
- Portrait and landscape are device orientations, not a second screen.
- Leave proof files in `artifacts/verify/`. Cleanup must not delete them.

## Proof and skip reporting

- A passing UI test shows the empty library after launch.
- Portrait and landscape screenshots show the framebuffer before and after rotation. Their pixel dimensions must swap (taller, then wider).
- The video shows that rotation. A file that only has a header is not proof.
- Record the simulator name, runtime, and udid from `artifacts/verify/device.txt` with the artifacts.
- On Linux, report the simulator path as not run, with `doctor.sh`'s exit code. Do not claim `swift test` proved the screen.
- Do not report a skipped orientation as verified through the other orientation.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with verify.sh` starts with `Preconditions:` and uses labeled bullets that pair each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

## Features

- [Library screen](./library-screen.md) covers the empty library in portrait and landscape.
- [Comic reader](./comic-reader.md) covers opening a bundled comic with `--fixture`, on the cover display and the inner display.
