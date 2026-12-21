import AppKit
import SwiftUI

@main
struct SumiReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var settings = ReaderSettings.shared
    @ObservedObject private var library = FolderLibrary.shared
    // Created at launch, so that purchases made elsewhere, refunds and
    // approvals reach the app as soon as it runs.
    @ObservedObject private var pro = ProStore.shared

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
            FindCommands()
            ProCommands()
            ExportCommands()
        }

        // Folder windows, opened with File > Open Folder, by dropping a
        // folder on a window or the Dock icon, or from Finder. The system
        // brings them back after a restart.
        WindowGroup("Folder", id: "folder", for: FolderWindowValue.self) { $value in
            FolderWindow(value: value)
                .environmentObject(settings)
                .environmentObject(library)
        }
        .defaultSize(width: 1180, height: 780)
        .commandsRemoved()
        // Folders from Finder and the Dock come through the app delegate
        // (SystemOpener). Without this, SwiftUI would also open an empty
        // folder window for each of them.
        .handlesExternalEvents(matching: [])

        // SumiApp > SumiApp Pro…
        Window("SumiApp Pro", id: ProCommands.windowID) {
            ProView(store: pro)
                .frame(minWidth: 440, minHeight: 480)
        }
        .defaultSize(width: 520, height: 640)
        .commandsRemoved()
        .handlesExternalEvents(matching: [])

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
        ReaderSettings.shared.follow(themes: ThemeLibrary.shared, pro: ProStore.shared)
    }

    /// Files and folders from Finder, the Dock or `open`. With this method
    /// in place AppKit hands every such item here, files included, instead
    /// of opening them as documents itself.
    func application(_ application: NSApplication, open urls: [URL]) {
        SystemOpener.shared.open(urls)
    }
}
