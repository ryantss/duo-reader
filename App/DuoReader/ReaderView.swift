import CoreGraphics
import DuoReaderCore
import SwiftUI

@MainActor
@Observable
final class ReaderModel {
    private(set) var image: CGImage?
    private(set) var status: String
    private let comic: OpenedComic?
    private var cache = NeighbourCache<CGImage>()
    private var index = 0
    private var maxPixel = 2048

    init(url: URL?) {
        if let url, let comic = try? OpenedComic.open(url: url) {
            self.comic = comic
            self.status = ""
            self.image = nil
            show(0)
        } else {
            self.comic = nil
            self.status = "Could not open this book."
            self.image = nil
        }
    }

    func setMaxPixel(_ value: Int) {
        guard value > 0 else { return }
        let capped = min(4096, value)
        guard capped != maxPixel else { return }
        maxPixel = capped
        cache = NeighbourCache()
        show(index)
    }

    func advance(by delta: Int) {
        show(index + delta)
    }

    private func show(_ next: Int) {
        guard let comic, comic.catalog.pageCount > 0 else {
            status = "Could not open this book."
            return
        }
        let clamped = min(max(0, next), comic.catalog.pageCount - 1)
        index = clamped
        do {
            image = try cache.prepare(current: clamped, pageCount: comic.catalog.pageCount) { offset in
                try comic.image(for: comic.catalog.slots[offset], maxPixel: maxPixel)
            }
            status = "Page \(clamped + 1) of \(comic.catalog.pageCount)"
        } catch {
            status = "Could not open this book."
        }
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
