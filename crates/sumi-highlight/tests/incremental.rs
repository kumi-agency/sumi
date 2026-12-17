//! `IncrementalHighlighter` gives the same tokens as `highlight` on the
//! whole code, whichever way the code grows.

use proptest::prelude::*;
use sumi_highlight::{highlight, IncrementalHighlighter, Token};

/// One language of each lexer family.
const LANGUAGES: &[&str] = &[
    "rust",
    "python",
    "c",
    "javascript",
    "json",
    "yaml",
    "toml",
    "shell",
    "sql",
    "ruby",
    "swift",
    "kotlin",
    "go",
    "java",
    "csharp",
];

const FRAGMENTS: &[&str] = &[
    "\n",
    "\n",
    "\n",
    " ",
    "  ",
    "    ",
    "\t",
    "fn",
    "def",
    "func",
    "let",
    "x",
    "name",
    "Type",
    "(",
    ")",
    "{",
    "}",
    "[",
    "]",
    "#[",
    "#",
    "#!",
    "//",
    "/*",
    "*/",
    "--",
    "\"",
    "\"\"\"",
    "'",
    "'\\",
    "\\",
    "`",
    "r#\"",
    "\"#",
    "b'",
    "f\"",
    "@",
    "@@",
    "$",
    "${",
    "$1",
    ":",
    ": ",
    "=",
    "-",
    "- ",
    "1",
    "0x1f",
    "2.5e-3",
    ".5",
    "!",
    "!=",
    "true",
    "None",
    "中文",
    "👋",
    "\r",
    "[section]",
    "key = ",
    "\"key\": ",
];

fn check(language: &str, steps: &[(usize, String)]) {
    let mut h = IncrementalHighlighter::new(language);
    let mut code = String::new();
    let mut previous: Vec<Token> = Vec::new();
    for (remove, append) in steps {
        // Remove up to `remove` bytes from the end, at a char boundary.
        let mut cut = code.len().saturating_sub(*remove);
        while !code.is_char_boundary(cut) {
            cut -= 1;
        }
        code.truncate(cut);
        code.push_str(append);
        let (from, new) = h.update(&code, cut);
        let new = new.to_vec();
        let full = highlight(&code, language);
        assert_eq!(h.tokens(), full.as_slice(), "{language}: {code:?}");
        // Tokens before `from` were already known and none spans it.
        let before: Vec<Token> = full
            .iter()
            .filter(|t| t.utf16_start < from)
            .copied()
            .collect();
        assert!(
            before.iter().all(|t| t.utf16_end <= from),
            "{language}: {code:?}"
        );
        assert_eq!(
            previous.get(..before.len()),
            Some(before.as_slice()),
            "{language}: {code:?}"
        );
        assert_eq!(new, full[before.len()..], "{language}: {code:?}");
        previous = full;
    }
}

#[test]
fn appending_lines_resumes_near_the_end() {
    let mut h = IncrementalHighlighter::new("rust");
    let mut code = String::new();
    let line = "    let value = compute(index, &mut state); // step\n";
    for _ in 0..200 {
        let keep = code.len();
        code.push_str(line);
        let (from, _) = h.update(&code, keep);
        // Lexing resumes within a few lines of the end.
        assert!(code.len() - from as usize <= 6 * line.len(), "{from}");
    }
    assert_eq!(h.tokens(), highlight(&code, "rust"));
}

#[test]
fn unknown_languages_have_no_tokens() {
    let mut h = IncrementalHighlighter::new("klingon");
    assert!(!h.is_supported());
    assert_eq!(h.update("let x = 1;", 0), (0, &[][..]));
}

#[test]
fn multiline_tokens_are_lexed_again() {
    // An open block comment swallows every later line until it closes.
    check(
        "rust",
        &[
            (0, "fn a() {}\n/* open\n".repeat(20)),
            (0, "still comment\n".repeat(20)),
            (0, "*/ fn b() {}\n".into()),
            (3, "\"\"\"\nx".into()),
        ],
    );
}

proptest! {
    #![proptest_config(ProptestConfig::with_cases(
        std::env::var("SUMI_PROPTEST_CASES").ok().and_then(|v| v.parse().ok()).unwrap_or(300)
    ))]

    #[test]
    fn incremental_matches_full(
        language in prop::sample::select(LANGUAGES),
        steps in prop::collection::vec(
            (
                prop::sample::select(vec![0usize, 0, 0, 0, 1, 2, 5]),
                prop::collection::vec(prop::sample::select(FRAGMENTS), 0..30),
            ),
            1..40,
        ),
    ) {
        let steps: Vec<(usize, String)> = steps
            .into_iter()
            .map(|(remove, parts)| (remove, parts.concat()))
            .collect();
        check(language, &steps);
    }
}
