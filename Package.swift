// swift-tools-version: 6.4

import Foundation
import PackageDescription

#if os(Linux)
func libstdcxxFlags() -> [String] {
    let root = "/usr/include/c++"
    let versions = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [])
        .filter { $0.first?.isNumber == true }
        .sorted()
    guard let version = versions.last else { return ["-stdlib=libstdc++"] }
    var flags = ["-stdlib=libstdc++", "-isystem", "\(root)/\(version)"]
    let triples = (try? FileManager.default.contentsOfDirectory(atPath: "/usr/include")) ?? []
    for triple in triples where triple.contains("linux-gnu") {
        let path = "/usr/include/\(triple)/c++/\(version)"
        if FileManager.default.fileExists(atPath: path) {
            flags.append(contentsOf: ["-isystem", path])
        }
    }
    return flags
}

let unrarCXXSettings: [CXXSetting] = [
    .headerSearchPath("include"),
    .headerSearchPath("upstream"),
    .define("RARDLL"),
    .define("RAR_SMP"),
    .define("_FILE_OFFSET_BITS", to: "64"),
    .define("_LARGEFILE_SOURCE"),
    .unsafeFlags(libstdcxxFlags())
]
func libstdcxxLibraryDirectory() -> String? {
    let gcc = "/usr/lib/gcc"
    guard let triples = try? FileManager.default.contentsOfDirectory(atPath: gcc) else { return nil }
    var found: [String] = []
    for triple in triples {
        let tripleRoot = "\(gcc)/\(triple)"
        guard let versions = try? FileManager.default.contentsOfDirectory(atPath: tripleRoot) else { continue }
        for version in versions where FileManager.default.fileExists(atPath: "\(tripleRoot)/\(version)/libstdc++.so") {
            found.append("\(tripleRoot)/\(version)")
        }
    }
    return found.sorted().last
}

let unrarLinkerSettings: [LinkerSetting] = [
    .unsafeFlags(
        ["-L", libstdcxxLibraryDirectory() ?? "/usr/lib/gcc", "-lstdc++", "-lpthread"]
    )
]
#else
let unrarCXXSettings: [CXXSetting] = [
    .headerSearchPath("include"),
    .headerSearchPath("upstream"),
    .define("RARDLL"),
    .define("RAR_SMP"),
    .define("_FILE_OFFSET_BITS", to: "64"),
    .define("_LARGEFILE_SOURCE")
]
let unrarLinkerSettings: [LinkerSetting] = []
#endif

let package = Package(
    name: "DuoReaderCore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .tvOS(.v17),
        .watchOS(.v10),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "DuoReaderCore", targets: ["DuoReaderCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/tsolomko/SWCompression.git", exact: "4.9.1")
    ],
    targets: [
        .target(
            name: "CZlib",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include")
            ],
            linkerSettings: [
                .linkedLibrary("z")
            ]
        ),
        .target(
            name: "CUnrar",
            exclude: [
                "upstream/arccmt.cpp",
                "upstream/blake2s_sse.cpp",
                "upstream/blake2sp.cpp",
                "upstream/cmdfilter.cpp",
                "upstream/cmdmix.cpp",
                "upstream/coder.cpp",
                "upstream/crypt1.cpp",
                "upstream/crypt2.cpp",
                "upstream/crypt3.cpp",
                "upstream/crypt5.cpp",
                "upstream/hardlinks.cpp",
                "upstream/isnt.cpp",
                "upstream/log.cpp",
                "upstream/model.cpp",
                "upstream/motw.cpp",
                "upstream/rarpch.cpp",
                "upstream/recvol.cpp",
                "upstream/recvol3.cpp",
                "upstream/recvol5.cpp",
                "upstream/rs.cpp",
                "upstream/suballoc.cpp",
                "upstream/threadmisc.cpp",
                "upstream/uicommon.cpp",
                "upstream/uiconsole.cpp",
                "upstream/uisilent.cpp",
                "upstream/ulinks.cpp",
                "upstream/unpack15.cpp",
                "upstream/unpack20.cpp",
                "upstream/unpack30.cpp",
                "upstream/unpack50.cpp",
                "upstream/unpack50frag.cpp",
                "upstream/unpack50mt.cpp",
                "upstream/unpackinline.cpp",
                "upstream/uowners.cpp",
                "upstream/win32acl.cpp",
                "upstream/win32lnk.cpp",
                "upstream/win32stm.cpp"
            ],
            publicHeadersPath: "include",
            cxxSettings: unrarCXXSettings,
            linkerSettings: unrarLinkerSettings
        ),
        .target(
            name: "DuoReaderCore",
            dependencies: [
                "CZlib",
                "CUnrar",
                .product(name: "SWCompression", package: "SWCompression")
            ]
        ),
        .testTarget(
            name: "DuoReaderCoreTests",
            dependencies: ["DuoReaderCore", "CZlib"],
            exclude: ["Fixtures"]
        )
    ]
)
