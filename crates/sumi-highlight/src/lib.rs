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
