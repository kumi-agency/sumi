use sumi_highlight::{highlight, language_names, supports, TokenKind, TokenKind::*};

/// The tokens of `code` as (kind, text) pairs.
fn tokens(code: &str, language: &str) -> Vec<(TokenKind, std::string::String)> {
    let units: Vec<u16> = code.encode_utf16().collect();
    let mut last = 0;
    highlight(code, language)
        .into_iter()
        .map(|t| {
            assert!(
                t.utf16_start >= last && t.utf16_end > t.utf16_start,
                "{t:?}"
            );
            last = t.utf16_end;
            let text = std::string::String::from_utf16(
                &units[t.utf16_start as usize..t.utf16_end as usize],
            )
            .unwrap();
            (t.kind, text)
        })
        .collect()
}

fn pairs(list: &[(TokenKind, &str)]) -> Vec<(TokenKind, std::string::String)> {
    list.iter().map(|(k, s)| (*k, s.to_string())).collect()
}

#[test]
fn rust() {
    let code = r##"#[derive(Debug)]
pub fn greet<'a>(name: &'a str) -> String {
    let s = r#"raw "quoted""#; // 你好 👋
    println!("hi {name}", 'x', 1_000u32, 2.5e-3);
    Some(Vec::new()) /* a /* nested */ comment */
}"##;
    assert_eq!(
        tokens(code, "rust"),
        pairs(&[
            (Attribute, "#[derive(Debug)]"),
            (Keyword, "pub"),
            (Keyword, "fn"),
            (Function, "greet"),
            (Type, "str"),
            (Type, "String"),
            (Keyword, "let"),
            (String, "r#\"raw \"quoted\"\"#"),
            (Comment, "// 你好 👋"),
            (Function, "println!"),
            (String, "\"hi {name}\""),
            (String, "'x'"),
            (Number, "1_000u32"),
            (Number, "2.5e-3"),
            (Constant, "Some"),
            (Type, "Vec"),
            (Function, "new"),
            (Comment, "/* a /* nested */ comment */"),
        ])
    );
}

#[test]
fn utf16_offsets_count_surrogate_pairs() {
    let found = highlight("// 👋\nlet", "rust");
    assert_eq!((found[0].utf16_start, found[0].utf16_end), (0, 5));
    assert_eq!((found[1].utf16_start, found[1].utf16_end), (6, 9));
}

#[test]
fn swift_and_kotlin() {
    assert_eq!(
        tokens(
            "@MainActor func load() async throws -> [Item] { \"\"\"\nhi\n\"\"\" }",
            "swift"
        ),
        pairs(&[
            (Attribute, "@MainActor"),
            (Keyword, "func"),
            (Function, "load"),
            (Keyword, "async"),
            (Keyword, "throws"),
            (Type, "Item"),
            (String, "\"\"\"\nhi\n\"\"\""),
        ])
    );
    assert_eq!(
        tokens("@Composable fun Row(x: Int = 0x1F) = null", "kt"),
        pairs(&[
            (Attribute, "@Composable"),
            (Keyword, "fun"),
            (Function, "Row"),
            (Type, "Int"),
            (Number, "0x1F"),
            (Constant, "null"),
        ])
    );
}

#[test]
fn python_and_javascript() {
    assert_eq!(
        tokens(
            "@cache\ndef f(x):\n    return f'{x}' if x else None  # done",
            "py"
        ),
        pairs(&[
            (Attribute, "@cache"),
            (Keyword, "def"),
            (Function, "f"),
            (Keyword, "return"),
            (String, "f'{x}'"),
            (Keyword, "if"),
            (Keyword, "else"),
            (Constant, "None"),
            (Comment, "# done"),
        ])
    );
    assert_eq!(
        tokens("const $el = await fetch(`a\n${b}`) // x", "ts"),
        pairs(&[
            (Keyword, "const"),
            (Keyword, "await"),
            (Function, "fetch"),
            (String, "`a\n${b}`"),
            (Comment, "// x"),
        ])
    );
}

#[test]
fn go_methods_and_c() {
    assert_eq!(
        tokens("func (r *T) Name() string { return `x` }", "go"),
        pairs(&[
            (Keyword, "func"),
            (Function, "Name"),
            (Type, "string"),
            (Keyword, "return"),
            (String, "`x`"),
        ])
    );
    assert_eq!(
        tokens("#include <stdio.h>\nint main(void) { return 0; }", "c"),
        pairs(&[
            (Attribute, "#include"),
            (Type, "int"),
            (Function, "main"),
            (Type, "void"),
            (Keyword, "return"),
            (Number, "0"),
        ])
    );
}

#[test]
fn shell() {
    assert_eq!(
        tokens(
            "if [ -n \"$HOME\" ]; then apt-get install x # note\nfi\necho a#b ${PATH} $1",
            "bash"
        ),
        pairs(&[
            (Keyword, "if"),
            (String, "\"$HOME\""),
            (Keyword, "then"),
            (Comment, "# note"),
            (Keyword, "fi"),
            (Variable, "${PATH}"),
            (Variable, "$1"),
        ])
    );
}

#[test]
fn data_formats() {
    assert_eq!(
        tokens("{\"name\": \"sumi\", \"n\": 1.5, \"ok\": true}", "json"),
        pairs(&[
            (Property, "\"name\""),
            (String, "\"sumi\""),
            (Property, "\"n\""),
            (Number, "1.5"),
            (Property, "\"ok\""),
            (Constant, "true"),
        ])
    );
    assert_eq!(
        tokens(
            "on: push\njobs:\n  - run-tests: \"a: b\" # c\n    url: http://x",
            "yaml"
        ),
        pairs(&[
            (Property, "on"),
            (Property, "jobs"),
            (Property, "run-tests"),
            (String, "\"a: b\""),
            (Comment, "# c"),
            (Property, "url"),
        ])
    );
    assert_eq!(
        tokens("[package]\nname = \"sumi\"\nlto = true", "toml"),
        pairs(&[
            (Attribute, "[package]"),
            (Property, "name"),
            (String, "\"sumi\""),
            (Property, "lto"),
            (Constant, "true"),
        ])
    );
}

#[test]
fn sql_ignores_case() {
    assert_eq!(
        tokens("SELECT id FROM t WHERE name = 'it''s' -- x", "sql"),
        pairs(&[
            (Keyword, "SELECT"),
            (Keyword, "FROM"),
            (Keyword, "WHERE"),
            (String, "'it'"),
            (String, "'s'"),
            (Comment, "-- x"),
        ])
    );
}

#[test]
fn info_strings_and_unknown_languages() {
    assert!(supports("Rust,ignore"));
    assert!(supports(" c++ "));
    assert!(!supports(""));
    assert!(!supports("brainfuck"));
    assert!(highlight("let x = 1", "text").is_empty());
    assert!(language_names().contains(&"tsx"));
}

#[test]
fn unterminated_input_never_panics() {
    for language in language_names() {
        for code in [
            "\"", "'", "/*", "r#\"", "#[", "${", "`", "0x", "@", "\"\"\"", "'\\", "é\"",
        ] {
            for token in highlight(code, language) {
                assert!(token.utf16_end as usize <= code.encode_utf16().count());
            }
        }
    }
}
