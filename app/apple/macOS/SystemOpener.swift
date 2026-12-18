import AppKit
import SumiReaderKit
import SwiftUI

/// Opens what the system sends the app: files and folders double-clicked
/// or chosen with Open With in Finder, dropped on the Dock icon, or passed
/// to `open -a SumiApp`.
///
/// Files open as documents, as File > Open does. Folders open in folder
/// windows; a folder that already has a window brings that window to the
/// front instead of opening another (``FolderWindows``).
///
/// The system can send folders while the app launches, before SwiftUI can
/// open windows. They wait until a view hands over its `openWindow` action
/// with ``attach(_:)``.
final class SystemOpener {
    static let shared = SystemOpener()

    private let windows = PendingWork<FolderWindowValue>()

    private init() {}

    func open(_ urls: [URL]) {
        let request = OpenRequest(urls)
        for folder in request.folders {
            // Save the bookmark now, while the system's grant to read the
            // folder is fresh; the window may open a moment later.
            windows.submit(FolderLibrary.shared.remember(folder))
        }
        FileOpener.open(request.files)
    }

    /// Lets the opener open folder windows with `openWindow`. Called from
    /// view bodies, so windows open on the next turn of the main loop
    /// rather than during the view update.
    func attach(_ openWindow: OpenWindowAction) {
        windows.attach { value in
            DispatchQueue.main.async { FolderWindows.shared.show(value, using: openWindow) }
        }
    }
}
