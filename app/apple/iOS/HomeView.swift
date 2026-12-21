import SumiReaderKit
import SwiftUI

/// The first screen: buttons to open a file or a folder, and the folders
/// and files opened before.
struct HomeView: View {
    @EnvironmentObject private var library: FileLibrary
    @EnvironmentObject private var pro: ProStore
    @State private var showsPro = false
    let openFile: () -> Void
    let openFolder: () -> Void
    let openRecent: (RecentFiles.Entry) -> Void
    let openRecentFolder: (FolderBookmarks.Entry) -> Void

    var body: some View {
        List {
            Section {
                Button(action: openFile) {
                    Label("Open File…", systemImage: "doc.text")
                }
                .accessibilityIdentifier("openFile")
                Button(action: openFolder) {
                    Label("Open Folder…", systemImage: "folder")
                }
                .accessibilityIdentifier("openFolder")
            }
            if !library.recentFolders.isEmpty {
                Section("Recent Folders") {
                    ForEach(library.recentFolders, id: \.path) { entry in
                        Button {
                            openRecentFolder(entry)
                        } label: {
                            RecentRow(name: entry.name, path: entry.path, systemImage: "folder")
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete { offsets in
                        let paths = offsets.map { library.recentFolders[$0].path }
                        paths.forEach(library.forgetFolder(path:))
                    }
                }
            }
            Section("Recent Files") {
                if library.recentFiles.isEmpty {
                    Text("Markdown files you open appear here.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(library.recentFiles, id: \.path) { entry in
                        Button {
                            openRecent(entry)
                        } label: {
                            RecentRow(name: entry.name, path: entry.path, systemImage: nil)
                        }
                        .foregroundStyle(.primary)
                    }
                    .onDelete { offsets in
                        let paths = offsets.map { library.recentFiles[$0].path }
                        paths.forEach(library.forget(path:))
                    }
                }
            }
        }
        .navigationTitle("SumiApp")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showsPro = true
                } label: {
                    Label("SumiApp Pro", systemImage: pro.isUnlocked ? "checkmark.seal" : "sparkles")
                }
                .accessibilityIdentifier("pro")
            }
            if !library.recentFiles.isEmpty || !library.recentFolders.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if !library.recentFolders.isEmpty {
                            Button("Clear Recent Folders", role: .destructive) { library.clearFolders() }
                        }
                        if !library.recentFiles.isEmpty {
                            Button("Clear Recent Files", role: .destructive) { library.clear() }
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showsPro) {
            NavigationStack {
                ProView(store: pro)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsPro = false }
                                .accessibilityIdentifier("proDone")
                        }
                    }
            }
        }
    }
}

/// A recent file or folder: its name, and the folder it is in.
private struct RecentRow: View {
    let name: String
    let path: String
    let systemImage: String?

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
