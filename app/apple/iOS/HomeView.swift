import SumiReaderKit
import SwiftUI

/// The first screen: a button to open a file and the files opened before.
struct HomeView: View {
    @EnvironmentObject private var library: FileLibrary
    let openFile: () -> Void
    let openRecent: (RecentFiles.Entry) -> Void

    var body: some View {
        List {
            Section {
                Button(action: openFile) {
                    Label("Open File…", systemImage: "doc.text")
                }
                .accessibilityIdentifier("openFile")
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
                            RecentFileRow(entry: entry)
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
            if !library.recentFiles.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Clear Recent Files", role: .destructive) { library.clear() }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
    }
}

private struct RecentFileRow: View {
    let entry: RecentFiles.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.name)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(folder)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The name of the folder the file is in.
    private var folder: String {
        URL(fileURLWithPath: entry.path).deletingLastPathComponent().lastPathComponent
    }
}
