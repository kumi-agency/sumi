import SwiftUI

/// A document window: the outline on the left and the document on the
/// right.
struct ReaderView: View {
    @StateObject private var model: ReaderModel
    @EnvironmentObject private var library: FolderLibrary
    @Environment(\.openWindow) private var openWindow

    init(text: String, fileURL: URL?) {
        _model = StateObject(wrappedValue: ReaderModel(text: text, fileURL: fileURL))
    }

    var body: some View {
        NavigationSplitView {
            OutlineColumn(model: model)
                .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            DocumentColumn(model: model) { file, _ in
                FileOpener.open([file])
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            FileOpener.open(dropped: urls, library: library, openWindow: openWindow)
        }
        .contentWindow()
        .onAppear { SystemOpener.shared.attach(openWindow) }
    }
}
