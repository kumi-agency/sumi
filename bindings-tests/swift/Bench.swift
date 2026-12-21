// Streaming benchmark for the Swift bindings, the counterpart of
// bindings-tests/kotlin/Bench.kt. It uses only the public API, so it
// compiles together with any version of the SumiFFI sources;
// scripts/bench-swift-bindings.sh builds and runs it. Prints one
// tab-separated line per case: case, microseconds.

import Foundation

// The options of SumiStream.
private let options = ParseOptions(softBreak: .space, optimisticInline: true, highlightCode: true)
private let rounds = 7
private let size = 100_000

/// Splits `text` into chunks of `count` characters.
private func chunks(_ text: String, _ count: Int) -> [String] {
    let characters = Array(text)
    return stride(from: 0, to: characters.count, by: count).map {
        String(characters[$0..<min($0 + count, characters.count)])
    }
}

private func microseconds(since start: UInt64) -> Double {
    Double(DispatchTime.now().uptimeNanoseconds - start) / 1000
}

/// Microseconds per push, the best of `rounds` runs.
private func stream(_ pieces: [String]) throws -> Double {
    var best = Double.infinity
    for _ in 0..<rounds {
        let parser = StreamParser(options: options)
        let start = DispatchTime.now().uptimeNanoseconds
        for piece in pieces {
            _ = try parser.pushDelta(chunk: piece)
        }
        best = min(best, microseconds(since: start) / Double(pieces.count))
        _ = try parser.finish()
    }
    return best
}

/// Microseconds for a whole parse, the best of `rounds` runs.
private func parseOnce(_ text: String) -> Double {
    var best = Double.infinity
    for _ in 0..<rounds {
        let start = DispatchTime.now().uptimeNanoseconds
        _ = parse(markdown: text, options: options)
        best = min(best, microseconds(since: start))
    }
    return best
}

@main
enum Bench {
    static func main() throws {
        // About 100 KB of mixed Markdown from the sumi-core test fixtures.
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let fixtures = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { try String(contentsOf: $0, encoding: .utf8) }
        var mixed = ""
        while mixed.utf16.count < size {
            for fixture in fixtures { mixed += fixture + "\n\n" }
        }
        // A code block that stays open to the end.
        var code = "```rust\n"
        var n = 0
        while code.utf16.count < size {
            code += "let value_\(n) = compute(index, &mut state); // step\n"
            n += 1
        }

        // Keep every public function in the linked program.
        precondition(!highlightCode(code: "let x = 1", language: "rust").isEmpty)
        precondition(!highlightLanguages().isEmpty)
        precondition(setTaskChecked(markdown: "text", blockId: 0, checked: true) == nil)
        precondition(renderHtml(markdown: "# Hi", title: "Notes").contains("<title>Notes</title>"))

        let cases: [(String, () throws -> Double)] = [
            ("Mixed document, 4 chars per push", { try stream(chunks(mixed, 4)) }),
            ("Mixed document, 40 chars per push", { try stream(chunks(mixed, 40)) }),
            ("Open code block, 4 chars per push", { try stream(chunks(code, 4)) }),
            ("Open code block, 40 chars per push", { try stream(chunks(code, 40)) }),
            ("parse() of the mixed document", { parseOnce(mixed) }),
        ]
        for (name, run) in cases {
            print("\(name)\t" + String(format: "%.1f", try run()))
        }
    }
}
