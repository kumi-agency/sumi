import SwiftUI
import UIKit

/// The app's windows on iPad. With SumiApp Pro, any number. Without it,
/// one: a new window takes the place of the ones before, and says why.
@MainActor
final class SceneWindows: ObservableObject {
    static let shared = SceneWindows()

    /// Windows that took the place of others, by their session, until the
    /// user closes the notice.
    @Published private(set) var replacing: Set<String> = []

    private init() {}

    /// Called when a window shows; without Pro, closes the app's other
    /// windows on screen. A window kept in the app switcher closes the
    /// others in turn when the user brings it back.
    func shown(_ scene: UIWindowScene, proUnlocked: Bool) {
        guard !proUnlocked else { return }
        let others = UIApplication.shared.openSessions.filter {
            $0 != scene.session && $0.role == .windowApplication && $0.scene != nil
        }
        guard !others.isEmpty else { return }
        replacing.insert(scene.session.persistentIdentifier)
        for session in others {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil) { _ in }
        }
    }

    func isReplacing(_ scene: UIWindowScene?) -> Bool {
        scene.map { replacing.contains($0.session.persistentIdentifier) } ?? false
    }

    func dismissNotice(in scene: UIWindowScene?) {
        guard let scene else { return }
        replacing.remove(scene.session.persistentIdentifier)
    }
}

/// Tells `onChange` which window scene the view is in.
private struct SceneReader: UIViewRepresentable {
    let onChange: (UIWindowScene?) -> Void

    func makeUIView(context: Context) -> ReaderView {
        ReaderView(onChange: onChange)
    }

    func updateUIView(_ view: ReaderView, context: Context) {}

    final class ReaderView: UIView {
        let onChange: (UIWindowScene?) -> Void

        init(onChange: @escaping (UIWindowScene?) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let scene = window?.windowScene
            DispatchQueue.main.async { [onChange] in onChange(scene) }
        }
    }
}

/// Registers a window as it shows and, in a window that took the place of
/// others, says that more windows come with Pro.
struct SceneWindowModifier: ViewModifier {
    @ObservedObject private var windows = SceneWindows.shared
    @ObservedObject private var pro = ProStore.shared
    @State private var scene: UIWindowScene?
    @State private var showsPro = false

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if windows.isReplacing(scene) {
                    WindowLimitBar(
                        showPro: { showsPro = true },
                        dismiss: { windows.dismissNotice(in: scene) })
                }
            }
            .background(SceneReader { found in
                scene = found
                if let found { windows.shown(found, proUnlocked: pro.isUnlocked) }
            })
            .sheet(isPresented: $showsPro) {
                NavigationStack {
                    ProView(store: pro)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showsPro = false }
                            }
                        }
                }
            }
    }
}

extension View {
    /// A window of the app, of which there is one without Pro.
    func sceneWindow() -> some View {
        modifier(SceneWindowModifier())
    }
}

private struct WindowLimitBar: View {
    let showPro: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.on.rectangle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("This window took the place of the one before. SumiApp Pro keeps several windows open.")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Pro", action: showPro)
                .buttonStyle(.bordered)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("windowLimit")
    }
}
