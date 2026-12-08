# Third-party code

The app prefers Apple frameworks. ZIP and tar are read in this repo. PDFKit and ImageIO decode PDF and images. Two formats need code this repo does not implement.

## UnRAR 7.1.7

- Source: https://www.rarlab.com/rar/unrarsrc-7.1.7.tar.gz
- Pin: `ThirdParty/unrar/PIN` (sha256 `e86ae4f1f33a13752146f41e961c57f12f0ee01580ac188ec8cc43da5c22ae92`)
- Licence: `ThirdParty/unrar/license.txt`, also `Sources/CUnrar/upstream/license.txt`
- The sources are compiled as the `CUnrar` target. `Sources/CUnrar/rar_bridge.cpp` carries the notice the licence requires in source comments.
- Reason: a solid RAR4 archive is a common CBR. A prototype with libarchive 3.7.2 extracted RAR5, including solid RAR5, and refused solid RAR4 (`RAR solid archive support unavailable`). UnRAR extracted that solid RAR4 file and a solid RAR5 file. The library is not used to create RAR archives.
- Owner decision, 8 Dec 2026: keep this pin for full CBR support, solid RAR4 included. The RARLAB licence is accepted for this public repo. https://github.com/ryantss/duo-reader/pull/11#issuecomment-7519126669

## SWCompression 4.9.1

- Source: https://github.com/tsolomko/SWCompression (tag `4.9.1`, exact pin in `Package.swift`)
- Dependency: BitByteData 2.1.0, pulled in by that tag
- Licence: MIT, Copyright (c) Timofey Solomko
- Reason: CB7 needs LZMA. The iOS SDK does not ship liblzma. A prototype streamed 7z through libarchive, and that tree is large and awkward to build for both Linux and the iOS simulator. SWCompression builds as a Swift package on both. It reads the archive as `Data` and decompresses entries when the container is opened, so the large-file bound in the tests is a streaming CBZ, not a CB7. Replacing this with a streaming 7z reader is a later choice.
