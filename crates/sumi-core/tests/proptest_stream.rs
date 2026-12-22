//! Property-based streaming equivalence on generated documents.

mod common;

use common::*;
use proptest::prelude::*;
use sumi_core::{ParseOptions, SoftBreak};

/// Line-level building blocks chosen to hit tricky interactions: setext
/// underlines, tables, lazy continuations, list tightness, fences, HTML
/// blocks, reference definitions (including duplicates and multi-line
/// titles), CRLF and lone CR line endings, CJK and ZWJ emoji.
const LINES: &[&str] = &[
    "",
    "",
    "   ",
    "paragraph text",
    "more *emphasis* and **strong** text",
    "中文 **粗体** 👩‍👩‍👧 `代码`",
    "===",
    "---",
    "--",
    "- ",
    "-",
    "| a | b |",
    "|---|:-:|",
    "a | b",
    "--- | ---",
    "# Heading",
    "## Heading ##",
    "> quote",
    ">",
    "> > nested",
    "- item",
    "  - nested item",
    "    deep continuation",
    "* star item",
    "1. ordered",
    "2) other delimiter",
    "- [ ] task",
    "- [x] done",
    "```",
    "```rust",
    "~~~",
    "    indented code",
    "<div>",
    "</div>",
    "<pre>",
    "</pre>",
    "<!-- comment",
    "-->",
    "[foo]: https://example.com/a",
    "[Foo]: https://example.com/b 'title'",
    "[bar]: <https://example.com/c d>",
    "  \"title on next line\"",
    "[baz]:",
    "  https://example.com/after-break",
    "see [foo] and [bar][] and [x][baz] and ![img][foo]",
    "[foo]",
    "[unknown] ref",
    "***",
    "text with trailing spaces  ",
    "backslash break\\",
    "<https://auto.example>",
    "[inline](https://example.com \"t\") link",
    "**[bold link with `code`](https://example.com)**",
    "Euler $e^{i\\pi} + 1 = 0$ and $`a+b`$",
    "$$",
    "\\frac{a}{b} = $$",
    "$$x^2$$",
    "costs $5 and $10",
    "```math",
    "- $$\\int_0^1 f$$",
    "```mermaid",
    "- ~~~ mermaid",
];

const ENDINGS: &[&str] = &["\n", "\n", "\n", "\n", "\r\n", "\r"];

fn document() -> impl Strategy<Value = String> {
    prop::collection::vec((0..LINES.len(), 0..ENDINGS.len()), 0..40).prop_map(|parts| {
        let mut s = String::new();
        let n = parts.len();
        for (i, (line, ending)) in parts.into_iter().enumerate() {
            s.push_str(LINES[line]);
            // Sometimes leave the last line unterminated.
            if i + 1 < n || ending % 2 == 0 {
                s.push_str(ENDINGS[ending]);
            }
        }
        s
    })
}

/// Number of cases per property; override with `SUMI_PROPTEST_CASES`.
fn cases() -> u32 {
    std::env::var("SUMI_PROPTEST_CASES")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(2000)
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(cases()))]

    #[test]
    fn random_chunks_match_parse(doc in document(), sizes in prop::collection::vec(1usize..24, 1..16)) {
        let chunks = chunk_by_sizes(&doc, &sizes);
        assert_stream_eq("generated", &doc, &chunks, &ParseOptions::default());
    }

    #[test]
    fn char_by_char_matches_parse(doc in document()) {
        let opts = ParseOptions {
            soft_break: SoftBreak::Newline,
            optimistic_inline: true,
            math: true,
            diagrams: true,
        };
        assert_stream_eq("generated", &doc, &chunk_by_char(&doc), &opts);
    }

    #[test]
    fn random_chunks_with_math_match_parse(doc in document(), sizes in prop::collection::vec(1usize..24, 1..16)) {
        let chunks = chunk_by_sizes(&doc, &sizes);
        let opts = ParseOptions { math: true, diagrams: true, ..ParseOptions::default() };
        assert_stream_eq("generated", &doc, &chunks, &opts);
    }
}
