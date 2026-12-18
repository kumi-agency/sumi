import SumiReaderKit
import SwiftUI

/// The Markdown files of a folder, as a tree.
struct FileSidebar: View {
    @ObservedObject var folder: FolderModel

    var body: some View {
        List(selection: Binding(get: { folder.selection }, set: { folder.choose($0) })) {
            FileRows(nodes: folder.listing.nodes, folder: folder)
            if folder.listing.truncated {
                Text("Only the first \(FolderListing.defaultLimit) files are listed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if folder.state == .ready, folder.listing.nodes.isEmpty {
                Text("No Markdown files")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FileRows: View {
    let nodes: [FileNode]
    @ObservedObject var folder: FolderModel

    var body: some View {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: Binding(
                    get: { folder.isExpanded(node.url) },
                    set: { folder.setExpanded(node.url, $0) }
                )) {
                    FileRows(nodes: children, folder: folder)
                } label: {
                    Label(node.name, systemImage: "folder")
                }
            } else {
                Label(node.name, systemImage: "doc.text")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .tag(node.url)
            }
        }
    }
}
