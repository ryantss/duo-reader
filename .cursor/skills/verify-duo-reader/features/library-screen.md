# Library screen

The library screen is the first screen of DuoReader. With no books imported, it shows the title Library and the empty state No books yet.

## Sub-features

- `library-empty` shows the empty library after launch.
- `library-portrait` shows that screen on the folded cover, 1398x2034.
- `library-landscape` shows that screen on the folded cover, 2034x1398.
- `library-inner-portrait` shows that screen on the unfolded inner display after device orientation `portrait` has settled. The PNG matches the framebuffer size derived from `hinge posture`.
- `library-inner-landscape` shows that screen on the unfolded inner display after device orientation `landscape-left` or `landscape-right` has settled, at that posture's framebuffer size.

## How to get to it (user POV)

- Launch DuoReader. The library is the only screen. There is no other entry point.

## Driving it with verify.sh

Preconditions:

- `scripts/verify/doctor.sh` prints `doctor: ready`.
- No verification lock is held (`artifacts/verify/lock` is absent, or its pid is dead).
- The iPhone Duo iOS 27.1 simulator is the device `scripts/verify/find_duo.py` prints.

- **Full proof.** Run `scripts/verify/verify.sh`. Exit code 0, and `artifacts/verify/summary.txt` contains `PASS verify`.
- **Empty library.** The script runs `LibraryScreenTests.testEmptyLibrary`, which launches the app, waits for the element `library-screen`, and requires the text `No books yet` and the title `Library`. The xcodebuild result is `artifacts/DuoReader.xcresult`.
- **Cover portrait.** Run `hinge -d <udid> close`, wait 3 seconds, run `hinge -d <udid> orient portrait`, wait 2 seconds, launch `com.ryantss.duoreader`, and confirm `hinge -d <udid> posture --json` reports `activeDisplay` `LCD`. Then `xcrun simctl io booted screenshot --display=LCD artifacts/verify/library-portrait.png`. `python3 scripts/verify/check_capture.py png-portrait artifacts/verify/library-portrait.png 1398x2034` exits 0.
- **Cover landscape.** `hinge -d <udid> orient landscape-left`, then `xcrun simctl io booted screenshot --display=LCD artifacts/verify/library-landscape.png`. If that PNG is not 2034x1398, run `hinge -d <udid> orient landscape-right` and shoot again. `python3 scripts/verify/check_capture.py png-landscape artifacts/verify/library-landscape.png 2034x1398` exits 0.
- **Rotation clip.** Start `xcrun simctl io booted recordVideo --display=LCD --force artifacts/verify/library-rotate.mp4` before the cover landscape rotation and stop it with SIGINT after the landscape screenshot. `python3 scripts/verify/check_capture.py mp4 artifacts/verify/library-rotate.mp4` exits 0. That check rewrites the file: it drops the long static tail and writes composition offsets as signed values so no timestamp is negative.
- **Inner portrait.** Run `hinge -d <udid> -t 8 open`. If that does not confirm 180 degrees, wait 2 seconds and run it once more. If it still fails, stop: write hinge's message and `hinge posture` into the summary, and do not save an inner screenshot. When it confirms, wait 3 seconds. `activeDisplay` must be `LCD-1`. If it is still `LCD`, stop and record the posture. Do not reuse the cover PNG. Run `hinge -d <udid> orient portrait`, then poll `hinge posture --json` until two reads in a row say orientation `portrait`, display `LCD-1`, and the same derived size. `python3 scripts/verify/measure_display.py artifacts/verify/posture.json` prints that size: native `size`, swapped when `rotation` is 90 or 270. Launch `com.ryantss.duoreader`, then `xcrun simctl io booted screenshot --display=LCD-1 artifacts/verify/library-inner-portrait.png`. `python3 scripts/verify/check_capture.py png artifacts/verify/library-inner-portrait.png <measured WxH>` exits 0.
- **Inner landscape.** `hinge -d <udid> orient landscape-left` and wait the same way. If that derived size equals the portrait size, or the orientation never settles, try `landscape-right`. `xcrun simctl io booted screenshot --display=LCD-1 artifacts/verify/library-inner-landscape.png`, then `python3 scripts/verify/check_capture.py png artifacts/verify/library-inner-landscape.png <measured WxH>` exits 0. The two sizes have to differ. 1878x2670 is the physical panel and is not a posture `size`.
- **Device identity.** `artifacts/verify/device.txt` names the simulator `iPhone Duo` and the runtime key for iOS 27.1.

## Gotchas

- Linux cannot boot the simulator. `scripts/verify/doctor.sh` exits non-zero. `swift test` does not prove this screen.
- iOS 27.1 has no iPhone 18 Pro. A destination of `name=iPhone 18 Pro,OS=27.1` will not resolve. Use iPhone Duo.
- Some Xcode 27 images also have an iPhone Duo on iOS 27.2. The picker accepts only the 27.1 runtime.
- The generated `DuoReader.xcodeproj` is gitignored. Regenerate it with XcodeGen. Do not hand-edit or commit it.
- `xcrun simctl ui <udid> orientation` is not a command on Xcode 27.1. It prints the `simctl ui` help and exits non-zero.
- `xcrun devicectl device orientation set` does not rotate iPhone Duo.
- `xcrun simctl io booted screenshot` without `--display` fails on this simulator with `Invalid argument`.
- The script changes the hinge angle and orientation and does not restore them. It shuts the simulator down only if this run booted it.
- A cover screenshot saved under an inner-display name is not proof. `activeDisplay` has to be `LCD-1`, and the PNG has to match the size derived from that posture. 1878x2670 is the physical panel. A taller-than-wide rule is not the inner portrait check: the portrait framebuffer measured on run 47953228246 was 2853x2007.
- Two verifications cannot share the simulator. The second run fails the lock check.
- There are no books to import yet. If the empty state disappears, this journey fails until the map is updated. Do not accept a book list as proof of the empty state.
- A portrait and landscape pair that have the same shape means the device did not rotate. The capture check fails that pair.
- `xcrun simctl io booted` is wrong when another simulator is also booted. The script falls back to the iPhone Duo udid and says so in the log.
