import SumiReaderKit
import SwiftUI

/// Reads a file and shows it.
struct ReaderScreen: View {
    let route: ReaderRoute
    /// Shows another file over this one, for a link to it.
    let push: (ReaderRoute) -> Void
    @EnvironmentObject private var library: FileLibrary
    @StateObject private var loader = DocumentLoader()

    var body: some View {
        Group {
            switch loader.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                FailureView(name: route.url.lastPathComponent, message: message)
            case .loaded(let model):
                ReaderContent(model: model, push: push)
            }
        }
        .navigationTitle(route.url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loader.load(route, library: library) }
    }
}

/// Reads a file off the main thread and makes its model.
final class DocumentLoader: ObservableObject {
    enum State {
        case loading
        case loaded(ReaderModel)
        case failed(String)
    }

    @Published private(set) var state = State.loading
    private var started = false

    func load(_ route: ReaderRoute, library: FileLibrary) {
        guard !started else { return }
        started = true
        let url = route.url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try DocumentReading.read(url) }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let text):
                    let model = ReaderModel(text: text, fileURL: url)
                    if let fragment = route.fragment { model.show(anchor: fragment) }
                    self.state = .loaded(model)
                case .failure(let error):
                    if Self.isGone(error) { library.forget(url) }
                    self.state = .failed(Self.message(for: error))
                }
            }
        }
    }

    /// Whether the file is missing or the app may no longer read it.
    private static func isGone(_ error: Error) -> Bool {
        !(error is DocumentReading.Failure)
    }

    private static func message(for error: Error) -> String {
        if let failure = error as? DocumentReading.Failure, let description = failure.errorDescription {
            return description
        }
        return "It may have been moved, renamed or deleted, or SumiApp can no longer read it. Open it again from the Files app or with Open File."
    }
}

private struct FailureView: View {
    let name: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("“\(name)” can’t be opened")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A document with its outline: beside it on wide screens, in a sheet on
/// narrow ones.
struct ReaderContent: View {
    @ObservedObject var model: ReaderModel
    /// Shows another file over this one, for a link to it.
    let push: (ReaderRoute) -> Void
    /// Whether the outline may stand beside the document on a wide screen.
    var allowsOutlineColumn = true
    /// Opens a Markdown file a link points to in place, returning whether
    /// it did; used inside a folder.
    var openDocument: ((URL, String?) -> Bool)?
    @EnvironmentObject private var library: FileLibrary
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    /// Whether the outline is shown beside the document on wide screens.
    @AppStorage("OutlineShown") private var outlineShown = true
    @State private var outlinePresented = false
    @State private var notice: String?
    @State private var finder = DocumentFinder()
    @ObservedObject private var pro = ProStore.shared
    @ObservedObject private var themes = ThemeLibrary.shared
    @State private var showsPro = false
    @State private var showsThemes = false
    @State private var exported: (file: ExportedFile, format: ExportFormat)?
    @State private var exportError: String?

    init(
        model: ReaderModel,
        allowsOutlineColumn: Bool = true,
        openDocument: ((URL, String?) -> Bool)? = nil,
        push: @escaping (ReaderRoute) -> Void
    ) {
        self.model = model
        self.allowsOutlineColumn = allowsOutlineColumn
        self.openDocument = openDocument
        self.push = push
    }

    private var wide: Bool { sizeClass == .regular && allowsOutlineColumn }

    var body: some View {
        HStack(spacing: 0) {
            if wide && outlineShown {
                OutlineColumn(model: model)
                    .frame(width: 280)
                Divider()
                    .ignoresSafeArea(.container, edges: .bottom)
            }
            DocumentView(
                blocks: model.blocks,
                theme: ReaderTheme.make(highContrast: highContrast, textSize: ReaderTheme.defaultTextSize, custom: customTheme),
                readableWidth: ReaderTheme.readableWidth(customTheme, textSize: ReaderTheme.defaultTextSize),
                documentURL: model.fileURL,
                access: library.access,
                scrollRequest: model.scrollRequest,
                onLinkTap: openLink,
                onTopBlockChange: { model.topBlockChanged($0) },
                onResourceDenied: { model.resourceDenied($0) },
                finder: finder
            )
            // Under the home indicator, but above the keyboard and the find
            // navigator, so that a match is never hidden by them.
            .ignoresSafeArea(.container, edges: .bottom)
            .background {
                if let page = ReaderTheme.background(customTheme, highContrast: highContrast) {
                    Color(uiColor: page).ignoresSafeArea()
                }
            }
        }
        .toolbar {
            // SumiApp Pro: export to HTML or PDF, and the user's own themes.
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(ExportFormat.allCases) { format in
                        Button {
                            export(format)
                        } label: {
                            Label(format.menuTitle, systemImage: format.systemImage)
                        }
                        .accessibilityIdentifier("export-\(format.rawValue)")
                    }
                    Divider()
                    Button {
                        showsThemes = true
                    } label: {
                        Label("Themes…", systemImage: "paintpalette")
                    }
                    .accessibilityIdentifier("themes-open")
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("more")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    finder.present()
                } label: {
                    Label("Find", systemImage: "magnifyingglass")
                }
                .keyboardShortcut("f", modifiers: .command)
                .accessibilityIdentifier("find")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if wide { outlineShown.toggle() } else { outlinePresented = true }
                } label: {
                    Label("Contents", systemImage: wide ? "sidebar.left" : "list.bullet")
                }
                .accessibilityIdentifier("contents")
            }
        }
        .sheet(isPresented: $outlinePresented) {
            NavigationStack {
                OutlineSidebar(entries: model.toc, current: model.currentHeading) { index in
                    model.scroll(to: model.toc[index].blockId)
                    outlinePresented = false
                }
                .navigationTitle("Contents")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { outlinePresented = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: wide) { isWide in
            if isWide { outlinePresented = false }
        }
        .fileExporter(
            isPresented: Binding(get: { exported != nil }, set: { if !$0 { exported = nil } }),
            document: exported?.file,
            contentType: exported?.format.contentType ?? .html,
            defaultFilename: model.title
        ) { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
        .alert(
            "Can’t Export",
            isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } }),
            presenting: exportError
        ) { _ in
            Button("OK") {}
        } message: { message in
            Text(message)
        }
        .sheet(isPresented: $showsThemes) {
            NavigationStack {
                ThemesView(library: themes, pro: pro) {
                    showsThemes = false
                    // One sheet at a time: Pro opens once Themes has gone.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showsPro = true }
                }
                .navigationTitle("Themes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showsThemes = false }
                            .accessibilityIdentifier("themesDone")
                    }
                }
            }
        }
        .sheet(isPresented: $showsPro) {
            NavigationStack {
                ProView(store: pro)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsPro = false }
                                .accessibilityIdentifier("proDone")
                        }
                    }
            }
        }
        .onChange(of: scenePhase) { phase in
            // The file may have changed in another app meanwhile.
            if phase == .active { model.reloadSoon() }
        }
        .alert(
            "Can’t Open Link",
            isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
            presenting: notice
        ) { _ in
            Button("OK") {}
        } message: { text in
            Text(text)
        }
        .onAppear { model.restorePosition() }
    }

    private var highContrast: Bool { contrast == .increased }

    /// The user's theme in use, with Pro.
    private var customTheme: CustomTheme? { themes.active(proUnlocked: pro.isUnlocked) }

    /// Makes the file and asks where to save it; without Pro, shows what
    /// Pro adds instead.
    private func export(_ format: ExportFormat) {
        guard pro.isUnlocked else {
            showsPro = true
            return
        }
        do {
            exported = (ExportedFile(data: try format.data(markdown: model.markdown, title: model.title)), format)
        } catch {
            exportError = error.localizedDescription
        }
    }

    private func openLink(_ url: URL) {
        switch LinkTarget(url: url, documentURL: model.fileURL) {
        case .heading(let fragment):
            model.scroll(toAnchor: fragment)
        case .document(let file, let fragment):
            if let openDocument, openDocument(file, fragment) {
                return
            }
            if FileManager.default.fileExists(atPath: file.path), !FileAccess.isDenied(file) {
                push(ReaderRoute(url: file, fragment: fragment))
            } else {
                notice = "SumiApp can read only the files and folders you open. Open “\(file.lastPathComponent)” with Open File, or open its folder with Open Folder to follow links between its files."
            }
        case .file(let file):
            notice = "“\(file.lastPathComponent)” is not a Markdown file. SumiApp opens Markdown and plain text files."
        case .external(let link):
            openURL(link)
        case nil:
            break
        }
    }
}
