import SumiCore
import SumiSwiftUI
import SwiftUI

/// Streams the demo reply into a `SumiView` at a set number of tokens per
/// second. Scroll while it streams: finished blocks should not move.
struct StreamingPage: View {
    @StateObject private var model = StreamingModel()

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button(model.isRunning ? "Pause" : "Start") { model.toggle() }
                    Button("Restart") { model.restart() }
                    Spacer()
                    FrameRateView()
                }
                HStack {
                    Text("\(Int(model.tokensPerSecond)) tokens/s")
                        .monospacedDigit()
                        .frame(width: 110, alignment: .leading)
                    Slider(value: $model.tokensPerSecond, in: 20...1000)
                }
                StreamStats(stream: model.stream, sent: model.sent, total: model.tokenCount)
            }
            .padding()
            Divider()
            StreamDocument(stream: model.stream)
        }
    }
}

private struct StreamDocument: View {
    @ObservedObject var stream: SumiStream

    var body: some View {
        SumiView(blocks: stream.blocks)
    }
}

private struct StreamStats: View {
    @ObservedObject var stream: SumiStream
    let sent: Int
    let total: Int

    var body: some View {
        Text("\(sent)/\(total) tokens · \(stream.blocks.count) blocks · \(stream.frozenCount) frozen"
            + (stream.isFinished ? " · finished" : ""))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}

final class StreamingModel: ObservableObject {
    @Published private(set) var stream = StreamingModel.makeStream()
    @Published private(set) var isRunning = false
    @Published private(set) var sent = 0
    @Published var tokensPerSecond: Double = 100

    // The reply five times over: about 2,500 tokens, 25 seconds at 100 tokens/s.
    private let tokens = DemoContent.tokens(DemoContent.longDocument(sections: 5))
    private var timer: Timer?
    private var lastTick = Date()
    private var budget = 0.0

    var tokenCount: Int { tokens.count }

    private static func makeStream() -> SumiStream {
        SumiStream(options: ParseOptions(softBreak: .space, optimisticInline: true, highlightCode: true))
    }

    func toggle() {
        if isRunning {
            pause()
        } else if sent >= tokens.count {
            restart()
        } else {
            resume()
        }
    }

    func restart() {
        pause()
        stream = Self.makeStream()
        sent = 0
        budget = 0
        resume()
    }

    private func resume() {
        lastTick = Date()
        isRunning = true
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
        isRunning = false
    }

    private func tick() {
        let now = Date()
        budget += now.timeIntervalSince(lastTick) * tokensPerSecond
        lastTick = now
        var chunk = ""
        var next = sent
        while budget >= 1, next < tokens.count {
            chunk += tokens[next]
            next += 1
            budget -= 1
        }
        if !chunk.isEmpty {
            stream.push(chunk)
            sent = next
        }
        if sent >= tokens.count {
            stream.finish()
            pause()
        }
    }
}
