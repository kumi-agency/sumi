import SumiReaderKit
import SwiftUI
import UniformTypeIdentifiers

/// A file to show, and the heading to start at.
struct ReaderRoute: Hashable {
    var url: URL
    var fragment: String?
}

/// A window: the home screen, with the files opened from it on top.
struct RootView: View {
    @EnvironmentObject private var library: FileLibrary
    @State private var path: [ReaderRoute] = []
    @State private var choosingFile = false
    @State private var missingFile: String?

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(openFile: { choosingFile = true }, openRecent: openRecent)
                .navigationDestination(for: ReaderRoute.self) { route in
                    ReaderScreen(route: route) { path.append($0) }
                }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.sumiMarkdown, .plainText]) { result in
            if case .success(let url) = result { show(library.opened(url)) }
        }
        // Open with and Share from Files, Mail and other apps.
        .onOpenURL { url in
            guard url.isFileURL else { return }
            show(library.opened(url))
        }
        .alert(
            "File Not Found",
            isPresented: Binding(get: { missingFile != nil }, set: { if !$0 { missingFile = nil } }),
            presenting: missingFile
        ) { _ in
            Button("OK") {}
        } message: { name in
            Text("“\(name)” may have been moved, renamed or deleted. It was removed from Recent Files.")
        }
        .onAppear(perform: openForUITests)
    }

    /// Shows `url` over the home screen, in place of any file shown before.
    private func show(_ url: URL) {
        path = [ReaderRoute(url: url)]
    }

    private func openRecent(_ entry: RecentFiles.Entry) {
        if let url = library.open(entry) {
            show(url)
        } else {
            missingFile = entry.name
        }
    }

    /// The UI tests cannot use the file picker, so they hand the app a
    /// document in its environment.
    private func openForUITests() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["SUMI_UITEST_RESET"] != nil {
            library.clear()
            UserDefaults.standard.removeObject(forKey: "ReadingPositions")
            UserDefaults.standard.removeObject(forKey: "OutlineShown")
        }
        guard let text = environment["SUMI_UITEST_DOCUMENT"], path.isEmpty else { return }
        let name = environment["SUMI_UITEST_NAME"] ?? "Document.md"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        guard (try? Data(text.utf8).write(to: url)) != nil else { return }
        show(library.opened(url))
        #endif
    }
}
