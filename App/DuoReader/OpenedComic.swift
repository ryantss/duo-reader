import CoreGraphics
import DuoReaderCore
import Foundation
import ImageIO
import PDFKit
import UIKit

final class OpenedComic: @unchecked Sendable {
    let catalog: PageCatalog
    private let container: (any ComicContainer)?
    private let root: URL?
    private let pdf: PDFDocument?
    /// PDFKit is not safe to use from two threads. Open and draw share this queue.
    private static let pdfQueue = DispatchQueue(label: "duoreader.pdf")

    init(catalog: PageCatalog, container: (any ComicContainer)?, root: URL?, pdf: PDFDocument?) {
        self.catalog = catalog
        self.container = container
        self.root = root
        self.pdf = pdf
    }

    static func open(url: URL) throws -> OpenedComic {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw ArchiveError.unreadable
        }
        if isDirectory.boolValue {
            return try openFolder(url)
        }
        let prefix = try readPrefix(url)
        guard let detection = BookFormat.detect(in: prefix) else { throw ArchiveError.unreadable }
        let opened: OpenedComic
        switch detection.format {
        case .pdf:
            guard let document = pdfQueue.sync(execute: { PDFDocument(url: url) }) else { throw ArchiveError.damaged }
            let pageCount = pdfQueue.sync { document.pageCount }
            opened = OpenedComic(
                catalog: try catalogPDF(pageCount: pageCount),
                container: nil,
                root: nil,
                pdf: document
            )
        case .epub:
            let container = try ComicArchive.open(url: url)
            opened = OpenedComic(
                catalog: try fixedLayoutCatalog(in: container),
                container: container,
                root: nil,
                pdf: nil
            )
        case .cbz, .cbr, .cb7, .cbt:
            let container = try ComicArchive.open(url: url)
            opened = OpenedComic(
                catalog: try catalogArchive(format: container.format, members: container.members()),
                container: container,
                root: nil,
                pdf: nil
            )
        case .mobi, .azw3, .imageFolder:
            throw ArchiveError.unreadable
        }
        try opened.gate(fileName: url.lastPathComponent, title: url.deletingPathExtension().lastPathComponent)
        return opened
    }

    func pageInfo(at index: Int, maxPixel: Int) throws -> PageInfo {
        guard let slot = catalog.slot(at: index) else {
            throw PageSourceError.outOfRange(index: index, pageCount: catalog.pageCount)
        }
        let image = try image(for: slot, maxPixel: maxPixel)
        guard let size = PixelSize(width: image.width, height: image.height) else {
            throw ArchiveError.damaged
        }
        let role: PageRole = image.width > Int(Double(image.height) * 1.05) ? .wide : .page
        return PageInfo(index: slot.index, pixelSize: size, role: role)
    }

    func image(for slot: PageSlot, maxPixel: Int) throws -> CGImage {
        switch slot.location {
        case .archive(let name):
            guard let container else { throw ArchiveError.damaged }
            return try Self.downsample(container.contents(named: name), maxPixel: maxPixel)
        case .file(let ref):
            guard let root else { throw ArchiveError.damaged }
            return try Self.downsample(Data(contentsOf: root.appendingPathComponent(ref.relativePath)), maxPixel: maxPixel)
        case .pdf(let index):
            return try Self.pdfQueue.sync {
                guard let pdf, let page = pdf.page(at: index.value) else { throw ArchiveError.damaged }
                return try Self.render(page, maxPixel: maxPixel)
            }
        }
    }

    static func downsample(_ data: Data, maxPixel: Int) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ArchiveError.damaged }
        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixel),
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ArchiveError.damaged
        }
        return image
    }

    private static func openFolder(_ url: URL) throws -> OpenedComic {
        guard let directory = FileRef(".") else { throw ArchiveError.unreadable }
        let opened = OpenedComic(
            catalog: try catalogImageFolder(directory: directory, names: relativeNames(in: url)),
            container: nil,
            root: url,
            pdf: nil
        )
        try opened.gate(fileName: url.lastPathComponent, title: url.lastPathComponent)
        return opened
    }

    private func gate(fileName: String, title: String) throws {
        guard let file = FileRef(fileName) else { throw ArchiveError.unreadable }
        let book = try Book(
            title: title.isEmpty ? "Book" : title,
            format: catalog.format,
            kind: .comic,
            file: file
        )
        _ = try book.open(pages: CatalogPageSource(catalog: catalog))
    }

    private static func render(_ page: PDFPage, maxPixel: Int) throws -> CGImage {
        let box = page.bounds(for: .mediaBox)
        let longest = max(box.width, box.height)
        let scale = longest > 0 ? min(1, CGFloat(maxPixel) / longest) : 1
        let size = CGSize(width: max(1, box.width * scale), height: max(1, box.height * scale))
        guard let image = page.thumbnail(of: size, for: .mediaBox).cgImage else { throw ArchiveError.damaged }
        return image
    }

    private static func readPrefix(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: BookFormat.detectionPrefixLength) ?? Data()
    }

    private static func relativeNames(in root: URL) -> [String] {
        let rootURL = root.standardizedFileURL
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsPackageDescendants]
        ) else { return [] }
        var names: [String] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let path = url.standardizedFileURL.path
            let prefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
            guard path.hasPrefix(prefix) else { continue }
            names.append(String(path.dropFirst(prefix.count)))
        }
        return names
    }
}

private struct CatalogPageSource: PageSource {
    let catalog: PageCatalog

    var pageCount: Int { catalog.pageCount }

    func pageInfo(at index: Int) async throws -> PageInfo {
        guard catalog.slot(at: index) != nil,
              let pageIndex = PageIndex(index),
              let size = PixelSize(width: 1, height: 1) else {
            throw PageSourceError.outOfRange(index: index, pageCount: catalog.pageCount)
        }
        return PageInfo(index: pageIndex, pixelSize: size, role: .page)
    }
}
