import SwiftUI

/// Shows how many frames per second the main thread draws, averaged over
/// the last second.
struct FrameRateView: View {
    @State private var meter = FrameMeter()

    var body: some View {
        TimelineView(.animation) { context in
            Text("\(meter.tick(context.date)) fps")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

private final class FrameMeter {
    private var frames = 0
    private var windowStart = Date()
    private var rate = 0

    func tick(_ date: Date) -> Int {
        frames += 1
        let elapsed = date.timeIntervalSince(windowStart)
        if elapsed >= 1 {
            rate = Int((Double(frames) / elapsed).rounded())
            frames = 0
            windowStart = date
        }
        return rate
    }
}
