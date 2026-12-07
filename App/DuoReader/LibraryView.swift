import DuoReaderCore
import os
import SwiftUI

struct LibraryView: View {
    private let library = Library()

    var body: some View {
        NavigationStack {
            Group {
                if library.books.isEmpty {
                    ContentUnavailableView(
                        "No books yet",
                        systemImage: "books.vertical",
                        description: Text("Books you add will show up here.")
                    )
                } else {
                    List(library.books) { book in
                        Text(book.title)
                    }
                }
            }
            .navigationTitle("Library")
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("library-screen")
        }
        .task {
            Logger(subsystem: "com.ryantss.duoreader", category: "library")
                .notice("library screen ready")
        }
    }
}
