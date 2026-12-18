import AppKit
import SumiAppKit
import SwiftUI

/// Edit > Find: find in the document of the front window, with the system's
/// find bar.
struct FindCommands: Commands {
    var body: some Commands {
        // In place of the text editing group, which holds Find, Spelling and
        // the like in apps that edit text; a reader has nothing to spell.
        CommandGroup(replacing: .textEditing) {
            Menu("Find") {
                Button("Find…") { DocumentFinder.perform(.showFindInterface) }
                    .keyboardShortcut("f")
                Button("Find Next") { DocumentFinder.perform(.nextMatch) }
                    .keyboardShortcut("g")
                Button("Find Previous") { DocumentFinder.perform(.previousMatch) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Use Selection for Find") { DocumentFinder.perform(.setSearchString) }
                    .keyboardShortcut("e")
            }
        }
    }
}

/// Sends find actions to the document shown in the key window.
@MainActor
enum DocumentFinder {
    static func perform(_ action: NSTextFinder.Action) {
        guard let view = NSApp.keyWindow.flatMap(documentView(in:)), view.canPerformFindAction(action) else {
            NSSound.beep()
            return
        }
        view.performFindAction(action)
    }

    /// The document view of `window`, wherever the focus is: in the
    /// document, in the outline or in the file list.
    static func documentView(in window: NSWindow) -> SumiDocumentView? {
        if let responder = window.firstResponder as? NSView,
           let view = enclosingDocumentView(of: responder) {
            return view
        }
        return window.contentView.flatMap(firstDocumentView(in:))
    }

    private static func enclosingDocumentView(of view: NSView) -> SumiDocumentView? {
        var current: NSView? = view
        while let candidate = current {
            if let document = candidate as? SumiDocumentView { return document }
            current = candidate.superview
        }
        return nil
    }

    private static func firstDocumentView(in view: NSView) -> SumiDocumentView? {
        if let document = view as? SumiDocumentView { return document }
        for subview in view.subviews where !subview.isHidden {
            if let document = firstDocumentView(in: subview) { return document }
        }
        return nil
    }
}
