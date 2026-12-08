import Foundation

/// Container kind of a book file.
///
/// `imageFolder` is a directory of images, so `detect(in:)` never returns it.
/// Fixed-layout EPUB is `.epub` with `BookKind.comic`. The header bytes do not
/// say whether an EPUB reflows.
public enum BookFormat: String, Sendable, Hashable, CaseIterable {
    case cbz
    case cbr
    case cb7
    case cbt
    case pdf
    case epub
    case mobi
    case azw3
    case imageFolder

    /// Kinds a book of this format is allowed to have.
    public var allowedKinds: Set<BookKind> {
        switch self {
        case .cbz, .cbr, .cb7, .cbt, .imageFolder:
            return [.comic]
        case .mobi, .azw3:
            return [.text]
        case .pdf, .epub:
            return [.comic, .text]
        }
    }

    /// How many leading bytes `detect(in:)` needs in order to recognise every format it knows.
    ///
    /// A PalmDB record list of a few hundred entries, which is normal for MOBI, starts at
    /// byte 78 and is 8 bytes per record. Record 0 (encryption, the MOBI header, and EXTH)
    /// begins after that list. 512 bytes ends inside the list, so it cannot see AZW3 or DRM.
    /// This length covers 400 record-list entries plus 8 KiB of record 0.
    public static let detectionPrefixLength = 78 + (400 * 8) + 8192

    /// Recognises a format from file bytes. The file name is not an input.
    ///
    /// DRM is reported only when the header carries a flag this detector understands
    /// (MOBI encryption). Other formats come back with `drm == .none` because their
    /// headers do not carry that flag. A short MOBI header leaves `drm` nil.
    public static func detect(in data: Data) -> FormatDetection? {
        if hasPrefix(data, pdfMagic) {
            return FormatDetection(format: .pdf, drm: DRMState.none)
        }
        if hasPrefix(data, rarMagic) {
            return FormatDetection(format: .cbr, drm: DRMState.none)
        }
        if hasPrefix(data, sevenZipMagic) {
            return FormatDetection(format: .cb7, drm: DRMState.none)
        }
        if hasPrefix(data, zipLocal) || hasPrefix(data, zipEmpty) || hasPrefix(data, zipSpanned) {
            guard let format = classifyZip(data) else { return nil }
            return FormatDetection(format: format, drm: DRMState.none)
        }
        if let mobi = sniffMOBI(data) {
            return mobi
        }
        if isUSTAR(data) {
            return FormatDetection(format: .cbt, drm: DRMState.none)
        }
        return nil
    }
}

public enum BookKind: String, Sendable, Hashable {
    case comic
    case text
}

public enum DRMState: String, Sendable, Hashable {
    /// No protection flag. Spell this `DRMState.none` when the value is optional:
    /// a bare `.none` is `Optional.none`.
    case none
    case protected
}

public struct FormatDetection: Equatable, Sendable {
    public let format: BookFormat
    public let drm: DRMState?

    public init(format: BookFormat, drm: DRMState?) {
        self.format = format
        self.drm = drm
    }
}

private let pdfMagic = Data("%PDF".utf8)
private let rarMagic = Data([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07])
private let sevenZipMagic = Data([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])
private let zipLocal = Data([0x50, 0x4B, 0x03, 0x04])
private let zipEmpty = Data([0x50, 0x4B, 0x05, 0x06])
private let zipSpanned = Data([0x50, 0x4B, 0x07, 0x08])
private let epubMimetype = Data("application/epub+zip".utf8)
private let bookMobi = Data("BOOKMOBI".utf8)
private let mobiHeader = Data("MOBI".utf8)

/// EPUB Open Container Format: the first ZIP entry is an uncompressed file named `mimetype`
/// whose contents are `application/epub+zip`.
private func isStoredEPUB(_ data: Data) -> Bool {
    guard hasPrefix(data, zipLocal) else { return false }
    guard let compression = readUInt16LE(data, 8),
          let nameLength = readUInt16LE(data, 26),
          let extraLength = readUInt16LE(data, 28) else {
        return false
    }
    let nameStart = 30
    let nameEnd = nameStart + Int(nameLength)
    let payloadStart = nameEnd + Int(extraLength)
    guard nameEnd <= data.count, payloadStart <= data.count else { return false }
    guard compression == 0 else { return false }
    guard data.subdata(in: nameStart..<nameEnd) == Data("mimetype".utf8) else { return false }
    let payloadEnd = payloadStart + epubMimetype.count
    guard payloadEnd <= data.count else { return false }
    return data.subdata(in: payloadStart..<payloadEnd) == epubMimetype
}

private let imageExtensions: Set<String> = [
    "avif", "bmp", "gif", "heic", "heif", "jpeg", "jpg", "jxl", "png", "tif", "tiff", "webp"
]
private let officeMimetypePrefix = Data("application/vnd.openxmlformats-officedocument".utf8)

/// A ZIP is an EPUB only when the OCF stored `mimetype` entry says so.
/// It is a CBZ only when it contains an image entry and is not an Office document.
/// Empty archives, docx, and other zips are not comics.
private func classifyZip(_ data: Data) -> BookFormat? {
    if isStoredEPUB(data) {
        return .epub
    }
    var offset = 0
    var sawImage = false
    var sawOffice = false
    var entries = 0
    while entries < 64, offset + 30 <= data.count, hasPrefix(data, zipLocal, at: offset) {
        guard let flags = readUInt16LE(data, offset + 6),
              let compression = readUInt16LE(data, offset + 8),
              let compressedSize = readUInt32LE(data, offset + 18),
              let nameLength = readUInt16LE(data, offset + 26),
              let extraLength = readUInt16LE(data, offset + 28) else {
            break
        }
        let nameStart = offset + 30
        let nameEnd = nameStart + Int(nameLength)
        let payloadStart = nameEnd + Int(extraLength)
        guard nameEnd <= data.count, payloadStart <= data.count else { break }
        let name = String(decoding: data.subdata(in: nameStart..<nameEnd), as: UTF8.self)
        if isOfficeZipEntry(name) {
            sawOffice = true
        }
        if isImageZipEntry(name) {
            sawImage = true
        }
        if name == "mimetype", compression == 0 {
            let payloadEnd = min(payloadStart + officeMimetypePrefix.count, data.count)
            if payloadEnd > payloadStart,
               data.subdata(in: payloadStart..<payloadEnd) == officeMimetypePrefix {
                sawOffice = true
            }
        }
        entries += 1
        if flags & 0x0008 != 0, compressedSize == 0 {
            break
        }
        let next = payloadStart + Int(compressedSize)
        if next <= offset { break }
        offset = next
    }
    if sawOffice || !sawImage {
        return nil
    }
    return .cbz
}

extension BookFormat {
    /// A file whose last path component has an image extension this reader can store.
    /// Directory names and extension-less names are not images. Leading dots are not special.
    public static func isImageEntryName(_ name: String) -> Bool {
        if name.hasSuffix("/") { return false }
        guard let dot = name.lastIndex(of: ".") else { return false }
        let leafStart = name.lastIndex(of: "/").map { name.index(after: $0) } ?? name.startIndex
        if dot < leafStart { return false }
        let ext = name[name.index(after: dot)...].lowercased()
        return imageExtensions.contains(ext)
    }
}

private func isImageZipEntry(_ name: String) -> Bool {
    BookFormat.isImageEntryName(name)
}

private func isOfficeZipEntry(_ name: String) -> Bool {
    let lower = name.lowercased()
    if lower == "[content_types].xml" || lower.hasSuffix("/[content_types].xml") {
        return true
    }
    if lower.hasPrefix("word/") || lower.contains("/word/") {
        return true
    }
    return false
}

/// Palm database whose type and creator are `BOOK` / `MOBI` at offset 60.
///
/// The record list starts at byte 78. Each entry is 8 bytes: a big-endian file offset
/// and a 4-byte id. Record 0 is the first entry's offset, which sits after the list
/// once a book has more than a handful of records. KF8 is file version 8 or higher,
/// or an EXTH record of type 121 (the KF8 boundary) in an older header.
private func sniffMOBI(_ data: Data) -> FormatDetection? {
    guard data.count >= 68, data.subdata(in: 60..<68) == bookMobi else { return nil }
    guard let recordCount = readUInt16BE(data, 76), recordCount > 0 else {
        return FormatDetection(format: .mobi, drm: nil)
    }
    let listStart = 78
    let listEnd = listStart + Int(recordCount) * 8
    guard listEnd <= data.count, let recordOffset = readUInt32BE(data, listStart) else {
        return FormatDetection(format: .mobi, drm: nil)
    }
    let record = Int(recordOffset)
    guard record >= listEnd else {
        return FormatDetection(format: .mobi, drm: nil)
    }
    guard let encryption = readUInt16BE(data, record + 12) else {
        return FormatDetection(format: .mobi, drm: nil)
    }
    let drm: DRMState = encryption == 0 ? DRMState.none : .protected
    let headerStart = record + 16
    let headerEnd = headerStart + mobiHeader.count
    guard headerEnd <= data.count, data.subdata(in: headerStart..<headerEnd) == mobiHeader,
          let version = readUInt32BE(data, record + 36) else {
        return FormatDetection(format: .mobi, drm: drm)
    }
    let kf8 = version >= 8 || hasEXTHType121(data, record: record)
    let format: BookFormat = kf8 ? .azw3 : .mobi
    return FormatDetection(format: format, drm: drm)
}

/// EXTH follows the MOBI header. Record type 121 is the KF8 boundary.
private func hasEXTHType121(_ data: Data, record: Int) -> Bool {
    guard let headerLength = readUInt32BE(data, record + 20) else { return false }
    let length = Int(headerLength)
    guard length >= 24, length < 1_048_576 else { return false }
    let exth = record + 16 + length
    guard exth + 12 <= data.count, data.subdata(in: exth..<(exth + 4)) == Data("EXTH".utf8),
          let exthLength = readUInt32BE(data, exth + 4),
          let count = readUInt32BE(data, exth + 8) else {
        return false
    }
    let limit = min(exth + Int(exthLength), data.count)
    var cursor = exth + 12
    var seen = 0
    while seen < Int(count), cursor + 8 <= limit {
        guard let type = readUInt32BE(data, cursor),
              let recordLength = readUInt32BE(data, cursor + 4),
              recordLength >= 8 else {
            return false
        }
        if type == 121 {
            return true
        }
        let next = cursor + Int(recordLength)
        if next <= cursor { return false }
        cursor = next
        seen += 1
    }
    return false
}

private func isUSTAR(_ data: Data) -> Bool {
    let start = 257
    let end = start + 5
    guard data.count >= end else { return false }
    return data.subdata(in: start..<end) == Data("ustar".utf8)
}

private func hasPrefix(_ data: Data, _ prefix: Data, at offset: Int = 0) -> Bool {
    offset >= 0 && offset + prefix.count <= data.count
        && data.subdata(in: offset..<(offset + prefix.count)) == prefix
}

private func readUInt16LE(_ data: Data, _ offset: Int) -> UInt16? {
    guard offset >= 0, offset + 2 <= data.count else { return nil }
    return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
}

private func readUInt16BE(_ data: Data, _ offset: Int) -> UInt16? {
    guard offset >= 0, offset + 2 <= data.count else { return nil }
    return (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
}

private func readUInt32LE(_ data: Data, _ offset: Int) -> UInt32? {
    guard offset >= 0, offset + 4 <= data.count else { return nil }
    return UInt32(data[offset])
        | (UInt32(data[offset + 1]) << 8)
        | (UInt32(data[offset + 2]) << 16)
        | (UInt32(data[offset + 3]) << 24)
}

private func readUInt32BE(_ data: Data, _ offset: Int) -> UInt32? {
    guard offset >= 0, offset + 4 <= data.count else { return nil }
    return (UInt32(data[offset]) << 24)
        | (UInt32(data[offset + 1]) << 16)
        | (UInt32(data[offset + 2]) << 8)
        | UInt32(data[offset + 3])
}
