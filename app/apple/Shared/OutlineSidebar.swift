import SumiCore
import SwiftUI

/// The headings of a document, indented by level. The section being read
/// is highlighted; clicking a heading scrolls to it.
struct OutlineSidebar: View {
    let entries: [TocEntry]
    let current: Int?
    let select: (Int) -> Void

    var body: some View {
        if entries.isEmpty {
            Text("No headings")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                List(Array(entries.enumerated()), id: \.offset) { index, entry in
                    Button {
                        select(index)
                    } label: {
                        Text(entry.text)
                            .lineLimit(2)
                            .fontWeight(index == current ? .semibold : .regular)
                            .foregroundStyle(index == current ? Color.accentColor : Color.primary)
                            .padding(.leading, CGFloat(max(0, Int(entry.level) - minimumLevel)) * 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(index == current ? .isSelected : [])
                    .id(index)
                }
                .listStyle(.sidebar)
                .onChange(of: current) { index in
                    if let index { proxy.scrollTo(index) }
                }
                .onAppear {
                    // Opened in a sheet on iOS: start at the section being
                    // read.
                    if let current { proxy.scrollTo(current, anchor: .center) }
                }
            }
        }
    }

    /// The level of the outermost headings, so that a document without an
    /// `#` heading is not indented throughout.
    private var minimumLevel: Int {
        Int(entries.map(\.level).min() ?? 1)
    }
}

/// The outline of a document, wired to its model.
struct OutlineColumn: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        OutlineSidebar(entries: model.toc, current: model.currentHeading) { index in
            model.scroll(to: model.toc[index].blockId)
        }
    }
}
