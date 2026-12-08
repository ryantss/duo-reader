import SwiftUI

@main
struct DuoReaderApp: App {
    var body: some Scene {
        WindowGroup {
            if FixtureLaunch.requested {
                ReaderView(url: FixtureLaunch.url())
            } else {
                LibraryView()
            }
        }
    }
}
