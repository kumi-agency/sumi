//! UTF-16 offset checks with CJK text, emoji and ZWJ sequences.

mod common;

use sumi_core::{parse, utf16_len, Block, BlockKind, SpanStyle, StyledText};

/// The text covered by a span, decoded from UTF-16 offsets.
fn covered(text: &StyledText, start: u32, end: u32) -> String {
    let units: Vec<u16> = text.raw.encode_utf16().collect();
    String::from_utf16(&units[start as usize..end as usize]).expect("span splits a surrogate pair")
}

fn all_texts(blocks: &[Block]) -> Vec<&StyledText> {
    let mut out = Vec::new();
    for b in blocks {
        out.push(&b.text);
        if let BlockKind::Table { header, rows, .. } = &b.kind {
            out.extend(header.iter());
            out.extend(rows.iter().flat_map(|r| r.cells.iter()));
        }
    }
    out
}

#[test]
fn spans_are_in_bounds_and_on_scalar_boundaries() {
    for (name, text) in common::fixtures() {
        for t in all_texts(&parse(&text).blocks) {
            let len = utf16_len(&t.raw);
            assert_eq!(len, t.utf16_len());
            assert_eq!(len as usize, t.raw.encode_utf16().count());
            for s in &t.spans {
                assert!(s.utf16_start <= s.utf16_end, "{name}: inverted span");
                assert!(
                    s.utf16_end <= len,
                    "{name}: span past the end of {:?}",
                    t.raw
                );
                // Decoding fails if a boundary falls inside a surrogate pair.
                covered(t, s.utf16_start, s.utf16_end);
            }
            let starts: Vec<u32> = t.spans.iter().map(|s| s.utf16_start).collect();
            assert!(
                starts.windows(2).all(|w| w[0] <= w[1]),
                "{name}: spans unsorted"
            );
        }
    }
}

#[test]
fn cjk_styles() {
    let doc = parse("中文段落，包含**粗体**和*斜体*以及`代码`。");
    let t = &doc.blocks[0].text;
    assert_eq!(t.raw, "中文段落，包含粗体和斜体以及代码。");
    let got: Vec<(String, &SpanStyle)> = t
        .spans
        .iter()
        .map(|s| (covered(t, s.utf16_start, s.utf16_end), &s.style))
        .collect();
    assert_eq!(
        got,
        vec![
            ("粗体".to_string(), &SpanStyle::Strong),
            ("斜体".to_string(), &SpanStyle::Emphasis),
            ("代码".to_string(), &SpanStyle::Code),
        ]
    );
    // Each CJK character is one UTF-16 unit.
    assert_eq!((t.spans[0].utf16_start, t.spans[0].utf16_end), (7, 9));
}

#[test]
fn zwj_emoji_offsets() {
    // 👨‍👩‍👧‍👦 is 7 scalars and 11 UTF-16 units.
    let family = "👨\u{200d}👩\u{200d}👧\u{200d}👦";
    assert_eq!(utf16_len(family), 11);
    let doc = parse(&format!("{family} **bold {family}** `🇯🇵` *👍🏽*"));
    let t = &doc.blocks[0].text;
    let spans: Vec<(u32, u32, String)> = t
        .spans
        .iter()
        .map(|s| {
            (
                s.utf16_start,
                s.utf16_end,
                covered(t, s.utf16_start, s.utf16_end),
            )
        })
        .collect();
    assert_eq!(
        spans,
        vec![
            (12, 28, format!("bold {family}")),
            (29, 33, "🇯🇵".to_string()),
            (34, 38, "👍🏽".to_string()),
        ]
    );
}

#[test]
fn nested_bold_link_with_inline_code() {
    let doc = parse("前 **[粗体链接 `code` 👩‍💻](https://example.com/中文)** 后");
    let t = &doc.blocks[0].text;
    assert_eq!(t.raw, "前 粗体链接 code 👩\u{200d}💻 后");
    let got: Vec<(String, String)> = t
        .spans
        .iter()
        .map(|s| {
            (
                covered(t, s.utf16_start, s.utf16_end),
                format!("{:?}", s.style),
            )
        })
        .collect();
    assert_eq!(got[0].0, "粗体链接 code 👩\u{200d}💻");
    assert_eq!(got[0].1, "Strong");
    assert_eq!(got[1].0, "粗体链接 code 👩\u{200d}💻");
    assert!(got[1].1.starts_with("Link"));
    assert_eq!(got[2], ("code".to_string(), "Code".to_string()));
}

#[test]
fn table_cells_have_their_own_offsets() {
    let doc = parse("| a | b |\n|---|---|\n| 👩‍👩‍👧 **x** | 中**文** |\n");
    let BlockKind::Table { rows, .. } = &doc.blocks[0].kind else {
        panic!("expected a table");
    };
    let c0 = &rows[0].cells[0];
    assert_eq!(
        covered(c0, c0.spans[0].utf16_start, c0.spans[0].utf16_end),
        "x"
    );
    assert_eq!((c0.spans[0].utf16_start, c0.spans[0].utf16_end), (9, 10));
    let c1 = &rows[0].cells[1];
    assert_eq!((c1.spans[0].utf16_start, c1.spans[0].utf16_end), (1, 2));
}
