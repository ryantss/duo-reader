# Library screen

The library screen is the first screen of DuoReader. With no books imported, it shows the title Library and the empty state No books yet.

## Sub-features

- `library-empty` shows the empty library after launch.
- `library-portrait` shows that screen in portrait.
- `library-landscape` shows that screen in landscape.

## How to get to it (user POV)

- Launch DuoReader. The library is the only screen. There is no other entry point.

## Driving it with verify.sh

Preconditions:

- `scripts/verify/doctor.sh` prints `doctor: ready`.
- No verification lock is held (`artifacts/verify/lock` is absent, or its pid is dead).
- The iPhone Duo iOS 27.1 simulator is the device `scripts/verify/find_duo.py` prints.

- **Full proof.** Run `scripts/verify/verify.sh`. Exit code 0, and `artifacts/verify/summary.txt` contains `PASS verify`.
- **Empty library.** The script runs `LibraryScreenTests.testEmptyLibrary`, which launches the app, waits for the element `library-screen`, and requires the text `No books yet` and the title `Library`. The xcodebuild result is `artifacts/DuoReader.xcresult`.
- **Portrait.** After launch the script folds the phone closed, sets portrait, and takes a screenshot. Run `hinge -d <udid> close`, wait 3 seconds, run `hinge -d <udid> orient portrait`, wait 2 seconds, then `xcrun simctl launch --terminate-running-process <udid> com.ryantss.duoreader`, then `xcrun simctl io booted screenshot --display=<active> artifacts/verify/library-portrait.png`. `<active>` is `activeDisplay` from `hinge -d <udid> posture --json`. `python3 scripts/verify/check_capture.py png-portrait artifacts/verify/library-portrait.png` exits 0.
- **Landscape.** Rotate and shoot again: `hinge -d <udid> orient landscape-left`, then `xcrun simctl io booted screenshot --display=<active> artifacts/verify/library-landscape.png`. If that PNG is not wider than tall, run `hinge -d <udid> orient landscape-right` and shoot again. `python3 scripts/verify/check_capture.py png-landscape artifacts/verify/library-landscape.png` exits 0.
- **Rotation clip.** Start `xcrun simctl io booted recordVideo --display=<active> --force artifacts/verify/library-rotate.mp4` before the landscape rotation and stop it with SIGINT after the landscape screenshot. `python3 scripts/verify/check_capture.py mp4 artifacts/verify/library-rotate.mp4` exits 0.
- **Device identity.** `artifacts/verify/device.txt` names the simulator `iPhone Duo` and the runtime key for iOS 27.1.

## Gotchas

- Linux cannot boot the simulator. `scripts/verify/doctor.sh` exits non-zero. `swift test` does not prove this screen.
- iOS 27.1 has no iPhone 18 Pro. A destination of `name=iPhone 18 Pro,OS=27.1` will not resolve. Use iPhone Duo.
- Some Xcode 27 images also have an iPhone Duo on iOS 27.2. The picker accepts only the 27.1 runtime.
- The generated `DuoReader.xcodeproj` is gitignored. Regenerate it with XcodeGen. Do not hand-edit or commit it.
- `xcrun simctl ui <udid> orientation` is not a command on Xcode 27.1. It prints the `simctl ui` help and exits non-zero.
- `xcrun devicectl device orientation set` does not rotate iPhone Duo.
- `xcrun simctl io booted screenshot` without `--display` fails on this simulator with `Invalid argument`.
- The script changes simulator orientation with `hinge` and does not restore the previous orientation. It shuts the simulator down only if this run booted it.
- Two verifications cannot share the simulator. The second run fails the lock check.
- There are no books to import yet. If the empty state disappears, this journey fails until the map is updated. Do not accept a book list as proof of the empty state.
- A portrait and landscape pair that have the same shape means the device did not rotate. The capture check fails that pair.
- `xcrun simctl io booted` is wrong when another simulator is also booted. The script falls back to the iPhone Duo udid and says so in the log.
