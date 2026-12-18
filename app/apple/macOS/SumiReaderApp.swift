import AppKit
import SwiftUI

@main
struct SumiReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var settings = ReaderSettings.shared
    @ObservedObject private var library = FolderLibrary.shared

    var body: some Scene {
        DocumentGroup(viewing: MarkdownFile.self) { file in
            ReaderView(text: file.document.text, fileURL: file.fileURL)
                .environmentObject(settings)
                .environmentObject(library)
        }
        .defaultSize(width: 960, height: 760)
        .commands {
            SidebarCommands()
            FolderCommands(library: library)
            ReaderCommands(settings: settings)
        }

        // Folder windows, opened with File > Open Folder or by dropping a
        // folder on a window. The system brings them back after a restart.
        WindowGroup("Folder", id: "folder", for: FolderWindowValue.self) { $value in
            FolderWindow(value: value)
                .environmentObject(settings)
                .environmentObject(library)
        }
        .defaultSize(width: 1180, height: 780)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environmentObject(settings)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // One window per file for now; tabs are listed as a Pro feature in
        // the product plan and come later.
        NSWindow.allowsAutomaticWindowTabbing = false
        ReaderSettings.shared.applyAppearance()
    }
}
