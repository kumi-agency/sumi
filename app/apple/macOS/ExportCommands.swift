import AppKit
import SumiReaderKit
import SwiftUI

extension FocusedValues {
    /// The document of the front window, for the menus that act on it.
    var readerDocument: ReaderModel? {
        get { self[ReaderDocumentKey.self] }
        set { self[ReaderDocumentKey.self] = newValue }
    }

    private struct ReaderDocumentKey: FocusedValueKey {
        typealias Value = ReaderModel
    }
}

/// File > Export as HTML… and Export as PDF… (SumiApp Pro).
struct ExportCommands: Commands {
    @FocusedValue(\.readerDocument) private var document: ReaderModel?

    var body: some Commands {
        CommandGroup(replacing: .importExport) {
            ExportMenuItems(document: document)
        }
    }
}

private struct ExportMenuItems: View {
    let document: ReaderModel?
    @ObservedObject private var pro = ProStore.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(ExportFormat.html.menuTitle) { export(.html) }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(document == nil)
        Button(ExportFormat.pdf.menuTitle) { export(.pdf) }
            .disabled(document == nil)
    }

    private func export(_ format: ExportFormat) {
        guard let document else { return }
        // Without Pro the Pro window says what Pro adds instead.
        guard pro.isUnlocked else {
            openWindow(id: ProCommands.windowID)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.contentType]
        panel.nameFieldStringValue = format.fileName(for: document.title)
        panel.canCreateDirectories = true
        if let folder = document.fileURL?.deletingLastPathComponent() { panel.directoryURL = folder }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try format.data(markdown: document.markdown, title: document.title).write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert()
            alert.messageText = "“\(url.lastPathComponent)” couldn’t be saved"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
