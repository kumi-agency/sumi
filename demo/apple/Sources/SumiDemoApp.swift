import SwiftUI

@main
struct SumiDemoApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                StreamingPage()
                    .tabItem { Label("Streaming", systemImage: "text.bubble") }
                LongDocumentPage()
                    .tabItem { Label("Long document", systemImage: "doc.text") }
            }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 600)
            #endif
        }
    }
}
