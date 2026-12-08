import Foundation

public func fixedLayoutCatalog(in container: some ComicContainer) throws -> PageCatalog {
    guard container.format == .epub else { throw EpubError.damaged }
    let members = try container.members()
    guard let containerXML = try text(named: "META-INF/container.xml", in: container, members: members),
          let opfPath = epubPackagePath(containerXML: containerXML),
          let opf = try text(named: opfPath, in: container, members: members) else {
        throw EpubError.damaged
    }
    let rendition = epubRendition(opfXML: opf)
    guard rendition == .fixedLayout else { throw EpubError.notFixedLayout(rendition) }
    let hrefs = epubSpineHrefs(opfXML: opf).compactMap { resolveEpubHref(opfPath: opfPath, href: $0) }
    return try catalogFixedLayout(spineHrefs: hrefs)
}

private func text(named name: String, in container: some ComicContainer, members: [ArchiveMember]) throws -> String? {
    let match = members.first { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
    guard let match else { return nil }
    let data = try container.contents(named: match.name)
    guard let text = String(data: data, encoding: .utf8) else { throw EpubError.damaged }
    return text
}
