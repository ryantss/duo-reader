@testable import DuoReaderCore
import XCTest

final class PageCatalogTests: XCTestCase {
    func testArchiveOrderSkipsJunkAndKeepsImageExtensions() throws {
        let members = [
            ArchiveMember(name: "page10.jpg", isDirectory: false),
            ArchiveMember(name: "ComicInfo.jpg", isDirectory: false),
            ArchiveMember(name: "readme.txt", isDirectory: false),
            ArchiveMember(name: "__MACOSX/page0.jpg", isDirectory: false),
            ArchiveMember(name: "chapters/", isDirectory: true),
            ArchiveMember(name: "ComicInfo.xml", isDirectory: false),
            ArchiveMember(name: "nested/ページ.png", isDirectory: false),
            ArchiveMember(name: "page2.JPG", isDirectory: false),
            ArchiveMember(name: ".secret.png", isDirectory: false),
            ArchiveMember(name: "._page1.jpg", isDirectory: false),
            ArchiveMember(name: "nested/._extra.png", isDirectory: false),
            ArchiveMember(name: "page1.jpg", isDirectory: false),
            ArchiveMember(name: "dir\\page3.webp", isDirectory: false),
        ]
        let catalog = try catalogArchive(format: .cbz, members: members)
        XCTAssertEqual(catalog.pageCount, 7)
        XCTAssertEqual(catalog.slots.map(\.location), [
            .archive(name: ".secret.png"),
            .archive(name: "ComicInfo.jpg"),
            .archive(name: "dir/page3.webp"),
            .archive(name: "nested/ページ.png"),
            .archive(name: "page1.jpg"),
            .archive(name: "page2.JPG"),
            .archive(name: "page10.jpg"),
        ])
        XCTAssertEqual(catalog.slots.map(\.index.value), Array(0..<7))
    }

    func testEqualNamesKeepTheEarlierArchiveOrder() throws {
        let members = [
            ArchiveMember(name: "a.jpg", isDirectory: false),
            ArchiveMember(name: "A.JPG", isDirectory: false),
        ]
        let catalog = try catalogArchive(format: .cbr, members: members)
        XCTAssertEqual(catalog.slots.map(\.location), [
            .archive(name: "a.jpg"),
            .archive(name: "A.JPG"),
        ])
    }

    func testNonArchiveFormatIsRejectedAndEmptyArchivesHaveNoPages() {
        XCTAssertThrowsError(try catalogArchive(format: .pdf, members: [])) { error in
            XCTAssertEqual(error as? CatalogError, .notAComicContainer(.pdf))
        }
        XCTAssertThrowsError(try catalogArchive(
            format: .cb7,
            members: [ArchiveMember(name: "readme.txt", isDirectory: false)]
        )) { error in
            XCTAssertEqual(error as? CatalogError, .noPages)
        }
    }

    func testImageFolderDropsUnsafeNamesAndUsesTheDirectory() throws {
        let catalog = try catalogImageFolder(
            directory: fileRef("comics/demo"),
            names: ["page10.png", "../escape.png", "/tmp/abs.jpg", "page2.png", "notes.txt", ".hidden.jpg", "._hidden.jpg"]
        )
        XCTAssertEqual(catalog.format, .imageFolder)
        XCTAssertEqual(catalog.slots.map(\.location), [
            .file(fileRef("comics/demo/.hidden.jpg")),
            .file(fileRef("comics/demo/page2.png")),
            .file(fileRef("comics/demo/page10.png")),
        ])
    }

    func testPDFCatalogNumbersPagesFromZero() throws {
        let catalog = try catalogPDF(pageCount: 3)
        XCTAssertEqual(catalog.slots.map(\.location), [
            .pdf(page(0)),
            .pdf(page(1)),
            .pdf(page(2)),
        ])
        XCTAssertThrowsError(try catalogPDF(pageCount: 0)) { error in
            XCTAssertEqual(error as? CatalogError, .noPages)
        }
    }

    func testRenditionAndSpineKeepImageHrefsInSpineOrder() throws {
        let fixed = """
        <package>
          <meta property="rendition:layout">pre-paginated</meta>
          <item id="z" href="images/z-last.jpg"/>
          <item id="nav" href="nav.xhtml"/>
          <item id="a" href="images/a-first.PNG"/>
          <itemref idref="z"/>
          <itemref idref="nav"/>
          <itemref idref="a"/>
        </package>
        """
        XCTAssertEqual(epubRendition(opfXML: fixed), .fixedLayout)
        XCTAssertEqual(epubRendition(opfXML: "<meta property=\"rendition:layout\">reflowable</meta>"), .reflowable)
        XCTAssertEqual(epubRendition(opfXML: "<package></package>"), .unknown)
        let titled = """
        <metadata>
          <dc:title>A pre-paginated story</dc:title>
          <meta property="rendition:layout">reflowable</meta>
        </metadata>
        """
        XCTAssertEqual(epubRendition(opfXML: titled), .reflowable)
        let prefixed = """
        <opf:package>
          <opf:manifest>
            <opf:item id="z" href="images/z.jpg" media-type="image/jpeg"/>
            <opf:item id="a" href="images/a.jpg" media-type="image/jpeg"/>
          </opf:manifest>
          <opf:spine>
            <opf:itemref idref="a"/>
            <opf:itemref idref="z"/>
          </opf:spine>
        </opf:package>
        """
        XCTAssertEqual(epubSpineHrefs(opfXML: prefixed), ["images/a.jpg", "images/z.jpg"])
        let catalog = try catalogFixedLayout(spineHrefs: epubSpineHrefs(opfXML: fixed))
        XCTAssertEqual(catalog.slots.map(\.location), [
            .archive(name: "images/z-last.jpg"),
            .archive(name: "images/a-first.PNG"),
        ])
        XCTAssertThrowsError(try catalogFixedLayout(spineHrefs: ["nav.xhtml"])) { error in
            XCTAssertEqual(error as? CatalogError, .noPages)
        }
    }

    func testEpubPathsResolveAgainstThePackage() {
        XCTAssertEqual(
            epubPackagePath(containerXML: "<rootfile full-path=\"OEBPS/content.opf\" media-type=\"a\"/>"),
            "OEBPS/content.opf"
        )
        XCTAssertNil(epubPackagePath(containerXML: "<rootfile full-path=\"../secret.opf\"/>"))
        XCTAssertEqual(
            resolveEpubHref(opfPath: "OEBPS/content.opf", href: "images/a%20b.jpg"),
            "OEBPS/images/a b.jpg"
        )
        XCTAssertEqual(
            resolveEpubHref(opfPath: "OEBPS/content.opf", href: "../page.jpg"),
            "page.jpg"
        )
        XCTAssertNil(resolveEpubHref(opfPath: "OEBPS/content.opf", href: "../../page.jpg"))
    }

    func testNeighbourWindowLoadsOnlyEnteringPages() {
        var loaded: [Int] = []
        var cache = NeighbourCache<Int>()
        let first = cache.prepare(current: 0, pageCount: 10) { index in
            loaded.append(index)
            return index
        }
        XCTAssertEqual(first, 0)
        XCTAssertEqual(loaded, [0, 1])
        loaded.removeAll()
        _ = cache.prepare(current: 1, pageCount: 10) { index in
            loaded.append(index)
            return index
        }
        XCTAssertEqual(loaded, [2])
        loaded.removeAll()
        _ = cache.prepare(current: 4, pageCount: 10) { index in
            loaded.append(index)
            return index
        }
        XCTAssertEqual(loaded, [3, 4, 5])
        loaded.removeAll()
        _ = cache.prepare(current: 0, pageCount: 10) { index in
            loaded.append(index)
            return index
        }
        XCTAssertEqual(loaded, [0, 1])
        XCTAssertEqual(PageWindow.indexes(current: 9, pageCount: 10), [8, 9])
        XCTAssertTrue(PageWindow.indexes(current: -1, pageCount: 10).isEmpty)
    }
}
