import SwiftUI

/// File > Open Folder and Open Recent Folder.
struct FolderCommands: Commands {
    @ObservedObject var library: FolderLibrary

    var body: some Commands {
        CommandGroup(after: .newItem) {
            FolderMenuItems(library: library)
        }
    }
}

/// The menu items, in a view so that they can open windows.
private struct FolderMenuItems: View {
    @ObservedObject var library: FolderLibrary
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Folder…") {
            if let value = library.chooseFolder() { openWindow(value: value) }
        }
        .keyboardShortcut("o", modifiers: [.command, .shift])

        Menu("Open Recent Folder") {
            ForEach(library.recentFolders, id: \.path) { entry in
                Button(entry.name) {
                    openWindow(value: FolderWindowValue(path: entry.path))
                }
                .help(entry.path)
            }
            Divider()
            Button("Clear Menu") { library.clearRecentFolders() }
        }
        .disabled(library.recentFolders.isEmpty)
    }
}
