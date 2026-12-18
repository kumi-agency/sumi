import AppKit
import SumiReaderKit
import SwiftUI

/// Opens folder windows, bringing back the window of a folder that is
/// already open instead of opening a second one. Every way of opening a
/// folder goes through ``show(_:using:)``: File > Open Folder, Open Recent
/// Folder, dropping a folder on a window, and Finder or the Dock.
final class FolderWindows {
    static let shared = FolderWindows()

    let registry = FolderWindowRegistry<NSWindow> { $0.isVisible || $0.isMiniaturized }

    private init() {}

    func show(_ value: FolderWindowValue, using openWindow: OpenWindowAction) {
        if let window = registry.window(for: value.path) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(value: value)
        }
    }
}

/// Tells `onChange` which window the view is in, whenever that changes.
struct WindowReader: NSViewRepresentable {
    let onChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        ReaderNSView(onChange: onChange)
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class ReaderNSView: NSView {
        let onChange: (NSWindow?) -> Void

        init(onChange: @escaping (NSWindow?) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onChange(window)
        }
    }
}
