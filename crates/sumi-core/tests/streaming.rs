//! Streaming equivalence: any chunking of any input, with every patch
//! applied, must produce exactly the blocks of a one-pass `parse()`.

mod common;

use common::*;
use sumi_core::{parse_with_options, BlockKind, ParseOptions, SoftBreak, StreamParser};

fn options() -> Vec<ParseOptions> {
    vec![
        ParseOptions::default(),
        ParseOptions {
            soft_break: SoftBreak::Newline,
            ..ParseOptions::default()
        },
        ParseOptions {
            optimistic_inline: true,
            ..ParseOptions::default()
        },
        ParseOptions {
            optimistic_inline: true,
            math: true,
            diagrams: true,
            ..ParseOptions::default()
        },
    ]
}

#[test]
fn fixtures_char_by_char() {
    for (name, text) in fixtures() {
        for opts in options() {
            assert_stream_eq(&name, &text, &chunk_by_char(&text), &opts);
        }
    }
}

#[test]
fn fixtures_word_by_word() {
    for (name, text) in fixtures() {
        assert_stream_eq(
            &name,
            &text,
            &chunk_by_word(&text),
            &ParseOptions::default(),
        );
    }
}

#[test]
fn fixtures_random_micro_batches() {
    for (name, text) in fixtures() {
        for seed in 0..64 {
            let mut rng = Rng::new(seed);
            let sizes: Vec<usize> = (0..32).map(|_| 1 + rng.below(48) as usize).collect();
            let chunks = chunk_by_sizes(&text, &sizes);
            let options = ParseOptions {
                math: seed % 2 == 1,
                diagrams: seed % 2 == 1,
                ..ParseOptions::default()
            };
            assert_stream_eq(&name, &text, &chunks, &options);
        }
    }
}

#[test]
fn fixtures_every_single_split_point() {
    for (name, text) in fixtures() {
        for (i, _) in text.char_indices().skip(1) {
            let chunks = [&text[..i], &text[i..]];
            assert_stream_eq(&name, &text, &chunks, &ParseOptions::default());
        }
    }
}

#[test]
fn whole_text_in_one_chunk_and_empty_chunks() {
    for (name, text) in fixtures() {
        assert_stream_eq(&name, &text, &[&text], &ParseOptions::default());
        assert_stream_eq(&name, &text, &["", &text, ""], &ParseOptions::default());
    }
}

#[test]
fn empty_stream() {
    assert_stream_eq("empty", "", &[], &ParseOptions::default());
    assert_stream_eq("empty chunks", "", &["", ""], &ParseOptions::default());
}

#[test]
fn freezes_settled_blocks_while_streaming() {
    let mut parser = StreamParser::default();
    let p1 = parser
        .push_delta("# Title\n\nFirst paragraph.\n\n")
        .unwrap();
    assert_eq!(
        p1.frozen_len, 1,
        "heading is frozen once the paragraph starts"
    );
    assert_eq!(p1.tail.len(), 2);

    let p2 = parser.push_delta("Second").unwrap();
    assert_eq!(p2.frozen_len, 1, "incomplete line freezes nothing more");
    assert_eq!(p2.unchanged_prefix_len, 2);
    assert_eq!(p2.tail.len(), 1);

    let p3 = parser.push_delta(" paragraph.\n").unwrap();
    assert_eq!(p3.frozen_len, 2, "the first paragraph is now settled");
    // Only the new end of the second paragraph is sent.
    assert_eq!(p3.unchanged_prefix_len, 3);
    assert!(p3.tail.is_empty());
    let edit = p3.text_edit.unwrap();
    assert_eq!((edit.keep_bytes, edit.remove_utf16), (6, 0));
    assert_eq!(edit.insert, " paragraph.");

    let p4 = parser.finish().unwrap();
    assert_eq!(p4.frozen_len, 3);
    assert!(p4.tail.is_empty(), "nothing changed at finish");
    assert_eq!(p4.unchanged_prefix_len, 3);
}

#[test]
fn setext_underline_keeps_id_and_changes_kind() {
    let mut parser = StreamParser::default();
    let p1 = parser.push_delta("Title\n").unwrap();
    let id = p1.tail[0].id;
    assert!(matches!(p1.tail[0].kind, sumi_core::BlockKind::Paragraph));
    let p2 = parser.push_delta("===\n").unwrap();
    assert_eq!(p2.tail[0].id, id);
    assert!(matches!(
        p2.tail[0].kind,
        sumi_core::BlockKind::Heading { level: 1 }
    ));
}

#[test]
fn list_is_not_frozen_until_closed() {
    let mut parser = StreamParser::default();
    let p = parser.push_delta("- a\n- b\n\n").unwrap();
    assert_eq!(p.frozen_len, 0);
    let p = parser.push_delta("- c\n\n").unwrap();
    assert_eq!(p.frozen_len, 0, "the list gained an item and became loose");
    let p = parser.push_delta("after\n").unwrap();
    // list + 3 items + 3 paragraphs
    assert_eq!(p.frozen_len, 7);
}

#[test]
fn open_code_fence_is_not_frozen() {
    let mut parser = StreamParser::default();
    let p = parser.push_delta("```\ncode\n\nmore\n\n").unwrap();
    assert_eq!(p.frozen_len, 0);
    let p = parser.push_delta("```\n\nnext\n").unwrap();
    assert_eq!(p.frozen_len, 1);
}

#[test]
fn reference_definition_backfills_frozen_block() {
    let mut parser = StreamParser::default();
    let mut applied = Applied::default();
    applied.apply(
        parser
            .push_delta("See [foo].\n\nMiddle.\n\n[foo]: https://example.com\n")
            .unwrap(),
    );
    assert_eq!(applied.frozen_len, 1);
    assert!(applied.blocks[0].text.spans.is_empty(), "still pending");
    assert_eq!(applied.blocks[0].text.raw, "See [foo].");

    let patch = parser.push_delta("\nEnd.\n").unwrap();
    assert_eq!(
        patch.revised.len(),
        1,
        "the definition froze and back-filled"
    );
    assert_eq!(patch.revised[0].id, applied.blocks[0].id);
    applied.apply(patch);
    assert_eq!(applied.blocks[0].text.raw, "See foo.");
    assert_eq!(
        applied.blocks[0].text.spans[0].style,
        sumi_core::SpanStyle::Link {
            url: "https://example.com".into(),
            title: String::new()
        }
    );
    applied.apply(parser.finish().unwrap());
    assert_eq!(applied.blocks, sumi_core::parse(parser.source()).blocks);
}

#[test]
fn crlf_split_between_cr_and_lf() {
    let text = "a\r\n\r\nb\r\n\r\nc\r\n";
    for (i, _) in text.char_indices().skip(1) {
        assert_stream_eq(
            "crlf",
            text,
            &[&text[..i], &text[i..]],
            &ParseOptions::default(),
        );
    }
}

/// Streams `text` in one chunk with `optimistic_inline` and returns the
/// last block before `finish`.
fn optimistic_last(text: &str) -> sumi_core::Block {
    let mut parser = StreamParser::new(ParseOptions {
        optimistic_inline: true,
        ..ParseOptions::default()
    });
    let mut blocks = Vec::new();
    parser.push_delta(text).unwrap().apply(&mut blocks);
    blocks.pop().unwrap()
}

#[test]
fn optimistic_inline_closes_open_markers() {
    use sumi_core::SpanStyle;

    let block = optimistic_last("Some **bold");
    assert_eq!(block.text.raw, "Some bold");
    assert_eq!(block.text.spans[0].style, SpanStyle::Strong);
    assert_eq!(block.text.spans[0].utf16_start, 5);

    let block = optimistic_last("Call `parse(");
    assert_eq!(block.text.raw, "Call parse(");
    assert_eq!(block.text.spans[0].style, SpanStyle::Code);

    let block = optimistic_last("See [the docs](https://exa");
    assert_eq!(block.text.raw, "See the docs");
    assert!(matches!(
        &block.text.spans[0].style,
        SpanStyle::Link { url, .. } if url == "https://exa"
    ));

    let block = optimistic_last("- item with ~~old");
    assert_eq!(block.text.raw, "item with old");

    // Without the option the markers stay literal until they are closed.
    let mut parser = StreamParser::default();
    let mut blocks = Vec::new();
    parser.push_delta("Some **bold").unwrap().apply(&mut blocks);
    assert_eq!(blocks[0].text.raw, "Some **bold");
}

#[test]
fn optimistic_inline_leaves_finished_blocks_alone() {
    // A paragraph followed by a blank line is complete: its literal `**`
    // stays.
    let mut parser = StreamParser::new(ParseOptions {
        optimistic_inline: true,
        ..ParseOptions::default()
    });
    let mut blocks = Vec::new();
    parser
        .push_delta("2 ** 3 is **8\n\nNext")
        .unwrap()
        .apply(&mut blocks);
    assert_eq!(blocks[0].text.raw, "2 ** 3 is **8");
    // Opening a code span at the start of a line must not turn into a fence.
    let block = optimistic_last("``");
    assert_eq!(block.kind, sumi_core::BlockKind::Paragraph);
}

#[test]
fn diagrams_appear_when_their_fence_closes() {
    let options = ParseOptions {
        diagrams: true,
        ..ParseOptions::default()
    };
    let code = BlockKind::CodeBlock {
        language: Some("mermaid".to_owned()),
        fenced: true,
    };
    for (open, middle, close) in [
        ("```mermaid\n", "graph TD\n A-->B\n", "```"),
        ("~~~~ Mermaid\n", "graph TD\n~~~\n", "~~~~"),
        ("- a\n\n  ```mermaid\n", "  pie\n", "  ```"),
        ("> ```mermaid\n", "> pie\n", "> ```\n"),
    ] {
        let mut parser = StreamParser::new(options.clone());
        let last = |parser: &StreamParser| parser.document().blocks.pop().unwrap();
        parser.push_delta(open).unwrap();
        assert_eq!(last(&parser).kind, code, "{open:?}");
        for chunk in chunk_by_char(middle) {
            parser.push_delta(chunk).unwrap();
            assert_eq!(last(&parser).kind, code, "{open:?}");
        }
        let id = last(&parser).id;
        let mut blocks = parser.document().blocks;
        let patch = parser.push_delta(close).unwrap();
        patch.apply(&mut blocks);
        assert_eq!(blocks, parser.document().blocks);
        assert_eq!(last(&parser).kind, BlockKind::Diagram, "{open:?}");
        assert_eq!(last(&parser).id, id);
    }

    // A fence that never closes runs to the end of the text, as always.
    let mut parser = StreamParser::new(options.clone());
    parser.push_delta("```mermaid\npie").unwrap();
    parser.finish().unwrap();
    assert_eq!(
        parser.document(),
        parse_with_options("```mermaid\npie", &options)
    );
    assert_eq!(parser.document().blocks[0].kind, BlockKind::Diagram);
}
