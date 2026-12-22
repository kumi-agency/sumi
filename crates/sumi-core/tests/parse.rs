//! Targeted tests of the IR produced by `parse`.

use sumi_core::{
    parse, parse_with_options, Alignment, BlockKind, ParseOptions, SoftBreak, SpanStyle,
};

#[test]
fn ids_depth_and_parents() {
    let src = "> - a\n>   - b\n";
    let doc = parse(src);
    let summary: Vec<(u64, u8, Option<u64>, String)> = doc
        .blocks
        .iter()
        .map(|b| (b.id, b.depth, b.parent_id, format!("{:?}", b.kind)))
        .collect();
    // ids are (start_offset << 8) | depth
    let id = |off: u64, depth: u64| (off << 8) | depth;
    assert_eq!(summary[0], (id(0, 0), 0, None, "BlockQuote".into()));
    assert_eq!(summary[1].0, id(2, 1));
    assert_eq!(summary[1].2, Some(id(0, 0)));
    assert!(summary[1].3.starts_with("List"));
    assert_eq!(summary[2].0, id(2, 2));
    assert_eq!(summary[2].2, Some(summary[1].0));
    for b in &doc.blocks {
        if let Some(parent) = b.parent_id {
            let p = doc
                .blocks
                .iter()
                .find(|x| x.id == parent)
                .expect("parent exists");
            assert_eq!(p.depth + 1, b.depth);
            assert!(p.kind.is_container());
        }
    }
    let mut ids: Vec<u64> = doc.blocks.iter().map(|b| b.id).collect();
    ids.sort_unstable();
    ids.dedup();
    assert_eq!(ids.len(), doc.blocks.len(), "ids are unique");
}

#[test]
fn table_of_contents() {
    let doc = parse("# One\n\ntext\n\n## Two *em*\n\nThree\n-----\n");
    let toc: Vec<(u8, &str)> = doc.toc.iter().map(|e| (e.level, e.text.as_str())).collect();
    assert_eq!(toc, vec![(1, "One"), (2, "Two em"), (2, "Three")]);
    for e in &doc.toc {
        assert!(doc.blocks.iter().any(|b| b.id == e.block_id));
    }
}

#[test]
fn soft_break_option() {
    let src = "one\ntwo  \nthree";
    assert_eq!(parse(src).blocks[0].text.raw, "one two\nthree");
    let opts = ParseOptions {
        soft_break: SoftBreak::Newline,
        ..ParseOptions::default()
    };
    assert_eq!(
        parse_with_options(src, &opts).blocks[0].text.raw,
        "one\ntwo\nthree"
    );
}

#[test]
fn table_structure() {
    let doc = parse("| l | c | r | n |\n|:--|:-:|--:|---|\n| 1 | 2 | 3 | 4 |\n| 5 |\n");
    assert_eq!(doc.blocks.len(), 1);
    let BlockKind::Table {
        alignments,
        header,
        rows,
    } = &doc.blocks[0].kind
    else {
        panic!("expected a table");
    };
    assert_eq!(
        alignments,
        &vec![
            Alignment::Left,
            Alignment::Center,
            Alignment::Right,
            Alignment::None
        ]
    );
    assert_eq!(
        header.iter().map(|c| c.raw.as_str()).collect::<Vec<_>>(),
        ["l", "c", "r", "n"]
    );
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[1].cells.len(), 4, "short rows are padded");
}

#[test]
fn code_blocks() {
    let doc = parse("```rust title=x\nfn main() {}\n```\n\n    indented\n");
    assert_eq!(
        doc.blocks[0].kind,
        BlockKind::CodeBlock {
            language: Some("rust".into()),
            fenced: true
        }
    );
    assert_eq!(doc.blocks[0].text.raw, "fn main() {}");
    assert!(doc.blocks[0].text.spans.is_empty());
    assert_eq!(
        doc.blocks[1].kind,
        BlockKind::CodeBlock {
            language: None,
            fenced: false
        }
    );
    assert_eq!(doc.blocks[1].text.raw, "indented");
}

#[test]
fn tasks_and_tightness() {
    let doc = parse("- [ ] a\n- [x] b\n\n1. one\n\n2. two\n");
    let kinds: Vec<&BlockKind> = doc.blocks.iter().map(|b| &b.kind).collect();
    assert_eq!(
        kinds[0],
        &BlockKind::List {
            ordered: false,
            start: 1,
            tight: true
        }
    );
    assert_eq!(kinds[1], &BlockKind::ListItem { task: Some(false) });
    assert_eq!(kinds[3], &BlockKind::ListItem { task: Some(true) });
    assert_eq!(
        kinds[5],
        &BlockKind::List {
            ordered: true,
            start: 1,
            tight: false
        }
    );
}

#[test]
fn links_images_and_html() {
    let doc = parse("[a](/u \"t\") ![alt *x*](/i.png) <b>x</b> <https://e.x>");
    let styles: Vec<&SpanStyle> = doc.blocks[0].text.spans.iter().map(|s| &s.style).collect();
    assert_eq!(
        styles[0],
        &SpanStyle::Link {
            url: "/u".into(),
            title: "t".into()
        }
    );
    assert_eq!(
        styles[1],
        &SpanStyle::Image {
            url: "/i.png".into(),
            title: String::new()
        }
    );
    assert_eq!(styles[2], &SpanStyle::Emphasis);
    assert_eq!(styles[3], &SpanStyle::Html);
    assert_eq!(styles[4], &SpanStyle::Html);
    assert!(matches!(styles[5], SpanStyle::Link { url, .. } if url == "https://e.x"));
    assert_eq!(doc.blocks[0].text.raw, "a alt x <b>x</b> https://e.x");
}

#[test]
fn unresolved_reference_is_plain_text() {
    let doc = parse("[nope] and [yes]\n\n[yes]: /y\n");
    let t = &doc.blocks[0].text;
    assert_eq!(t.raw, "[nope] and yes");
    assert_eq!(t.spans.len(), 1);
}

#[test]
fn lone_cr_line_endings() {
    assert_eq!(parse("a\rb").blocks, parse("a\nb").blocks);
    assert_eq!(parse("# h\r\rp\r").blocks, parse("# h\n\np\n").blocks);
}

fn with_math(src: &str) -> sumi_core::Document {
    let options = ParseOptions {
        math: true,
        ..ParseOptions::default()
    };
    parse_with_options(src, &options)
}

#[test]
fn math_is_off_by_default() {
    let doc = parse("a $x$ b\n\n$$y$$\n\n```math\nz\n```\n");
    assert_eq!(doc.blocks[0].text.raw, "a $x$ b");
    assert!(doc.blocks[0].text.spans.is_empty());
    assert_eq!(doc.blocks[1].kind, BlockKind::Paragraph);
    assert!(
        matches!(&doc.blocks[2].kind, BlockKind::CodeBlock { language: Some(l), .. } if l == "math")
    );
}

#[test]
fn inline_math_is_one_placeholder() {
    let doc = with_math("a $x^2$ b $$y$$ 😀 $z$");
    let t = &doc.blocks[0].text;
    assert_eq!(t.raw, "a \u{FFFC} b \u{FFFC} 😀 \u{FFFC}");
    let spans: Vec<(u32, u32, &SpanStyle)> = t
        .spans
        .iter()
        .map(|s| (s.utf16_start, s.utf16_end, &s.style))
        .collect();
    assert_eq!(
        spans,
        vec![
            (
                2,
                3,
                &SpanStyle::Math {
                    latex: "x^2".into(),
                    display: false
                }
            ),
            (
                6,
                7,
                &SpanStyle::Math {
                    latex: "y".into(),
                    display: true
                }
            ),
            (
                11,
                12,
                &SpanStyle::Math {
                    latex: "z".into(),
                    display: false
                }
            ),
        ]
    );
    assert_eq!(t.plain_text(), "a $x^2$ b $$y$$ 😀 $z$");
}

#[test]
fn display_math_paragraphs_and_math_code_blocks_are_math_blocks() {
    let doc = with_math("$$\n\\frac{a}{b}\n$$\n\n```math\nE = mc^2\n```\n\n~~~ math\n\\pi\n~~~\n");
    let blocks: Vec<(&BlockKind, &str)> = doc
        .blocks
        .iter()
        .map(|b| (&b.kind, b.text.raw.as_str()))
        .collect();
    assert_eq!(
        blocks,
        vec![
            (&BlockKind::Math, "\\frac{a}{b}"),
            (&BlockKind::Math, "E = mc^2"),
            (&BlockKind::Math, "\\pi"),
        ]
    );
    assert!(doc.blocks.iter().all(|b| b.text.spans.is_empty()));
}

#[test]
fn dollar_amounts_stay_text() {
    let doc = with_math("from $5 to $10, or \\$x\\$");
    assert_eq!(doc.blocks[0].text.raw, "from $5 to $10, or $x$");
    assert!(doc.blocks[0].text.spans.is_empty());
}

#[test]
fn headings_with_math_show_the_source_in_the_outline() {
    let doc = with_math("## Area $\\pi r^2$\n");
    assert_eq!(doc.toc[0].text, "Area $\\pi r^2$");
}

#[test]
fn mermaid_code_blocks_are_diagrams_when_asked_for() {
    let src =
        "```mermaid\ngraph TD\n  A --> B\n```\n\n~~~ Mermaid title\npie\n~~~\n\n    mermaid\n";
    assert!(matches!(
        &parse(src).blocks[0].kind,
        BlockKind::CodeBlock { language: Some(l), fenced: true } if l == "mermaid"
    ));
    let options = ParseOptions {
        diagrams: true,
        ..ParseOptions::default()
    };
    let doc = parse_with_options(src, &options);
    assert_eq!(doc.blocks[0].kind, BlockKind::Diagram);
    assert_eq!(doc.blocks[0].text.raw, "graph TD\n  A --> B");
    assert!(doc.blocks[0].text.spans.is_empty());
    assert_eq!(doc.blocks[1].kind, BlockKind::Diagram);
    assert!(matches!(
        doc.blocks[2].kind,
        BlockKind::CodeBlock { fenced: false, .. }
    ));
}
