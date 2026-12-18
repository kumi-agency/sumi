import SumiReaderKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Markdown, as declared in the app's Info.plist. Named apart from any
    /// `UTType.markdown` that a newer SDK may add.
    static let sumiMarkdown = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
}

/// A Markdown file opened for reading. The reader never writes files.
struct MarkdownFile: FileDocument {
    static let readableContentTypes: [UTType] = [.sumiMarkdown, .plainText]

    let text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        text = TextDecoding.string(from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        throw CocoaError(.fileWriteNoPermission)
    }
}
