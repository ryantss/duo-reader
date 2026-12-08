import CoreGraphics
import DuoReaderCore
import SwiftUI

@MainActor
@Observable
final class ReaderModel: @unchecked Sendable {
    private(set) var image: CGImage?
    private(set) var status: String
    private var comic: OpenedComic?
    private let loader = PageLoader()
    private var index = 0
    private var maxPixel = 2048

    init(url: URL?) {
        status = ""
        image = nil
        comic = nil
        guard let url else {
            status = "Could not open this book."
            return
        }
        Task.detached {
            let opened: Result<OpenedComic, Error>
            do {
                opened = .success(try OpenedComic.open(url: url))
            } catch {
                opened = .failure(error)
            }
            await MainActor.run {
                switch opened {
                case .success(let comic):
                    self.comic = comic
                    self.show(0)
                case .failure(let error):
                    self.status = readerMessage(for: error)
                }
            }
        }
    }

    func setMaxPixel(_ value: Int) {
        guard value > 0 else { return }
        let capped = min(4096, value)
        guard capped != maxPixel else { return }
        maxPixel = capped
        loader.reset()
        show(index)
    }

    func advance(by delta: Int) {
        show(index + delta)
    }

    private func show(_ next: Int) {
        guard let comic else { return }
        guard comic.catalog.pageCount > 0 else {
            status = readerMessage(for: CatalogError.noPages)
            return
        }
        let clamped = min(max(0, next), comic.catalog.pageCount - 1)
        index = clamped
        let token = loader.begin()
        let maxPixel = self.maxPixel
        let pageCount = comic.catalog.pageCount
        status = "Page \(clamped + 1) of \(pageCount)"
        Task.detached { [loader, comic] in
            do {
                let sent = SendableImage(
                    image: try loader.image(token: token, comic: comic, index: clamped, maxPixel: maxPixel)
                )
                await MainActor.run {
                    guard loader.isCurrent(token) else { return }
                    self.image = sent.image
                }
            } catch is CancellationError {
                return
            } catch {
                await MainActor.run {
                    guard loader.isCurrent(token) else { return }
                    self.status = readerMessage(for: error)
                }
            }
        }
    }
}

private struct SendableImage: @unchecked Sendable {
    let image: CGImage?
}

private final class PageLoader: @unchecked Sendable {
    private let lock = NSLock()
    private var cache = NeighbourCache<CGImage>()
    private var token = 0

    func begin() -> Int {
        lock.lock()
        token += 1
        let value = token
        lock.unlock()
        return value
    }

    func isCurrent(_ value: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token == value
    }

    func reset() {
        lock.lock()
        cache = NeighbourCache()
        token += 1
        lock.unlock()
    }

    func image(token requested: Int, comic: OpenedComic, index: Int, maxPixel: Int) throws -> CGImage? {
        lock.lock()
        let missing = cache.indexesToLoad(current: index, pageCount: comic.catalog.pageCount)
        lock.unlock()

        var loaded: [Int: CGImage] = [:]
        for offset in missing {
            guard isCurrent(requested) else { throw CancellationError() }
            loaded[offset] = try comic.image(for: comic.catalog.slots[offset], maxPixel: maxPixel)
        }

        lock.lock()
        defer { lock.unlock() }
        guard token == requested else { throw CancellationError() }
        return cache.store(loaded, current: index, pageCount: comic.catalog.pageCount)
    }
}

struct ReaderView: View {
    @Environment(\.displayScale) private var displayScale
    @State private var model: ReaderModel
    private let demoPages: Bool

    init(url: URL?) {
        _model = State(initialValue: ReaderModel(url: url))
        demoPages = FixtureLaunch.demoPages
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let image = model.image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                }
                VStack {
                    Spacer()
                    Text(model.status)
                        .foregroundStyle(.white)
                        .padding(8)
                    HStack {
                        Button("Previous") { model.advance(by: -1) }
                            .accessibilityIdentifier("reader-previous")
                        Button("Next") { model.advance(by: 1) }
                            .accessibilityIdentifier("reader-next")
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.bottom, 16)
                }
            }
            .onAppear {
                apply(proxy.size)
            }
            .onChange(of: proxy.size) { _, size in
                apply(size)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader-screen")
        .task {
            guard demoPages else { return }
            for _ in 0..<2 {
                try? await Task.sleep(for: .milliseconds(700))
                model.advance(by: 1)
            }
        }
    }

    private func apply(_ size: CGSize) {
        let points = max(size.width, size.height)
        guard points > 0 else { return }
        model.setMaxPixel(Int(points * displayScale))
    }
}
