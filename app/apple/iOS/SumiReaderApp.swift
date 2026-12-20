import SwiftUI

@main
struct SumiReaderApp: App {
    @ObservedObject private var library = FileLibrary.shared

    var body: some Scene {
        // Each window on iPad keeps its own place: home or a file.
        WindowGroup {
            RootView()
                .environmentObject(library)
        }
    }
}
