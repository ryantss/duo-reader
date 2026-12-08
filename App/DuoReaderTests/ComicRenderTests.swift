import CoreGraphics
import DuoReaderCore
import ImageIO
import UIKit
import XCTest

@testable import DuoReader

@MainActor
final class ComicRenderTests: XCTestCase {
    func testEachScreenFixtureOpensAPageWithinThePixelCap() throws {
        let samples = [
            ("screen", "cbz", 3),
            ("screen", "cbr", 2),
            ("screen", "cb7", 2),
            ("screen", "cbt", 4),
            ("screen", "pdf", 2),
            ("screen", "epub", 2)
        ]
        for (resource, ext, count) in samples {
            let url = try XCTUnwrap(BundledSamples.url(resource: resource, ext: ext))
            let comic = try OpenedComic.open(url: url)
            XCTAssertEqual(comic.catalog.pageCount, count, ext)
            let image = try comic.image(for: comic.catalog.slots[0], maxPixel: 64)
            let info = try comic.pageInfo(at: 0, maxPixel: 64)
            XCTAssertLessThanOrEqual(image.width, 64, ext)
            XCTAssertLessThanOrEqual(image.height, 64, ext)
            XCTAssertGreaterThan(image.width, 8, ext)
            XCTAssertNotEqual(info.role, .cover, ext)
            XCTAssertEqual(info.pixelSize.width, image.width, ext)
            XCTAssertEqual(info.pixelSize.height, image.height, ext)
        }
        let folder = try XCTUnwrap(BundledSamples.url(resource: "screen-folder", ext: nil))
        let openedFolder = try OpenedComic.open(url: folder)
        XCTAssertEqual(openedFolder.catalog.pageCount, 3)
        let page = try openedFolder.image(for: openedFolder.catalog.slots[0], maxPixel: 128)
        XCTAssertLessThanOrEqual(max(page.width, page.height), 128)
    }

    func testWebPAndHEICFromTheMixedArchiveDecode() throws {
        let url = try XCTUnwrap(BundledSamples.url(resource: "mixed", ext: "cbz"))
        let archive = try ComicArchive.open(url: url)
        let webp = try OpenedComic.downsample(archive.contents(named: "photos/cover.webp"), maxPixel: 96)
        let heic = try OpenedComic.downsample(archive.contents(named: "photos/still.heic"), maxPixel: 96)
        XCTAssertLessThanOrEqual(max(webp.width, webp.height), 96)
        XCTAssertLessThanOrEqual(max(heic.width, heic.height), 96)
        XCTAssertGreaterThan(webp.width, 8)
        XCTAssertGreaterThan(heic.width, 8)
    }

    func testDownsampleShrinksALargeBitmap() throws {
        let context = CGContext(
            data: nil,
            width: 2400,
            height: 1600,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        let source = try XCTUnwrap(context?.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, source, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let image = try OpenedComic.downsample(data as Data, maxPixel: 512)
        XCTAssertLessThanOrEqual(image.width, 512)
        XCTAssertLessThanOrEqual(image.height, 512)
        XCTAssertGreaterThan(image.width, 100)
    }

    func testReaderReportsAMissingFile() {
        let model = ReaderModel(url: nil)
        XCTAssertEqual(model.status, "Could not open this book.")
        XCTAssertNil(model.image)
    }
}
