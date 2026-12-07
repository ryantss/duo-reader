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
    public static let detectionPrefixLength = 512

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
            let format: BookFormat = isStoredEPUB(data) ? .epub : .cbz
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

/// Palm database whose type and creator are `BOOK` / `MOBI` at offset 60.
/// File version 8 and above is KF8, stored here as `.azw3`.
private func sniffMOBI(_ data: Data) -> FormatDetection? {
    guard data.count >= 68, data.subdata(in: 60..<68) == bookMobi else { return nil }
    guard let recordCount = readUInt16BE(data, 76), recordCount > 0,
          let recordOffset = readUInt32BE(data, 78) else {
        return FormatDetection(format: .mobi, drm: nil)
    }
    let record = Int(recordOffset)
    guard let encryption = readUInt16BE(data, record + 12) else {
        return FormatDetection(format: .mobi, drm: nil)
    }
    let drm: DRMState = encryption == 0 ? .none : .protected
    let headerStart = record + 16
    let headerEnd = headerStart + mobiHeader.count
    guard headerEnd <= data.count, data.subdata(in: headerStart..<headerEnd) == mobiHeader,
          let version = readUInt32BE(data, record + 36) else {
        return FormatDetection(format: .mobi, drm: drm)
    }
    let format: BookFormat = version >= 8 ? .azw3 : .mobi
    return FormatDetection(format: format, drm: drm)
}

private func isUSTAR(_ data: Data) -> Bool {
    let start = 257
    let end = start + 5
    guard data.count >= end else { return false }
    return data.subdata(in: start..<end) == Data("ustar".utf8)
}

private func hasPrefix(_ data: Data, _ prefix: Data) -> Bool {
    data.count >= prefix.count && data.subdata(in: 0..<prefix.count) == prefix
}

private func readUInt16LE(_ data: Data, _ offset: Int) -> UInt16? {
    guard offset >= 0, offset + 2 <= data.count else { return nil }
    return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
}

private func readUInt16BE(_ data: Data, _ offset: Int) -> UInt16? {
    guard offset >= 0, offset + 2 <= data.count else { return nil }
    return (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
}

private func readUInt32BE(_ data: Data, _ offset: Int) -> UInt32? {
    guard offset >= 0, offset + 4 <= data.count else { return nil }
    return (UInt32(data[offset]) << 24)
        | (UInt32(data[offset + 1]) << 16)
        | (UInt32(data[offset + 2]) << 8)
        | UInt32(data[offset + 3])
}
