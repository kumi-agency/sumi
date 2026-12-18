import AppKit
import SumiCore
import SumiReaderKit
import SwiftUI

/// A document window: the outline on the left and the document on the
/// right.
struct ReaderView: View {
    @StateObject private var model: ReaderModel
    @EnvironmentObject private var settings: ReaderSettings
    @State private var scrollRequest: ScrollRequest?
    @State private var currentHeading: Int?
    @State private var serial = 0
    @State private var restored = false

    private static let positions = ReadingPositions()

    init(text: String, fileURL: URL?) {
        _model = StateObject(wrappedValue: ReaderModel(text: text, fileURL: fileURL))
    }

    var body: some View {
        NavigationSplitView {
            OutlineSidebar(entries: model.toc, current: currentHeading) { index in
                scroll(to: model.toc[index].blockId)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            MarkdownView(
                blocks: model.blocks,
                theme: settings.theme,
                documentURL: model.fileURL,
                scrollRequest: scrollRequest,
                onLinkTap: openLink,
                onTopBlockChange: topBlockChanged
            )
            .frame(minWidth: 360, minHeight: 240)
        }
        .dropDestination(for: URL.self) { urls, _ in
            FileOpener.open(urls)
            return !urls.isEmpty
        }
        .onAppear(perform: restorePosition)
    }

    private func scroll(to blockId: UInt64) {
        serial += 1
        scrollRequest = ScrollRequest(blockId: blockId, serial: serial)
    }

    /// Goes back to where the reader was the last time this file was open.
    private func restorePosition() {
        guard !restored else { return }
        restored = true
        guard let url = model.fileURL, let saved = Self.positions.position(for: url),
              let block = ReadingPositions.nearest(to: saved, in: model.blocks.map(\.id)),
              block != model.blocks.first?.id
        else { return }
        scroll(to: block)
    }

    private func topBlockChanged(_ block: UInt64?) {
        let heading = model.heading(containing: block)
        if heading != currentHeading { currentHeading = heading }
        if let url = model.fileURL {
            Self.positions.setPosition(block == model.blocks.first?.id ? nil : block, for: url)
        }
    }

    private func openLink(_ url: URL) {
        switch LinkTarget(url: url, documentURL: model.fileURL) {
        case .heading(let fragment):
            if let index = HeadingAnchor.index(of: fragment, in: model.headingTitles) {
                scroll(to: model.toc[index].blockId)
            } else {
                NSSound.beep()
            }
        case .document(let file, _):
            FileOpener.open([file])
        case .file(let file):
            NSWorkspace.shared.open(file)
        case .external(let link):
            NSWorkspace.shared.open(link)
        case nil:
            NSSound.beep()
        }
    }
}
