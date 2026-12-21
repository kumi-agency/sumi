import SumiReaderKit
import SwiftUI

/// The content of a folder window.
struct FolderWindow: View {
    let value: FolderWindowValue?

    var body: some View {
        Group {
            if let value {
                FolderView(value: value)
                    .id(value)
            } else {
                NoFolderView()
            }
        }
        .contentWindow()
    }
}

/// A folder window: the Markdown files of the folder, the outline of the
/// file being read, and the file.
struct FolderView: View {
    @StateObject private var folder: FolderModel
    @StateObject private var search: FolderSearchModel
    @ObservedObject private var pro = ProStore.shared
    @EnvironmentObject private var library: FolderLibrary
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    init(value: FolderWindowValue) {
        let folder = FolderModel(path: value.path, access: FolderLibrary.shared.access)
        _folder = StateObject(wrappedValue: folder)
        _search = StateObject(wrappedValue: FolderSearchModel(
            root: URL(fileURLWithPath: value.path, isDirectory: true),
            files: { [weak folder] in folder?.listing.files ?? [] }
        ))
    }

    var body: some View {
        Group {
            if folder.state == .unavailable {
                unavailable
            } else {
                browser
            }
        }
        .navigationTitle(folder.name)
        .navigationSubtitle(subtitle)
        .dropDestination(for: URL.self) { urls, _ in
            FileOpener.open(dropped: urls, library: library, openWindow: openWindow)
        }
        .background(WindowReader { window in
            if let window { FolderWindows.shared.registry.add(window, path: folder.path) }
        })
        .onAppear {
            SystemOpener.shared.attach(openWindow)
            folder.open()
            if folder.state != .unavailable { library.noteOpened(folder.path) }
        }
    }

    private var browser: some View {
        NavigationSplitView {
            Group {
                if search.isActive {
                    FolderSearchResults(
                        search: search,
                        pro: pro,
                        open: { file, block in folder.select(file, block: block) },
                        showPro: { openWindow(id: ProCommands.windowID) }
                    )
                } else {
                    FileSidebar(folder: folder)
                }
            }
            // SumiApp Pro: search every file of the folder.
            .searchable(text: $search.query, placement: .sidebar, prompt: "Search in Folder")
            .onChange(of: folder.listing) { _ in
                if search.isActive { search.refresh() }
            }
            .onChange(of: pro.isUnlocked) { _ in
                if search.isActive { search.refresh() }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 240, max: 420)
        } content: {
            Group {
                if let document = folder.document {
                    OutlineColumn(model: document)
                        .id(ObjectIdentifier(document))
                } else {
                    Color.clear
                }
            }
            .navigationSplitViewColumnWidth(min: 140, ideal: 200, max: 360)
        } detail: {
            if let document = folder.document {
                DocumentColumn(model: document, openDocument: openDocument)
                    .id(ObjectIdentifier(document))
            } else {
                Text(placeholder)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("“\(folder.name)” can’t be opened")
                .font(.headline)
            Text("It may have been moved, renamed or deleted. Choose it again to keep reading.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button("Remove from Recent Folders") {
                    library.forget(folder.path)
                    dismiss()
                }
                Button("Choose Folder…", action: locate)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    }

    private var subtitle: String {
        guard let selection = folder.selection else { return "" }
        let relative = FolderPaths.relativePath(of: selection, in: URL(fileURLWithPath: folder.path, isDirectory: true))
        return relative ?? selection.lastPathComponent
    }

    private var placeholder: String {
        if let error = folder.loadError { return error }
        switch folder.state {
        case .loading: return "Loading…"
        case .unavailable: return ""
        case .ready: return folder.listing.nodes.isEmpty ? "No Markdown files in this folder" : "Select a file"
        }
    }

    private func openDocument(_ file: URL, fragment: String?) {
        if folder.contains(file) {
            folder.select(file, fragment: fragment)
        } else {
            FileOpener.open([file])
        }
    }

    private func locate() {
        guard let value = library.chooseFolder(startingAt: folder.parentURL) else { return }
        if value.path == folder.path {
            folder.open()
        } else {
            FolderWindows.shared.show(value, using: openWindow)
            dismiss()
        }
    }
}

/// A folder window opened without a folder.
private struct NoFolderView: View {
    @EnvironmentObject private var library: FolderLibrary
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            Text("No folder is open")
                .foregroundStyle(.secondary)
            Button("Open Folder…") {
                guard let value = library.chooseFolder() else { return }
                FolderWindows.shared.show(value, using: openWindow)
                dismiss()
            }
        }
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    }
}
