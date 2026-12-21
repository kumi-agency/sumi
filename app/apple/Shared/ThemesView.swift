import SumiReaderKit
import SwiftUI
import UniformTypeIdentifiers

/// The user's themes (SumiApp Pro): pick the one documents use, make a new
/// one, change, share or delete one, or add one from a `.sumitheme` file.
/// Without Pro the list says what themes do and offers Pro.
struct ThemesView: View {
    @ObservedObject var library: ThemeLibrary
    @ObservedObject var pro: ProStore
    /// Shows what Pro adds.
    var showPro: () -> Void
    @State private var editing: CustomTheme?
    @State private var importing = false
    @State private var exporting: (file: ThemeFile, name: String)?
    @State private var message: String?

    var body: some View {
        content
            .sheet(item: $editing) { theme in
                ThemeEditor(theme: theme) { saved in
                    library.save(saved)
                    library.select(saved.id)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [CustomTheme.contentType, .json]) { result in
                switch result {
                case .success(let url):
                    readTheme(at: url)
                case .failure(let error):
                    message = error.localizedDescription
                }
            }
            .fileExporter(
                isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                document: exporting?.file,
                contentType: CustomTheme.contentType,
                defaultFilename: exporting?.name
            ) { result in
                if case .failure(let error) = result { message = error.localizedDescription }
            }
            .alert(
                "Can’t Use the Theme",
                isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }),
                presenting: message
            ) { _ in
                Button("OK") {}
            } message: { text in
                Text(text)
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        // In the Settings window, which has no toolbar of its own.
        VStack(spacing: 0) {
            list
            Divider()
            HStack {
                newButton
                importButton
                Spacer()
            }
            .padding(10)
        }
        #else
        list
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    importButton
                    newButton
                }
            }
        #endif
    }

    private var newButton: some View {
        Button {
            newTheme()
        } label: {
            Label("New Theme…", systemImage: "plus")
        }
        .accessibilityIdentifier("themeNew")
    }

    private var importButton: some View {
        Button {
            importTheme()
        } label: {
            Label("Import Theme…", systemImage: "square.and.arrow.down")
        }
        .accessibilityIdentifier("themeImport")
    }

    private var list: some View {
        List {
            if !pro.isUnlocked {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(ProFeature.customThemes.title, systemImage: ProFeature.customThemes.systemImage)
                            .font(.headline)
                        Text(ProFeature.customThemes.detail)
                            .foregroundStyle(.secondary)
                        Button("Show SumiApp Pro", action: showPro)
                            .accessibilityIdentifier("themesShowPro")
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                row(nil, name: "SumiApp", detail: "The standard look, in the system font")
                ForEach(library.themes) { theme in
                    row(theme, name: theme.name, detail: detail(of: theme))
                        .contextMenu { actions(for: theme) }
                        #if os(iOS)
                        .swipeActions {
                            Button(role: .destructive) {
                                library.delete(theme.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                editing = theme
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                        }
                        #endif
                }
            } footer: {
                if pro.isUnlocked && !library.themes.isEmpty {
                    Text(Self.hint)
                }
            }
        }
        .accessibilityIdentifier("themes")
    }

    #if os(iOS)
    private static let hint = "Swipe a theme to change or delete it. Touch and hold it to share it as a file."
    #else
    private static let hint = "Control-click a theme to change, share or delete it."
    #endif

    private func row(_ theme: CustomTheme?, name: String, detail: String) -> some View {
        let selected = theme?.id == library.selectedID
        return Button {
            select(theme)
        } label: {
            HStack(spacing: 12) {
                ThemeSwatch(theme: theme)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(theme == nil ? "theme-standard" : "theme-\(name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func actions(for theme: CustomTheme) -> some View {
        Button {
            editing = theme
        } label: {
            Label("Edit…", systemImage: "pencil")
        }
        Button {
            var copy = theme
            copy.id = UUID()
            copy.name = theme.name + " Copy"
            editing = copy
        } label: {
            Label("Duplicate…", systemImage: "plus.square.on.square")
        }
        Button {
            share(theme)
        } label: {
            Label("Export…", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) {
            library.delete(theme.id)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    private func detail(of theme: CustomTheme) -> String {
        var parts = [theme.font.title, String(format: "%.1f line spacing", theme.lineSpacing)]
        if let width = theme.lineWidth { parts.append("lines of \(width) characters") }
        return parts.joined(separator: ", ")
    }

    private func select(_ theme: CustomTheme?) {
        guard pro.isUnlocked || theme == nil else {
            showPro()
            return
        }
        library.select(theme?.id)
    }

    private func newTheme() {
        guard pro.isUnlocked else {
            showPro()
            return
        }
        editing = library.newTheme()
    }

    private func importTheme() {
        guard pro.isUnlocked else {
            showPro()
            return
        }
        importing = true
    }

    private func share(_ theme: CustomTheme) {
        do {
            exporting = (try ThemeFile(theme: theme), theme.fileName)
        } catch {
            message = error.localizedDescription
        }
    }

    private func readTheme(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let theme = try library.importTheme(from: Data(contentsOf: url))
            library.select(theme.id)
        } catch {
            message = error.localizedDescription
        }
    }
}

/// A small sample of a theme: its text on its page.
struct ThemeSwatch: View {
    let theme: CustomTheme?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = theme.map { scheme == .dark ? ($0.dark ?? $0.light) : $0.light }
        Text("Aa")
            .font(font)
            .foregroundStyle(colors.map { Color(themeHex: $0.text) } ?? .primary)
            .frame(width: 40, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(colors.map { Color(themeHex: $0.background) } ?? Color.secondary.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.secondary.opacity(0.3))
            )
            .accessibilityHidden(true)
    }

    private var font: Font {
        switch theme?.font ?? .system {
        case .system: return .system(.body)
        case .serif: return .system(.body, design: .serif)
        case .rounded: return .system(.body, design: .rounded)
        case .monospaced: return .system(.body, design: .monospaced)
        }
    }
}

/// Makes or changes a theme.
struct ThemeEditor: View {
    @State var theme: CustomTheme
    var save: (CustomTheme) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $theme.name)
                        .accessibilityIdentifier("themeName")
                    Picker("Font", selection: $theme.font) {
                        ForEach(CustomTheme.Font.allCases) { font in
                            Text(font.title).tag(font)
                        }
                    }
                    LabeledContent("Line spacing") {
                        HStack {
                            Slider(value: $theme.lineSpacing, in: CustomTheme.lineSpacingRange, step: 0.1)
                            Text(String(format: "%.1f", theme.lineSpacing))
                                .monospacedDigit()
                                .frame(minWidth: 32, alignment: .trailing)
                        }
                    }
                    Toggle("Limit line length", isOn: limitsWidth)
                    if let width = theme.lineWidth {
                        Stepper(
                            "About \(width) characters a line",
                            value: Binding(get: { width }, set: { theme.lineWidth = $0 }),
                            in: CustomTheme.lineWidthRange,
                            step: 4)
                    }
                }
                Section("Colors") {
                    colorPickers(Binding(get: { theme.light }, set: { theme.light = $0 }))
                }
                Section {
                    Toggle("Own colors in dark mode", isOn: hasDarkColors)
                    if theme.dark != nil {
                        colorPickers(Binding(get: { theme.dark ?? theme.light }, set: { theme.dark = $0 }))
                    }
                } header: {
                    Text("Dark Mode")
                } footer: {
                    if theme.dark == nil {
                        Text("In dark mode, documents use SumiApp’s own dark colors.")
                    }
                }
                Section("Preview") {
                    ThemePreview(theme: theme)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(theme.name.isEmpty ? "Theme" : theme.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = theme
                        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if saved.name.isEmpty { saved.name = "My Theme" }
                        save(saved)
                        dismiss()
                    }
                    .accessibilityIdentifier("themeSave")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 560)
        #endif
    }

    private var limitsWidth: Binding<Bool> {
        Binding(get: { theme.lineWidth != nil }, set: { theme.lineWidth = $0 ? 80 : nil })
    }

    private var hasDarkColors: Binding<Bool> {
        Binding(
            get: { theme.dark != nil },
            set: { theme.dark = $0 ? (CustomTheme.sepia().dark ?? theme.light) : nil })
    }

    @ViewBuilder
    private func colorPickers(_ colors: Binding<CustomTheme.Colors>) -> some View {
        picker("Text", colors.text)
        picker("Background", colors.background)
        picker("Links", colors.accent)
        picker("Code background", colors.code)
    }

    private func picker(_ title: String, _ hex: Binding<String>) -> some View {
        ColorPicker(
            title,
            selection: Binding(get: { Color(themeHex: hex.wrappedValue) }, set: { hex.wrappedValue = $0.themeHex }),
            supportsOpacity: false)
    }
}

/// A few lines in a theme's light colors, to see a change as it is made.
private struct ThemePreview: View {
    let theme: CustomTheme

    var body: some View {
        let colors = theme.light
        VStack(alignment: .leading, spacing: 8) {
            Text("A heading")
                .font(font(.title3).weight(.semibold))
            (Text("Body text and a ") + Text("link").foregroundColor(Color(themeHex: colors.accent))
                + Text(", to see how the lines of a paragraph sit together."))
                .lineSpacing(CGFloat(theme.extraLineSpacing(textSize: 15)))
            Text("let answer = 42")
                .font(.system(.callout, design: .monospaced))
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color(themeHex: colors.code)))
        }
        .font(font(.body))
        .foregroundStyle(Color(themeHex: colors.text))
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(themeHex: colors.background)))
        .accessibilityElement(children: .combine)
    }

    private func font(_ style: Font.TextStyle) -> Font {
        switch theme.font {
        case .system: return .system(style)
        case .serif: return .system(style, design: .serif)
        case .rounded: return .system(style, design: .rounded)
        case .monospaced: return .system(style, design: .monospaced)
        }
    }
}
