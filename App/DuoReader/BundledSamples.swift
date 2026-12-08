import Foundation

enum BundledSamples {
    static func url(resource: String, ext: String?) -> URL? {
        if let url = Bundle.main.url(forResource: resource, withExtension: ext, subdirectory: "Fixtures") {
            return url
        }
        if let url = Bundle.main.url(forResource: resource, withExtension: ext) {
            return url
        }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("Fixtures") else { return nil }
        let url = root.appendingPathComponent(ext.map { "\(resource).\($0)" } ?? resource)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

enum FixtureLaunch {
    static var requested: Bool {
        CommandLine.arguments.contains("--fixture")
    }

    static var demoPages: Bool {
        CommandLine.arguments.contains("--demo-pages")
    }

    static func url() -> URL? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--fixture"), index + 1 < args.count else { return nil }
        switch args[index + 1] {
        case "cbz":
            return BundledSamples.url(resource: "screen", ext: "cbz")
        case "cbr":
            return BundledSamples.url(resource: "screen", ext: "cbr")
        case "cb7":
            return BundledSamples.url(resource: "screen", ext: "cb7")
        case "cbt":
            return BundledSamples.url(resource: "screen", ext: "cbt")
        case "pdf":
            return BundledSamples.url(resource: "screen", ext: "pdf")
        case "epub":
            return BundledSamples.url(resource: "screen", ext: "epub")
        case "folder":
            return BundledSamples.url(resource: "screen-folder", ext: nil)
        default:
            return nil
        }
    }
}
