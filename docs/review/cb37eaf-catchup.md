# Catch-up review of cb37eaf

Scope is the squash commit `cb37eaf` (merged pull request #8), read on `main` before this branch's docs. Intent is that the project base detects comic and ebook containers from bytes, tests that on Linux, and proves the empty library on the iPhone Duo simulator, with pins and checks a later change can trust.

This session has no Task tool, so the interrogate seats were not spawned as separate runners. The checks below ran in this session against the package and against the iPhone Duo artifact from run 47957697942. No finding survived that still breaks the intent.

## Interrogate

| Earlier item | Result | Proof |
|---|---|---|
| MOBI 512-byte prefix | Already fixed | `swift test` on Swift 6.4.3. `BookFormatTests.testClassicMOBIAndKF8AndEncryption` passed. The fixture uses 320 PalmDB records, so record 0 starts at byte 2638. A 512-byte prefix stays `.mobi` with `drm == nil`. The same file clipped to `BookFormat.detectionPrefixLength` is clear MOBI, and the KF8 twin is `.azw3`. |
| iPhone Duo job skipped on push to main | Already fixed | Push run [47961088518](https://github.com/ryantss/duo-reader/actions/runs/47961088518) on `cb37eaf` started job `iPhone Duo`. The Paths job sets `ios=true` when the event is not `pull_request` (`.github/workflows/ci.yml`). |
| Weak capture checks | Already fixed for the real capture | `python3 scripts/verify/check_capture.py --self-test` passed. Artifact `iphone-duo-screenshots` from run 47957697942: portrait 1398x2034 variance 476.8, landscape 2034x1398 variance 375.1, inner portrait 2853x2007 variance 235.8, inner landscape 2007x2853 variance 274.9. `library-rotate.mp4` is 474246 bytes, timescale 600, 58 samples, 2.08 s, ctts version 1, minimum composition time 0. |
| Unpinned Homebrew, actions, Swift tarball | Already fixed | Actions use commit SHAs in `ci.yml`. Swift 6.4.3 ubuntu24.04 checksum in that file matched the tarball downloaded here (`sha256sum -c`). `scripts/verify/pins.sh` installs the vendored formulae, and each formula file has a `sha256`. |
| SIM_DISPLAY name, boot timeout, `@MainActor`, ZIP is not always CBZ | Already in the tree, not a behavior bug | `verify.sh` times out `simctl boot` at 90 s and `bootstatus` at 180 s. `LibraryScreenTests` is `@MainActor`. A ZIP without an image returns nil (`testZipWithoutAnImageIsNotCBZ` passed). Renaming `SIM_DISPLAY` does not change a capture. |

A synthetic MP4 whose static tail is 120 small samples, none longer than one second, is accepted and stays about 40 s. The real `library-rotate.mp4` is not that shape. Every sample is a distinct frame, and the file is 2.08 s. That probe is dropped. It does not break the captured evidence.

`scripts/verify/doctor.sh` on this Linux machine exits 1 and tells you to run `swift test`. That is the skill's Linux path, not a product failure.

## Blast radius

What the commit does. It adds `DuoReaderCore`, an empty-library app, CI, and the simulator checker. Detection reads only the bytes it is given. The app does not open a book file.

The safety fact, proven by a run. A MOBI with a realistic record list is classified from `detectionPrefixLength`, and a 512-byte prefix of that file is not reported as a clear AZW3. `swift test` executed 34 tests, 0 failures.

Cleared by the same run and by the artifact above.

- Callers of `BookFormat.detect` are the tests. The app target does not sniff a file yet, so a short read cannot mislabel a library book today.
- Push to `main` does not skip the simulator job. See the job on run 47961088518.
- The uploaded rotation video stores negative composition offsets in a version 1 `ctts` box. Composition times stay at or above 0, which is what the checker requires.

Before the next format change, keep calling `detect` with at least `detectionPrefixLength` bytes. A book with more than 400 PalmDB records can still hide record 0 past that prefix. The full file classifies. The prefix constant documents the limit.

## Left open

- `docs/plan.md` is still written as the research note that was merged. Rewriting it into neutral reference wording is an editorial choice. This review does not make it.
- No `LICENSE` file. Adding one is a legal choice.
- MOBI encryption type 1 (old Mobipocket) and type 2 (DRM) both come back `.protected`. Whether type 1 should open is a product choice. The plan says protected Kindle files stay closed.
- The open questions in `docs/design/core-types.md`.
