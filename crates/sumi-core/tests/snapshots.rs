//! Snapshot tests of the IR for every fixture document.

mod common;

use std::fmt::Write;

use sumi_core::{parse_with_options, Block, BlockKind, ParseOptions, SpanStyle, StyledText};

/// A compact, readable rendering of the IR for snapshots.
fn render(blocks: &[Block]) -> String {
    let mut out = String::new();
    for b in blocks {
        let indent = "  ".repeat(b.depth as usize);
        let parent = b.parent_id.map_or("-".to_string(), |p| p.to_string());
        writeln!(out, "{indent}#{} parent={parent} {}", b.id, kind(&b.kind)).unwrap();
        if let BlockKind::Table { header, rows, .. } = &b.kind {
            writeln!(out, "{indent}  | {}", cells(header)).unwrap();
            for row in rows {
                writeln!(out, "{indent}  | {}", cells(&row.cells)).unwrap();
            }
        }
        if !b.text.raw.is_empty() {
            writeln!(out, "{indent}  {:?}", b.text.raw).unwrap();
            for s in &b.text.spans {
                writeln!(
                    out,
                    "{indent}    [{}..{}) {}",
                    s.utf16_start,
                    s.utf16_end,
                    style(&s.style)
                )
                .unwrap();
            }
        }
    }
    out
}

fn kind(k: &BlockKind) -> String {
    match k {
        BlockKind::Table { alignments, .. } => format!("Table {alignments:?}"),
        other => format!("{other:?}"),
    }
}

fn cells(cells: &[StyledText]) -> String {
    cells
        .iter()
        .map(|c| {
            let spans: Vec<String> = c
                .spans
                .iter()
                .map(|s| format!("[{}..{}) {}", s.utf16_start, s.utf16_end, style(&s.style)))
                .collect();
            if spans.is_empty() {
                format!("{:?}", c.raw)
            } else {
                format!("{:?} {}", c.raw, spans.join(" "))
            }
        })
        .collect::<Vec<_>>()
        .join(" | ")
}

fn style(s: &SpanStyle) -> String {
    match s {
        SpanStyle::Link { url, title } if title.is_empty() => format!("Link {url}"),
        SpanStyle::Link { url, title } => format!("Link {url} {title:?}"),
        SpanStyle::Image { url, title } if title.is_empty() => format!("Image {url}"),
        SpanStyle::Image { url, title } => format!("Image {url} {title:?}"),
        other => format!("{other:?}"),
    }
}

#[test]
fn fixture_snapshots() {
    for (name, text) in common::fixtures() {
        // Math is opt-in; only its own fixture turns it on.
        let options = ParseOptions {
            math: name.starts_with("math"),
            diagrams: name.starts_with("math"),
            ..ParseOptions::default()
        };
        let doc = parse_with_options(&text, &options);
        let mut rendered = render(&doc.blocks);
        if !doc.toc.is_empty() {
            rendered.push_str("\ntoc:\n");
            for e in &doc.toc {
                writeln!(rendered, "  h{} {:?} -> #{}", e.level, e.text, e.block_id).unwrap();
            }
        }
        insta::assert_snapshot!(name.trim_end_matches(".md"), rendered);
    }
}
