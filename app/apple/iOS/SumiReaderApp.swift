import SwiftUI

@main
struct SumiReaderApp: App {
    @ObservedObject private var library = FileLibrary.shared
    // Created at launch, so that purchases made elsewhere, refunds and
    // approvals reach the app as soon as it runs.
    @ObservedObject private var pro = ProStore.shared

    var body: some Scene {
        // Each window on iPad keeps its own place: home or a file.
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(pro)
                // More than one window on iPad comes with SumiApp Pro.
                .sceneWindow()
        }
    }
}
