import SwiftUI

/// SumiApp > SumiApp Pro…, under About SumiApp.
struct ProCommands: Commands {
    static let windowID = "pro"

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            ProMenuItem()
        }
    }
}

/// The menu item, in a view so that it can open the window.
private struct ProMenuItem: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("SumiApp Pro…") { openWindow(id: ProCommands.windowID) }
    }
}
