//! A small syntax highlighter for the code blocks of Sumi documents.
//!
//! [`highlight`] splits code into semantic tokens (keywords, strings,
//! comments and so on) with UTF-16 offsets, the units used by Swift's
//! `NSString` and Kotlin's `String`. Colors are left to the native theme.
//!
//! It is a lexer, not a parser: it knows each language's keywords, comments,
//! strings and numbers, which is what a chat or document view needs, and it
//! has no dependencies. Each language is a Cargo feature; `all` (the
//! default) enables every one of them.
//!
//! ```
//! use sumi_highlight::{highlight, TokenKind};
//!
//! let tokens = highlight("let x = 1; // one", "rust");
//! let kinds: Vec<TokenKind> = tokens.iter().map(|t| t.kind).collect();
//! assert_eq!(kinds, [TokenKind::Keyword, TokenKind::Number, TokenKind::Comment]);
//! assert_eq!((tokens[2].utf16_start, tokens[2].utf16_end), (11, 17));
//! ```

#![forbid(unsafe_code)]

mod languages;
mod lexer;

pub use languages::{language_names, supports};

/// What a token is. Code between tokens is shown as plain text.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum TokenKind {
    /// A reserved word, such as `fn`, `if` or `return`.
    Keyword,
    /// A type name: a built-in type or, in languages that capitalize types,
    /// a capitalized name.
    Type,
    /// A built-in constant, such as `true`, `false`, `nil` or `None`.
    Constant,
    /// A string or character literal.
    String,
    /// A number literal.
    Number,
    /// A comment.
    Comment,
    /// The name of a called or declared function, or a macro.
    Function,
    /// An attribute, annotation, decorator or preprocessor directive.
    Attribute,
    /// A variable reference in shell code, such as `$HOME`.
    Variable,
    /// A key in a data format, such as a JSON object key.
    Property,
}

/// One token of highlighted code.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Token {
    /// What the token is.
    pub kind: TokenKind,
    /// Start offset in UTF-16 code units.
    pub utf16_start: u32,
    /// End offset (exclusive) in UTF-16 code units.
    pub utf16_end: u32,
}

/// Splits `code` into tokens for `language`, a code block's info string
/// such as `rust`, `ts` or `py`. Tokens are in order and do not overlap.
///
/// Returns no tokens when the language is unknown or its feature is not
/// enabled.
pub fn highlight(code: &str, language: &str) -> Vec<Token> {
    match languages::find(language) {
        Some(spec) => lexer::tokens(code, spec),
        None => Vec::new(),
    }
}

/// Highlights code that grows at the end, such as a code block that is
/// still being streamed, without lexing it again from the start.
///
/// After each change, [`update`](Self::update) lexes the code again from a
/// line start shortly before the first changed byte and returns the tokens
/// from there on. The tokens before that point are the same as before. The
/// tokens always equal [`highlight`] of the whole code.
///
/// ```
/// use sumi_highlight::IncrementalHighlighter;
///
/// let mut h = IncrementalHighlighter::new("rust");
/// let mut code = String::from("let a = 1;\n");
/// let (from, tokens) = h.update(&code, 0);
/// assert_eq!((from, tokens.len()), (0, 2));
///
/// let keep = code.len();
/// code.push_str("let b = \"two\";\n");
/// let (from, _) = h.update(&code, keep);
/// assert!(from <= 11);
/// assert_eq!(h.tokens(), sumi_highlight::highlight(&code, "rust"));
/// ```
pub struct IncrementalHighlighter {
    spec: Option<&'static lexer::Spec>,
    tokens: Vec<Token>,
    checkpoints: Vec<lexer::Checkpoint>,
}

/// How far a decision about a token may look past the line it ends on, in
/// bytes. A checkpoint is only reused when this much of the code after it
/// is unchanged. The lexer looks at most 12 characters ahead across a line
/// break, which is at most 48 bytes.
const LOOKAHEAD_BYTES: usize = 64;

impl IncrementalHighlighter {
    /// A highlighter for `language`, a code block's info string. For an
    /// unknown language, every update returns no tokens.
    pub fn new(language: &str) -> Self {
        Self {
            spec: languages::find(language),
            tokens: Vec::new(),
            checkpoints: Vec::new(),
        }
    }

    /// Whether the language is known.
    pub fn is_supported(&self) -> bool {
        self.spec.is_some()
    }

    /// All tokens of the code given to the last update.
    pub fn tokens(&self) -> &[Token] {
        &self.tokens
    }

    /// Highlights `code`, whose first `unchanged` bytes are the same as in
    /// the last call (pass 0 the first time). Returns the UTF-16 offset
    /// `from` where lexing resumed and the tokens that start at or after it;
    /// tokens before `from` are unchanged, and no token spans `from`.
    ///
    /// # Panics
    ///
    /// Panics if `unchanged` is larger than `code.len()`.
    pub fn update(&mut self, code: &str, unchanged: usize) -> (u32, &[Token]) {
        assert!(unchanged <= code.len(), "unchanged is out of range");
        let Some(spec) = self.spec else {
            return (0, &[]);
        };
        // The last checkpoint whose lookahead lies in the unchanged code.
        let keep = self
            .checkpoints
            .partition_point(|c| c.byte + LOOKAHEAD_BYTES <= unchanged);
        self.checkpoints.truncate(keep);
        let start = self
            .checkpoints
            .last()
            .copied()
            .unwrap_or(lexer::Checkpoint {
                byte: 0,
                utf16: 0,
                token_count: 0,
                after_function_keyword: false,
            });
        self.tokens.truncate(start.token_count);
        lexer::resume(code, spec, start, &mut self.tokens, &mut self.checkpoints);
        (start.utf16, &self.tokens[start.token_count..])
    }
}
