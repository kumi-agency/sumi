import AppKit
import SwiftUI

@main
struct SumiReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var settings = ReaderSettings.shared

    var body: some Scene {
        DocumentGroup(viewing: MarkdownFile.self) { file in
            ReaderView(text: file.document.text, fileURL: file.fileURL)
                .environmentObject(settings)
        }
        .defaultSize(width: 960, height: 760)
        .commands {
            SidebarCommands()
            ReaderCommands(settings: settings)
        }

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
