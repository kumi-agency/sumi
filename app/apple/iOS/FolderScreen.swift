import SumiReaderKit
import SwiftUI

/// An opened folder: the list of its Markdown files and the file being
/// read. On an iPhone the list is a screen of its own and a file opens
/// over it; on an iPad the list stays beside the file.
struct FolderScreen: View {
    @EnvironmentObject private var library: FileLibrary
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @StateObject private var folder: FolderModel
    @StateObject private var search: FolderSearchModel
    @ObservedObject private var pro = ProStore.shared
    @State private var opened = false
    @State private var showingFile = false
    @State private var showsPro = false

    init(route: FolderRoute) {
        let folder = FolderModel(path: route.path, access: FileLibrary.shared.access)
        _folder = StateObject(wrappedValue: folder)
        _search = StateObject(wrappedValue: FolderSearchModel(
            root: URL(fileURLWithPath: route.path, isDirectory: true),
            files: { [weak folder] in folder?.listing.files ?? [] }
        ))
    }

    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        Group {
            if folder.state == .unavailable {
                unavailable
            } else if wide {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        list(marksSelection: true)
                            .frame(width: 300)
                        Divider()
                            .ignoresSafeArea(.container, edges: .bottom)
                        // The outline joins them when there is room.
                        FolderDocument(folder: folder, allowsOutlineColumn: geometry.size.width - 300 >= 820)
                    }
                }
            } else {
                list(marksSelection: false)
            }
        }
        // SumiApp Pro: search every file of the folder.
        .searchable(text: $search.query, prompt: "Search in Folder")
        .onChange(of: folder.listing) { _ in
            if search.isActive { search.refresh() }
        }
        .onChange(of: pro.isUnlocked) { _ in
            if search.isActive { search.refresh() }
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
        .navigationTitle(wide ? (folder.selection?.lastPathComponent ?? folder.name) : folder.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !wide && folder.state != .unavailable {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        folder.rescan()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showingFile) {
            FolderDocument(folder: folder)
                .navigationTitle(folder.selection?.lastPathComponent ?? "")
                .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            guard !opened else { return }
            opened = true
            folder.open()
            if folder.state != .unavailable { library.noteOpened(folder: folder.path) }
        }
        .onChange(of: scenePhase) { phase in
            // Files may have been added, renamed or deleted meanwhile.
            if phase == .active, folder.state == .ready { folder.rescan() }
        }
    }

    /// The folder's files, or the search results while a search is typed.
    @ViewBuilder
    private func list(marksSelection: Bool) -> some View {
        if folder.state != .unavailable, search.isActive {
            FolderSearchResults(
                search: search,
                pro: pro,
                open: { url, block in
                    folder.select(url, block: block)
                    if !wide { showingFile = true }
                },
                showPro: { showsPro = true }
            )
        } else {
            FolderFileList(folder: folder, marksSelection: marksSelection) { url in
                folder.select(url)
                if !wide { showingFile = true }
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
                .multilineTextAlignment(.center)
            Text("It may have been moved, renamed or deleted, or SumiApp can no longer read it. Open it again with Open Folder.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Remove from Recent Folders") {
                library.forgetFolder(path: folder.path)
                dismiss()
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The file of a folder being read, or why there is none. Links to other
/// Markdown files of the folder open in its place.
private struct FolderDocument: View {
    @ObservedObject var folder: FolderModel
    var allowsOutlineColumn = true

    var body: some View {
        if let document = folder.document {
            ReaderContent(
                model: document,
                allowsOutlineColumn: allowsOutlineColumn,
                openDocument: { url, fragment in
                    guard folder.contains(url) else { return false }
                    folder.select(url, fragment: fragment)
                    return true
                },
                push: { _ in }
            )
            .id(ObjectIdentifier(document))
        } else {
            Text(placeholder)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var placeholder: String {
        if let error = folder.loadError { return error }
        switch folder.state {
        case .loading: return "Loading…"
        case .unavailable: return ""
        case .ready: return folder.listing.nodes.isEmpty ? "No Markdown files in this folder" : "Choose a file"
        }
    }
}

/// The Markdown files of a folder, as a tree, folders first.
struct FolderFileList: View {
    @ObservedObject var folder: FolderModel
    /// Whether the file being read is marked, when it is shown beside the
    /// list.
    let marksSelection: Bool
    let open: (URL) -> Void

    var body: some View {
        List {
            FolderRows(nodes: folder.listing.nodes, folder: folder, marksSelection: marksSelection, open: open)
            if folder.listing.truncated {
                Text("Only the first \(FolderListing.defaultLimit) files are listed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .refreshable { folder.rescan() }
        .overlay {
            if folder.state == .loading {
                ProgressView()
            } else if folder.state == .ready, folder.listing.nodes.isEmpty {
                Text("No Markdown files")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FolderRows: View {
    let nodes: [FileNode]
    @ObservedObject var folder: FolderModel
    let marksSelection: Bool
    let open: (URL) -> Void

    var body: some View {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: Binding(
                    get: { folder.isExpanded(node.url) },
                    set: { folder.setExpanded(node.url, $0) }
                )) {
                    FolderRows(nodes: children, folder: folder, marksSelection: marksSelection, open: open)
                } label: {
                    Label(node.name, systemImage: "folder")
                }
            } else {
                let selected = marksSelection && folder.selection == node.url
                Button {
                    open(node.url)
                } label: {
                    Label(node.name, systemImage: "doc.text")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .listRowBackground(selected ? Color.accentColor.opacity(0.2) : nil)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
