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
        // The menu is built when the app launches, before any window, so
        // this is where folders sent by Finder or the Dock at launch get a
        // way to open their windows.
        let _ = SystemOpener.shared.attach(openWindow)

        Button("Open Folder…") {
            if let value = library.chooseFolder() { FolderWindows.shared.show(value, using: openWindow) }
        }
        .keyboardShortcut("o", modifiers: [.command, .shift])

        Menu("Open Recent Folder") {
            ForEach(library.recentFolders, id: \.path) { entry in
                Button(entry.name) {
                    FolderWindows.shared.show(FolderWindowValue(path: entry.path), using: openWindow)
                }
                .help(entry.path)
            }
            Divider()
            Button("Clear Menu") { library.clearRecentFolders() }
        }
        .disabled(library.recentFolders.isEmpty)
    }
}
