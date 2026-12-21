import AppKit
import Combine
import SwiftUI

/// Document and folder windows, and how many there may be. With SumiApp
/// Pro, any number, and tabs. Without it, one: a new window takes the place
/// of the one before, and says why.
@MainActor
final class ContentWindows: ObservableObject {
    static let shared = ContentWindows()

    /// Windows that took the place of another and have not yet been told
    /// apart from it by the user.
    @Published private(set) var replacing: Set<ObjectIdentifier> = []

    private(set) var unlocked = false
    private var windows: [ObjectIdentifier: Entry] = [:]
    private var order: [ObjectIdentifier] = []
    private var subscription: AnyCancellable?

    private struct Entry {
        weak var window: NSWindow?
        var observer: NSObjectProtocol
    }

    private init() {}

    /// Follows the Pro status: tabs, and whether more windows may open.
    func follow(_ pro: ProStore) {
        subscription = pro.$status
            .map(\.isUnlocked)
            .removeDuplicates()
            .sink { [weak self] unlocked in
                self?.unlocked = unlocked
                // System tabs: Window > Merge All Windows, the tab bar, and
                // documents opening as tabs where System Settings asks.
                NSWindow.allowsAutomaticWindowTabbing = unlocked
            }
    }

    /// Adds a document or folder window; without Pro, the windows before it
    /// close.
    func register(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        guard windows[id] == nil else { return }
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.forget(id) }
        }
        let others = order.compactMap { windows[$0]?.window }.filter { $0 !== window }
        windows[id] = Entry(window: window, observer: observer)
        order.append(id)
        guard !unlocked, !others.isEmpty else { return }
        replacing.insert(id)
        // After the new window is on screen, outside the view update that
        // found it.
        DispatchQueue.main.async {
            for other in others { other.performClose(nil) }
        }
    }

    /// Whether `window` took the place of another and should say so.
    func isReplacing(_ window: NSWindow?) -> Bool {
        window.map { replacing.contains(ObjectIdentifier($0)) } ?? false
    }

    func dismissNotice(in window: NSWindow?) {
        guard let window else { return }
        replacing.remove(ObjectIdentifier(window))
    }

    private func forget(_ id: ObjectIdentifier) {
        if let entry = windows.removeValue(forKey: id) {
            NotificationCenter.default.removeObserver(entry.observer)
        }
        order.removeAll { $0 == id }
        replacing.remove(id)
    }
}

/// Registers the window a document or folder is shown in, and says, in a
/// window that took the place of another, that more windows come with Pro.
struct ContentWindowModifier: ViewModifier {
    @ObservedObject private var windows = ContentWindows.shared
    @Environment(\.openWindow) private var openWindow
    @State private var window: NSWindow?

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if windows.isReplacing(window) {
                WindowLimitBar(
                    showPro: { openWindow(id: ProCommands.windowID) },
                    dismiss: { windows.dismissNotice(in: window) })
                Divider()
            }
            content
        }
        .background(WindowReader { found in
            window = found
            if let found { windows.register(found) }
        })
    }
}

extension View {
    /// A document or folder window, of which there is one without Pro.
    func contentWindow() -> some View {
        modifier(ContentWindowModifier())
    }
}

/// Says that the window took the place of the one before, and offers Pro.
private struct WindowLimitBar: View {
    let showPro: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "macwindow.on.rectangle")
                .foregroundStyle(.secondary)
            Text("This window took the place of the one before. SumiApp Pro keeps several windows and tabs open.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("SumiApp Pro…", action: showPro)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Close")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("windowLimit")
    }
}
