# Comic page catalog

Design for issue #2. This note names types, signatures, and module boundaries. The code follows it. The section "Where the code extends this note" records the one boundary change and the reversible defaults the reader ships with.

The formats in scope are CBZ, CBR, CB7, CBT, a folder of images, PDF, and fixed-layout EPUB. `BookFormat.detect(in:)` already names those containers from file bytes, except a folder, which has no byte header.

## Two shapes

**Catalog, then pixels.** `DuoReaderCore` lists pages. The app decodes pixels and fills `PageInfo`. A page slot names where the bytes live. It does not store a bitmap, a `CGImage`, or a pixel size.

**One page source per format, with bytes on the protocol.** `PageSource` would grow a method that returns page bytes, and a PDF implementation would draw pages inside the core package.

Use the catalog. Decoded pixels have one owner, the app. Page order has one owner, the catalog. Callers of the core package do not see PDFKit or ImageIO. The Linux test target can build a catalog from a list of entry names and assert the order. It cannot link the Apple frameworks that produce pixels.

The plan's `PageProvider` returns `CGImage` from the core package, which the Linux target also cannot build. `PageSource` already says decoded images stay on the platform side. This note keeps that split.

Spread layout, reading settings, and text publications stay out of this note. They are not required to list pages.

## Types

These sit next to the existing `PageIndex`, `FileRef`, `BookFormat`, and `PageInfo` types.

```swift
public struct ArchiveMember: Equatable, Sendable {
    public let name: String
    public let isDirectory: Bool
}

public enum PageLocation: Equatable, Sendable {
    case archive(name: String)
    case file(FileRef)
    case pdf(PageIndex)
}

public struct PageSlot: Equatable, Sendable {
    public let index: PageIndex
    public let location: PageLocation
}

public struct PageCatalog: Equatable, Sendable {
    public let format: BookFormat
    public let slots: [PageSlot]

    public var pageCount: Int { get }
}

public enum CatalogError: Error, Equatable, Sendable {
    case notAComicContainer(BookFormat)
    case noPages
}

public enum EpubRendition: Equatable, Sendable {
    case reflowable
    case fixedLayout
    case unknown
}
```

`PageSlot` has no `PageRole` and no `PixelSize`. `PageInfo` already owns both, and both are known only after ComicInfo or a decode. A second copy on the slot would have two owners.

`PageLocation.archive` stores the entry name inside the archive. It does not store the compressed bytes. The reader that opens the archive owns the bytes.

## Signatures

```swift
public func catalogArchive(
    format: BookFormat,
    members: [ArchiveMember]
) throws -> PageCatalog

public func catalogImageFolder(
    directory: FileRef,
    names: [String]
) throws -> PageCatalog

public func catalogPDF(pageCount: Int) throws -> PageCatalog

public func epubRendition(opfXML: String) -> EpubRendition

public func catalogFixedLayout(spineHrefs: [String]) throws -> PageCatalog
```

`catalogArchive` accepts `.cbz`, `.cbr`, `.cb7`, and `.cbt`. Any other format throws `CatalogError.notAComicContainer`. It drops directory entries, paths under `__MACOSX/`, AppleDouble names that start with `._`, and a last path component of `ComicInfo.xml`, compared without case. It keeps a file only when its extension is one the CBZ sniffer already treats as an image. A different image name that starts with a dot stays a page. Order is the same numeric, case-insensitive `en_US_POSIX` order `Library` uses for titles. Indexes run from 0 in that order. If no page remains, it throws `CatalogError.noPages`.

`catalogImageFolder` uses the same filter and the same order. Each kept name becomes `PageLocation.file` under `directory`. A name that `FileRef` rejects is dropped, including `..` and an absolute path. The app lists the directory. The core package does not call `FileManager`.

`catalogPDF` builds `pageCount` slots of `PageLocation.pdf`, indexes 0 up. A count below 1 throws `CatalogError.noPages`. The app gets `pageCount` from PDFKit and passes the number in.

`epubRendition` reads the OPF text. `pre-paginated` is `.fixedLayout`. `reflowable` is `.reflowable`. Anything else, including a missing property, is `.unknown`.

`catalogFixedLayout` keeps spine hrefs that use an image extension, in spine order, as `PageLocation.archive`. It drops the rest. No image href throws `CatalogError.noPages`.

`catalogArchive` does not read archive bytes. `ComicContainer` does. A fixed-layout reader extracts the OPF string and the spine hrefs, then calls the two EPUB functions. See "Where the code extends this note" for why those readers live in the core package.

## Module boundaries

| Module | Owns | Does not own |
|---|---|---|
| `DuoReaderCore`, `BookFormat.swift` | Byte sniff, image extensions, `detectionPrefixLength` | Page order, pixels |
| `DuoReaderCore`, `PageCatalog.swift` | The types and functions above | Directory listing, PDFKit, ImageIO |
| `DuoReaderCore`, `ComicContainer` | Entry names and one entry's bytes for ZIP, tar, RAR, and 7z | Pixels, folder listing |
| App target | Folder listing, PDF page count, decode into `PageInfo`, `Book.open` | A second copy of page order |

`Book.open(pages:)` stays the gate. A protected book and a text book still refuse a `PageSource`. The catalog does not replace that gate. The app builds a `PageSource` from a catalog only after `open` returns.

`BookFormat.imageFolder` still does not come back from `detect(in:)`. The importer uses it when the user picks a folder, then calls `catalogImageFolder`.

## Open questions

These are product choices. This note does not pick them.

- An EPUB whose OPF rendition is `.unknown` can be opened as a comic catalog or as text. The header bytes do not say which.

## Where the code extends this note

`ComicContainer` (`members()` and `contents(named:)`) lives in `DuoReaderCore`, next to the catalog. The table above originally gave archive bytes to the app, because pixels and archives were one blob. They are not. Linux `swift test` has to open a real CBZ, CBR, CB7, CBT, and EPUB and assert page bytes. That target cannot link PDFKit or ImageIO, and it should not grow a second copy of the catalog rules. The app still decodes pixels, lists folders, and asks PDFKit for a page count.

The readers are streaming where the format allows it. ZIP and tar read the central directory or headers, then one entry. RAR goes through UnRAR 7.1.7 (`ThirdParty/unrar`) because a solid RAR4 archive is a normal CBR and the prototype's libarchive build cannot extract one. That pin, and the RARLAB licence for this public repo, is an owner decision (8 Dec 2026). 7z goes through SWCompression 4.9.1 (MIT, exact pin) because the iOS SDK has no liblzma and the prototype's libarchive tree is large; that library holds the archive bytes. A stored entry larger than 64 MiB is refused before it is allocated. A 7z open also refuses when the declared unpacked bytes exceed 64 MiB, and it unpacks the archive once per open. ZIP64 and spanned zips are refused. A tar size is checked against the bytes still in the file before any padding arithmetic. `PageWindow` names the visible page and its neighbours. `NeighbourCache` loads a page only when it enters that window.

These are owner decisions for this change:

- Reading stays left to right. Right-to-left reading and ComicInfo.xml move to issue 4 (8 Dec 2026).
- The reader shows one page on the cover display and on the inner display. Two-page spreads on the inner display move to issue 6 (8 Dec 2026).
- Every PDF opens as a comic. Pages are images through PDFKit, with no reflowing text (8 Dec 2026, https://github.com/ryantss/duo-reader/pull/11#issuecomment-7519713309).
- An EPUB opens as a comic only when the OPF rendition is pre-paginated. Reflowable EPUBs are left for the ebook reader in issue 5 (8 Dec 2026, https://github.com/ryantss/duo-reader/pull/11#issuecomment-7519725053). Unknown renditions do not become a page catalog.
- In a fixed-layout EPUB with mixed pages, text-only spine items are skipped. Rendering them comes back with ebooks in issue 5 (8 Dec 2026, https://github.com/ryantss/duo-reader/pull/11#issuecomment-7519951144).
- AppleDouble files whose names start with `._`, and anything under `__MACOSX`, are not pages. Other image files whose names start with a dot stay pages (8 Dec 2026, https://github.com/ryantss/duo-reader/pull/11#issuecomment-7520133722).
- Password-protected archives throw `ArchiveError.encrypted`. There is no password prompt.
- Page role on the decoded image is not `.cover`. ComicInfo is what would mark a cover.
