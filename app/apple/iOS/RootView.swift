import SumiReaderKit
import SwiftUI
import UniformTypeIdentifiers

/// A file to show, and the heading to start at.
struct ReaderRoute: Hashable {
    var url: URL
    var fragment: String?
}

/// A folder to browse, by its path.
struct FolderRoute: Hashable {
    var path: String
}

/// A screen over the home screen.
enum Route: Hashable {
    case file(ReaderRoute)
    case folder(FolderRoute)
}

/// A window: the home screen, with the files and folders opened from it on
/// top.
struct RootView: View {
    private enum Choice {
        case file, folder
    }

    @EnvironmentObject private var library: FileLibrary
    @State private var path: [Route] = []
    @State private var choosing: Choice?
    @State private var missingFile: String?

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(
                openFile: { choosing = .file },
                openFolder: { choosing = .folder },
                openRecent: openRecent,
                openRecentFolder: { path = [.folder(FolderRoute(path: $0.path))] }
            )
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .file(let file):
                    ReaderScreen(route: file) { path.append(.file($0)) }
                case .folder(let folder):
                    FolderScreen(route: folder)
                }
            }
        }
        // One picker for both, since a view shows only one at a time.
        .fileImporter(
            isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }),
            allowedContentTypes: choosing == .folder ? [.folder] : [.sumiMarkdown, .plainText]
        ) { result in
            guard case .success(let url) = result else { return }
            open(url)
        }
        // Open with and Share from Files, Mail and other apps.
        .onOpenURL { url in
            guard url.isFileURL else { return }
            open(url)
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

    /// Shows a file or a folder over the home screen, in place of what was
    /// shown before.
    private func open(_ url: URL) {
        switch OpenRequest.kind(url) {
        case .folder: path = [.folder(library.openedFolder(url))]
        case .file: path = [.file(ReaderRoute(url: library.opened(url)))]
        }
    }

    private func openRecent(_ entry: RecentFiles.Entry) {
        if let url = library.open(entry) {
            path = [.file(ReaderRoute(url: url))]
        } else {
            missingFile = entry.name
        }
    }

    /// The UI tests cannot use the file picker, so they hand the app a
    /// document or a folder in its environment.
    private func openForUITests() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["SUMI_UITEST_RESET"] != nil {
            library.clear()
            library.clearFolders()
            for key in ["ReadingPositions", "OutlineShown", "FolderSelections", "CustomThemes", "SelectedTheme"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        guard path.isEmpty else { return }
        let temporary = FileManager.default.temporaryDirectory
        if let text = environment["SUMI_UITEST_DOCUMENT"] {
            let url = temporary.appendingPathComponent(environment["SUMI_UITEST_NAME"] ?? "Document.md")
            guard (try? Data(text.utf8).write(to: url)) != nil else { return }
            open(url)
        } else if let json = environment["SUMI_UITEST_FOLDER"],
                  let files = try? JSONDecoder().decode([String: String].self, from: Data(json.utf8)) {
            // Files by their path in the folder.
            let folder = temporary.appendingPathComponent("Docs", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            for (name, text) in files {
                let url = folder.appendingPathComponent(name)
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? Data(text.utf8).write(to: url)
            }
            open(folder)
        }
        #endif
    }
}
