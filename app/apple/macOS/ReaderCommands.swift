import SwiftUI

/// The View menu items for text size and appearance.
struct ReaderCommands: Commands {
    @ObservedObject var settings: ReaderSettings

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Divider()
            Button("Actual Size") { settings.resetTextSize() }
                .keyboardShortcut("0")
            Button("Make Text Bigger") { settings.increaseTextSize() }
                .keyboardShortcut("+")
                .disabled(!settings.canIncreaseTextSize)
            Button("Make Text Smaller") { settings.decreaseTextSize() }
                .keyboardShortcut("-")
                .disabled(!settings.canDecreaseTextSize)
            Divider()
            Picker("Appearance", selection: $settings.appearance) {
                ForEach(ReaderSettings.Appearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            Toggle("High Contrast", isOn: $settings.highContrast)
        }
    }
}

/// The Settings window: how documents look, and the user's own themes
/// (SumiApp Pro).
struct SettingsView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            ThemesView(library: .shared, pro: .shared) {
                openWindow(id: ProCommands.windowID)
            }
            .frame(width: 480, height: 420)
            .tabItem { Label("Themes", systemImage: "paintpalette") }
        }
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject private var settings: ReaderSettings

    var body: some View {
        Form {
            Picker("Appearance:", selection: $settings.appearance) {
                ForEach(ReaderSettings.Appearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            Toggle("High contrast text", isOn: $settings.highContrast)
            LabeledContent("Text size:") {
                HStack {
                    Slider(value: $settings.textSize, in: ReaderSettings.textSizes, step: 1)
                        .frame(width: 180)
                    Text("\(Int(settings.textSize)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
