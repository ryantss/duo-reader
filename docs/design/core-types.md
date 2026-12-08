# Comic page catalog

Design only, for issue #2. This note names types, signatures, and module boundaries. It does not add code.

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

`catalogArchive` accepts `.cbz`, `.cbr`, `.cb7`, and `.cbt`. Any other format throws `CatalogError.notAComicContainer`. It drops directory entries, paths under `__MACOSX/`, and a last path component of `ComicInfo.xml`, compared without case. It keeps a file only when its extension is one the CBZ sniffer already treats as an image. Order is the same numeric, case-insensitive `en_US_POSIX` order `Library` uses for titles. Indexes run from 0 in that order. If no page remains, it throws `CatalogError.noPages`.

`catalogImageFolder` uses the same filter and the same order. Each kept name becomes `PageLocation.file` under `directory`. A name that `FileRef` rejects is dropped, including `..` and an absolute path. The app lists the directory. The core package does not call `FileManager`.

`catalogPDF` builds `pageCount` slots of `PageLocation.pdf`, indexes 0 up. A count below 1 throws `CatalogError.noPages`. The app gets `pageCount` from PDFKit and passes the number in.

`epubRendition` reads the OPF text. `pre-paginated` is `.fixedLayout`. `reflowable` is `.reflowable`. Anything else, including a missing property, is `.unknown`.

`catalogFixedLayout` keeps spine hrefs that use an image extension, in spine order, as `PageLocation.archive`. It drops the rest. No image href throws `CatalogError.noPages`.

The ZIP, RAR, 7z, and tar readers are not these functions. They return `[ArchiveMember]`. The plan already names the libraries. A fixed-layout reader extracts the OPF string and the spine hrefs, then calls the two EPUB functions.

## Module boundaries

| Module | Owns | Does not own |
|---|---|---|
| `DuoReaderCore`, `BookFormat.swift` | Byte sniff, image extensions, `detectionPrefixLength` | Page order, pixels |
| `DuoReaderCore`, new `PageCatalog.swift` | The types and functions above | Archive bytes, directory listing, PDFKit, ImageIO |
| App target | Archive listing, folder listing, PDF page count, decode into `PageInfo`, `Book.open` | A second copy of page order |

`Book.open(pages:)` stays the gate. A protected book and a text book still refuse a `PageSource`. The catalog does not replace that gate. The app builds a `PageSource` from a catalog only after `open` returns.

`BookFormat.imageFolder` still does not come back from `detect(in:)`. The importer uses it when the user picks a folder, then calls `catalogImageFolder`.

## Open questions

These are product choices. This note does not pick them.

- A PDF may be a comic or a text book. `BookFormat.pdf` allows both kinds. The plan uses a page catalog for comics and leaves a text PDF view for later. The importer's choice of `BookKind` is still open.
- An EPUB whose OPF rendition is `.unknown` can be opened as a comic catalog or as text. The header bytes do not say which.
- A fixed-layout EPUB can mix image pages and XHTML pages. `catalogFixedLayout` drops the non-image spine items. Whether those items are pages is open. The plan treats mixed renditions as later work.
- An image file whose name starts with `.` passes the extension filter. Whether a dotfile is a page is open. `__MACOSX/` and `ComicInfo.xml` are archive machinery, so they are not pages.
