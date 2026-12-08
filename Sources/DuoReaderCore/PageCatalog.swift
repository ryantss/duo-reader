import Foundation

public struct ArchiveMember: Equatable, Sendable {
    public let name: String
    public let isDirectory: Bool

    public init(name: String, isDirectory: Bool) {
        self.name = name
        self.isDirectory = isDirectory
    }
}

public enum PageLocation: Equatable, Sendable {
    case archive(name: String)
    case file(FileRef)
    case pdf(PageIndex)
}

public struct PageSlot: Equatable, Sendable {
    public let index: PageIndex
    public let location: PageLocation

    public init(index: PageIndex, location: PageLocation) {
        self.index = index
        self.location = location
    }
}

public struct PageCatalog: Equatable, Sendable {
    public let format: BookFormat
    public let slots: [PageSlot]

    public var pageCount: Int { slots.count }

    public init(format: BookFormat, slots: [PageSlot]) {
        self.format = format
        self.slots = slots
    }

    public func slot(at index: Int) -> PageSlot? {
        slots.indices.contains(index) ? slots[index] : nil
    }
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

public enum EpubError: Error, Equatable, Sendable {
    case damaged
    case notFixedLayout(EpubRendition)
}

private let archiveFormats: Set<BookFormat> = [.cbz, .cbr, .cb7, .cbt]

public func catalogArchive(format: BookFormat, members: [ArchiveMember]) throws -> PageCatalog {
    guard archiveFormats.contains(format) else {
        throw CatalogError.notAComicContainer(format)
    }
    let pages = orderedPages(members.enumerated().compactMap { offset, member in
        guard !member.isDirectory else { return nil }
        let name = normalizedArchiveName(member.name)
        guard isComicPageName(name) else { return nil }
        return (offset, name, PageLocation.archive(name: name))
    })
    guard !pages.isEmpty else { throw CatalogError.noPages }
    return PageCatalog(format: format, slots: pages)
}

public func catalogImageFolder(directory: FileRef, names: [String]) throws -> PageCatalog {
    let pages = orderedPages(names.enumerated().compactMap { offset, rawName in
        let name = rawName.replacingOccurrences(of: "\\", with: "/")
        guard isComicPageName(name) else { return nil }
        let combined = directory.relativePath == "." ? name : directory.relativePath + "/" + name
        guard let ref = FileRef(combined) else { return nil }
        return (offset, name, PageLocation.file(ref))
    })
    guard !pages.isEmpty else { throw CatalogError.noPages }
    return PageCatalog(format: .imageFolder, slots: pages)
}

public func catalogPDF(pageCount: Int) throws -> PageCatalog {
    guard pageCount >= 1 else { throw CatalogError.noPages }
    var slots: [PageSlot] = []
    slots.reserveCapacity(pageCount)
    for offset in 0..<pageCount {
        guard let index = PageIndex(offset) else { throw CatalogError.noPages }
        slots.append(PageSlot(index: index, location: .pdf(index)))
    }
    return PageCatalog(format: .pdf, slots: slots)
}

public func epubRendition(opfXML: String) -> EpubRendition {
    for tag in tags(named: "meta", in: opfXML) {
        let property = attribute("property", in: tag)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard property == "rendition:layout" else { continue }
        return classifyLayout(metaLayoutValue(tag, in: opfXML))
    }
    return .unknown
}

public func epubSpineHrefs(opfXML: String) -> [String] {
    let manifest = manifestHrefs(opfXML)
    return itemRefs(opfXML).compactMap { manifest[$0] }
}

public func epubPackagePath(containerXML: String) -> String? {
    guard let range = containerXML.range(of: "full-path=\"") else { return nil }
    let rest = containerXML[range.upperBound...]
    guard let end = rest.firstIndex(of: "\"") else { return nil }
    let path = String(rest[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("..") else { return nil }
    return path
}

public func resolveEpubHref(opfPath: String, href: String) -> String? {
    let decoded = href.removingPercentEncoding ?? href
    guard !decoded.isEmpty, !decoded.hasPrefix("/"), !decoded.hasPrefix("#") else { return nil }
    let base = (opfPath as NSString).deletingLastPathComponent
    let relative = base.isEmpty ? decoded : base + "/" + decoded
    let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    var stack: [String] = []
    for part in parts {
        if part.isEmpty || part == "." { continue }
        if part == ".." {
            guard !stack.isEmpty else { return nil }
            stack.removeLast()
            continue
        }
        stack.append(part)
    }
    guard !stack.isEmpty else { return nil }
    return stack.joined(separator: "/")
}

public func catalogFixedLayout(spineHrefs: [String]) throws -> PageCatalog {
    var slots: [PageSlot] = []
    for href in spineHrefs {
        guard BookFormat.isImageEntryName(href) else { continue }
        guard let index = PageIndex(slots.count) else { continue }
        slots.append(PageSlot(index: index, location: .archive(name: href)))
    }
    guard !slots.isEmpty else { throw CatalogError.noPages }
    return PageCatalog(format: .epub, slots: slots)
}

private func orderedPages(
    _ pages: [(offset: Int, name: String, location: PageLocation)]
) -> [PageSlot] {
    let sorted = pages.sorted { lhs, rhs in
        NaturalOrder.comesBefore(lhs: lhs.name, lhsIndex: lhs.offset, rhs: rhs.name, rhsIndex: rhs.offset)
    }
    return sorted.enumerated().compactMap { offset, page in
        guard let index = PageIndex(offset) else { return nil }
        return PageSlot(index: index, location: page.location)
    }
}

func normalizedArchiveName(_ name: String) -> String {
    name.replacingOccurrences(of: "\\", with: "/")
}

func isComicPageName(_ name: String) -> Bool {
    if name.isEmpty || name.hasSuffix("/") { return false }
    let parts = name.split(separator: "/").map(String.init)
    if parts.contains("__MACOSX") { return false }
    if parts.last?.hasPrefix("._") == true { return false }
    if parts.last?.compare("ComicInfo.xml", options: .caseInsensitive) == .orderedSame {
        return false
    }
    return BookFormat.isImageEntryName(name)
}

private func manifestHrefs(_ xml: String) -> [String: String] {
    var hrefs: [String: String] = [:]
    for tag in tags(named: "item", in: xml) {
        guard let id = attribute("id", in: tag), let href = attribute("href", in: tag) else { continue }
        hrefs[id] = href
    }
    return hrefs
}

private func itemRefs(_ xml: String) -> [String] {
    tags(named: "itemref", in: xml).compactMap { attribute("idref", in: $0) }
}

private func classifyLayout(_ value: String?) -> EpubRendition {
    switch value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "pre-paginated":
        return .fixedLayout
    case "reflowable":
        return .reflowable
    default:
        return .unknown
    }
}

private func metaLayoutValue(_ tag: String, in xml: String) -> String? {
    if let content = attribute("content", in: tag) { return content }
    guard tag.hasSuffix(">"), !tag.hasSuffix("/>"), let range = xml.range(of: tag) else { return nil }
    let rest = xml[range.upperBound...]
    guard let end = rest.firstIndex(of: "<") else { return nil }
    let text = rest[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : String(text)
}

private func tags(named name: String, in xml: String) -> [String] {
    var found: [String] = []
    var search = xml.startIndex
    while search < xml.endIndex {
        guard let open = xml.range(of: "<", range: search..<xml.endIndex) else { break }
        var index = open.upperBound
        if index < xml.endIndex {
            let marker = xml[index]
            if marker == "/" || marker == "!" || marker == "?" {
                search = xml.index(after: index)
                continue
            }
        }
        let nameStart = index
        while index < xml.endIndex, isXMLNameCharacter(xml[index]) {
            index = xml.index(after: index)
        }
        let token = xml[nameStart..<index]
        let local: Substring
        if let colon = token.lastIndex(of: ":") {
            local = token[token.index(after: colon)...]
        } else {
            local = token
        }
        guard local == Substring(name) else {
            search = index < xml.endIndex ? index : xml.endIndex
            continue
        }
        guard index < xml.endIndex else { break }
        let next = xml[index]
        guard next == " " || next == "/" || next == ">" || next == "\n" || next == "\t" || next == "\r" else {
            search = index
            continue
        }
        guard let end = xml.range(of: ">", range: index..<xml.endIndex) else { break }
        found.append(String(xml[open.lowerBound..<end.upperBound]))
        search = end.upperBound
    }
    return found
}

private func isXMLNameCharacter(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || character == "_" || character == "-" || character == "." || character == ":"
}

private func attribute(_ name: String, in tag: String) -> String? {
    let patterns = ["\(name)=\"", "\(name)='"]
    for pattern in patterns {
        guard let range = tag.range(of: pattern) else { continue }
        let quote: Character = pattern.hasSuffix("\"") ? "\"" : "'"
        let rest = tag[range.upperBound...]
        guard let end = rest.firstIndex(of: quote) else { continue }
        return String(rest[..<end])
    }
    return nil
}
