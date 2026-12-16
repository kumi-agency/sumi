import SumiCore
import SumiSwiftUI
import SwiftUI

/// Parses a document of over 10,000 lines off the main thread and shows it
/// in a `SumiView`, which creates rows only as they scroll into view.
struct LongDocumentPage: View {
    @State private var blocks: [Block] = []
    @State private var summary = "Parsing…"

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(summary)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                FrameRateView()
            }
            .padding()
            Divider()
            SumiView(blocks: blocks)
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard blocks.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let markdown = DemoContent.longDocument()
            let lines = markdown.reduce(into: 1) { count, character in if character == "\n" { count += 1 } }
            let start = DispatchTime.now()
            let document = parse(markdown: markdown, options: nil)
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            let text = String(
                format: "%d lines · %d KB · %d blocks · parsed in %.1f ms",
                lines, markdown.utf8.count / 1024, document.blocks.count, elapsed
            )
            DispatchQueue.main.async {
                blocks = document.blocks
                summary = text
            }
        }
    }
}
