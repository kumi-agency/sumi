import AppKit
import SumiReaderKit
import SwiftUI

/// The document of a window, with a bar that asks for access to the folder
/// around it when the document refers to files the app may not read.
struct DocumentColumn: View {
    @ObservedObject var model: ReaderModel
    /// Opens a Markdown file that a link points to, at the heading of the
    /// fragment if there is one.
    var openDocument: (URL, String?) -> Void
    @EnvironmentObject private var settings: ReaderSettings
    @EnvironmentObject private var library: FolderLibrary

    var body: some View {
        VStack(spacing: 0) {
            if let folder = model.folderNeedingAccess {
                FolderAccessBar(
                    folder: folder,
                    allow: { allowAccess(to: folder) },
                    dismiss: { model.dismissAccessRequest() })
                Divider()
            }
            MarkdownView(
                blocks: model.blocks,
                theme: settings.theme,
                readableWidth: settings.readableWidth,
                documentURL: model.fileURL,
                accessGeneration: model.accessGeneration,
                access: library.access,
                scrollRequest: model.scrollRequest,
                onLinkTap: openLink,
                onTopBlockChange: { model.topBlockChanged($0) },
                onResourceDenied: { model.resourceDenied($0) }
            )
            .background(settings.background.map { Color(nsColor: $0) })
        }
        .frame(minWidth: 360, minHeight: 240)
        // File > Export acts on this document.
        .focusedSceneValue(\.readerDocument, model)
        .onAppear { model.restorePosition() }
    }

    private func allowAccess(to folder: URL) {
        if library.requestAccess(to: folder) {
            model.accessGranted()
        }
    }

    private func openLink(_ url: URL) {
        switch LinkTarget(url: url, documentURL: model.fileURL) {
        case .heading(let fragment):
            if !model.scroll(toAnchor: fragment) { NSSound.beep() }
        case .document(let file, let fragment):
            if library.canRead(file) {
                openDocument(file, fragment)
            } else {
                model.requestAccess(for: file)
            }
        case .file(let file):
            if library.canRead(file) {
                NSWorkspace.shared.open(file)
            } else {
                model.requestAccess(for: file)
            }
        case .external(let link):
            NSWorkspace.shared.open(link)
        case nil:
            NSSound.beep()
        }
    }
}

/// Explains why images or links next to a document do not work, and offers
/// to ask for access to their folder.
private struct FolderAccessBar: View {
    let folder: URL
    let allow: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock")
                .foregroundStyle(.secondary)
            Text("To show images and open files next to this document, allow SumiApp to read “\(folder.lastPathComponent)”.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Allow Access…", action: allow)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Not Now")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
