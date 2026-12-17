//! The lexer shared by every language: a language is a [`Spec`] table.

use crate::{Token, TokenKind};

/// What a language looks like to the lexer.
pub(crate) struct Spec {
    /// Names and aliases, lowercase, as used in code block info strings.
    pub names: &'static [&'static str],
    pub keywords: &'static [&'static str],
    pub types: &'static [&'static str],
    pub constants: &'static [&'static str],
    /// Keywords after which the next word is a function name.
    pub function_keywords: &'static [&'static str],
    pub line_comments: &'static [&'static str],
    pub block_comment: Option<(&'static str, &'static str)>,
    pub nested_comments: bool,
    /// String delimiters, longest first. A string ends at the same
    /// delimiter; only the ones in `multiline_strings` may span lines.
    pub strings: &'static [&'static str],
    pub multiline_strings: &'static [&'static str],
    /// Letters that may come right before a string, such as `r` or `f`.
    pub string_prefixes: &'static [&'static str],
    /// Backslash escapes in strings.
    pub escapes: bool,
    /// `'` starts a character literal only when it closes right away, as
    /// in Rust, where `'a` is a lifetime.
    pub char_quote: bool,
    /// Prefixes of annotations, attributes or decorators. A prefix ending
    /// in `[` runs to the matching `]`; others take the name after them.
    pub annotations: &'static [&'static str],
    /// `#` at the start of a line starts a directive, as in C.
    pub preprocessor: bool,
    /// `[name]` at the start of a line is a section header, as in TOML.
    pub sections: bool,
    /// Capitalized names are types.
    pub capitalized_types: bool,
    /// Keywords, types and constants ignore case, as in SQL.
    pub ignore_case: bool,
    /// `name!` is a macro call, as in Rust.
    pub macro_bang: bool,
    /// Characters that start a variable, such as `$` in shell code.
    pub sigils: &'static [char],
    /// `$` may be part of a name, as in JavaScript.
    pub dollar_in_names: bool,
    /// `-` may be part of a name, as in YAML keys or shell commands.
    pub dash_in_names: bool,
    /// A string or name before this character is a key: `:` for JSON and
    /// YAML, `=` for TOML. Bare names count only at the start of a line.
    pub key_separator: Option<char>,
}

impl Spec {
    /// A language with nothing set, to fill in with `..Spec::EMPTY`.
    pub const EMPTY: Spec = Spec {
        names: &[],
        keywords: &[],
        types: &[],
        constants: &[],
        function_keywords: &[],
        line_comments: &[],
        block_comment: None,
        nested_comments: false,
        strings: &["\"", "'"],
        multiline_strings: &[],
        string_prefixes: &[],
        escapes: true,
        char_quote: false,
        annotations: &[],
        preprocessor: false,
        sections: false,
        capitalized_types: false,
        ignore_case: false,
        macro_bang: false,
        sigils: &[],
        dollar_in_names: false,
        dash_in_names: false,
        key_separator: None,
    };

    fn is_word(&self, word: &str, list: &[&str]) -> bool {
        if self.ignore_case {
            list.iter().any(|w| w.eq_ignore_ascii_case(word))
        } else {
            list.contains(&word)
        }
    }
}

struct Lexer<'a> {
    spec: &'a Spec,
    chars: Vec<char>,
    /// UTF-16 offset of each char, plus the total length at the end.
    utf16: Vec<u32>,
    pos: usize,
    tokens: Vec<Token>,
    /// Nothing but whitespace since the last line break.
    line_start: bool,
    /// The previous word was a function keyword.
    after_function_keyword: bool,
    /// Where lexing may resume, recorded only when lexing incrementally.
    checkpoints: Option<Checkpoints>,
}

/// Line starts at which the lexer is between tokens, so that lexing can
/// resume there after the code after them has changed.
struct Checkpoints {
    list: Vec<Checkpoint>,
    /// Byte offset of `chars[0]` in the whole code.
    base_byte: usize,
    /// Byte offset of `chars[pos]`, kept up to date at line starts.
    byte: usize,
    /// `pos` at the last line start seen.
    char_pos: usize,
}

/// Lexer state at the start of a line.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Checkpoint {
    pub byte: usize,
    pub utf16: u32,
    pub token_count: usize,
    pub after_function_keyword: bool,
}

/// Checkpoints are at least this many bytes apart.
const CHECKPOINT_SPACING: usize = 128;

pub(crate) fn tokens(code: &str, spec: &Spec) -> Vec<Token> {
    let mut lexer = Lexer::new(spec, code, 0);
    lexer.run();
    lexer.tokens
}

/// Lexes `code` from a line start that `start` describes, appending tokens
/// to `tokens` and checkpoints to `checkpoints`.
pub(crate) fn resume(
    code: &str,
    spec: &Spec,
    start: Checkpoint,
    tokens: &mut Vec<Token>,
    checkpoints: &mut Vec<Checkpoint>,
) {
    let mut lexer = Lexer::new(spec, &code[start.byte..], start.utf16);
    lexer.after_function_keyword = start.after_function_keyword;
    lexer.tokens = std::mem::take(tokens);
    lexer.checkpoints = Some(Checkpoints {
        list: std::mem::take(checkpoints),
        base_byte: start.byte,
        byte: start.byte,
        char_pos: 0,
    });
    lexer.run();
    *tokens = lexer.tokens;
    *checkpoints = lexer.checkpoints.map(|c| c.list).unwrap_or_default();
}

impl<'a> Lexer<'a> {
    fn new(spec: &'a Spec, code: &str, base_utf16: u32) -> Self {
        let chars: Vec<char> = code.chars().collect();
        let mut utf16 = Vec::with_capacity(chars.len() + 1);
        let mut offset = base_utf16;
        for c in &chars {
            utf16.push(offset);
            offset += c.len_utf16() as u32;
        }
        utf16.push(offset);
        Lexer {
            spec,
            chars,
            utf16,
            pos: 0,
            tokens: Vec::new(),
            line_start: true,
            after_function_keyword: false,
            checkpoints: None,
        }
    }

    /// Records a checkpoint at the current position, a line start.
    fn checkpoint(&mut self) {
        let Some(cp) = &mut self.checkpoints else {
            return;
        };
        cp.byte += self.chars[cp.char_pos..self.pos]
            .iter()
            .map(|c| c.len_utf8())
            .sum::<usize>();
        cp.char_pos = self.pos;
        let last = cp.list.last().map_or(cp.base_byte, |c| c.byte);
        if cp.byte >= last + CHECKPOINT_SPACING {
            cp.list.push(Checkpoint {
                byte: cp.byte,
                utf16: self.utf16[self.pos],
                token_count: self.tokens.len(),
                after_function_keyword: self.after_function_keyword,
            });
        }
    }
}

impl Lexer<'_> {
    fn peek(&self, ahead: usize) -> Option<char> {
        self.chars.get(self.pos + ahead).copied()
    }

    fn starts_with(&self, at: usize, text: &str) -> bool {
        (at..)
            .zip(text.chars())
            .all(|(i, c)| self.chars.get(i) == Some(&c))
    }

    fn push(&mut self, kind: TokenKind, start: usize, end: usize) {
        if end > start {
            self.tokens.push(Token {
                kind,
                utf16_start: self.utf16[start],
                utf16_end: self.utf16[end],
            });
        }
    }

    fn is_name_start(&self, c: char) -> bool {
        c.is_alphabetic() || c == '_' || (c == '$' && self.spec.dollar_in_names)
    }

    fn is_name_char(&self, c: char) -> bool {
        c.is_alphanumeric()
            || c == '_'
            || (c == '$' && self.spec.dollar_in_names)
            || (c == '-' && self.spec.dash_in_names)
    }

    fn run(&mut self) {
        while let Some(c) = self.peek(0) {
            if c == '\n' {
                self.line_start = true;
                self.pos += 1;
                self.checkpoint();
                continue;
            }
            if c.is_whitespace() {
                self.pos += 1;
                continue;
            }
            let line_start = self.line_start;
            self.line_start = false;
            let start = self.pos;
            if self.comment() || self.string(line_start) || self.sigil() {
                continue;
            }
            if line_start && self.line_directive(c) {
                continue;
            }
            if self.annotation() {
                continue;
            }
            if c.is_ascii_digit() || (c == '.' && self.peek(1).is_some_and(|n| n.is_ascii_digit()))
            {
                self.number();
                self.after_function_keyword = false;
                continue;
            }
            if self.is_name_start(c) {
                self.word(line_start);
                continue;
            }
            if c == '-'
                && line_start
                && self.spec.key_separator == Some(':')
                && self.peek(1) == Some(' ')
            {
                // A YAML list item: the key after it still starts the line.
                self.line_start = true;
            }
            self.after_function_keyword = false;
            self.pos = start + 1;
        }
    }

    fn comment(&mut self) -> bool {
        let start = self.pos;
        if let Some((open, close)) = self.spec.block_comment {
            if self.starts_with(start, open) {
                let mut depth = 0usize;
                while self.pos < self.chars.len() {
                    if self.starts_with(self.pos, open) && (depth == 0 || self.spec.nested_comments)
                    {
                        depth += 1;
                        self.pos += open.chars().count();
                    } else if self.starts_with(self.pos, close) {
                        depth -= 1;
                        self.pos += close.chars().count();
                        if depth == 0 {
                            break;
                        }
                    } else {
                        self.pos += 1;
                    }
                }
                self.push(TokenKind::Comment, start, self.pos);
                return true;
            }
        }
        for prefix in self.spec.line_comments {
            if !self.starts_with(start, prefix) {
                continue;
            }
            // In shell code and YAML, `#` starts a comment only at the start
            // of a word.
            if prefix == &"#"
                && self.spec.dash_in_names
                && start > 0
                && !self.chars[start - 1].is_whitespace()
            {
                continue;
            }
            while self.peek(0).is_some_and(|c| c != '\n') {
                self.pos += 1;
            }
            self.push(TokenKind::Comment, start, self.pos);
            return true;
        }
        false
    }

    /// A string, with any prefix such as `r`, `b` or `f`.
    fn string(&mut self, line_start: bool) -> bool {
        let start = self.pos;
        let mut at = start;
        for prefix in self.spec.string_prefixes {
            let len = prefix.chars().count();
            let matches = self.chars[start..]
                .iter()
                .take(len)
                .map(|c| c.to_ascii_lowercase())
                .eq(prefix.chars());
            if matches && self.chars.len() > start + len {
                let next = self.chars[start + len];
                let raw_hash = next == '#' && self.spec.macro_bang;
                if raw_hash
                    || self
                        .spec
                        .strings
                        .iter()
                        .any(|d| self.starts_with(start + len, d))
                {
                    at = start + len;
                    break;
                }
            }
        }
        // Rust raw strings: r#"..."#.
        let mut hashes = 0;
        if at > start && self.spec.macro_bang {
            while self.chars.get(at + hashes) == Some(&'#') {
                hashes += 1;
            }
        }
        let Some(delimiter) = self
            .spec
            .strings
            .iter()
            .find(|d| self.starts_with(at + hashes, d))
        else {
            return false;
        };
        let open = at + hashes + delimiter.chars().count();
        if *delimiter == "'" && self.spec.char_quote && !self.closes_soon(open) {
            return false;
        }
        let multiline = hashes > 0 || self.spec.multiline_strings.contains(delimiter);
        let raw = hashes > 0 || (at > start && self.chars[start].eq_ignore_ascii_case(&'r'));
        let close = format!("{delimiter}{}", "#".repeat(hashes));
        self.pos = open;
        while let Some(c) = self.peek(0) {
            if c == '\\' && self.spec.escapes && !raw {
                self.pos += 2;
                continue;
            }
            if c == '\n' && !multiline {
                break;
            }
            if self.starts_with(self.pos, &close) {
                self.pos += close.chars().count();
                break;
            }
            self.pos += 1;
        }
        self.pos = self.pos.min(self.chars.len());
        let kind = if self.is_key(line_start, true) {
            TokenKind::Property
        } else {
            TokenKind::String
        };
        self.push(kind, start, self.pos);
        self.after_function_keyword = false;
        true
    }

    /// Whether a `'` character literal that starts at `open` closes within
    /// a character or an escape.
    fn closes_soon(&self, open: usize) -> bool {
        match self.chars.get(open) {
            Some('\\') => self.chars[open..]
                .iter()
                .take(12)
                .skip(2)
                .any(|&c| c == '\''),
            Some(_) => self.chars.get(open + 1) == Some(&'\''),
            None => false,
        }
    }

    /// Whether the token that ends at the current position is a key: it is
    /// followed by the key separator on the same line.
    fn is_key(&self, line_start: bool, quoted: bool) -> bool {
        let Some(separator) = self.spec.key_separator else {
            return false;
        };
        // Bare keys count at the start of a line; JSON keys anywhere.
        if !quoted && !line_start {
            return false;
        }
        if quoted && separator == '=' && !line_start {
            return false;
        }
        let mut i = self.pos;
        while let Some(&c) = self.chars.get(i) {
            if c == separator {
                // `key: value` in YAML needs a space or line end after `:`.
                return separator != ':' || self.chars.get(i + 1).is_none_or(|c| c.is_whitespace());
            }
            if c == '\n' || !c.is_whitespace() {
                return false;
            }
            i += 1;
        }
        false
    }

    fn sigil(&mut self) -> bool {
        let Some(c) = self.peek(0) else { return false };
        if !self.spec.sigils.contains(&c) {
            return false;
        }
        let start = self.pos;
        let mut at = start + 1;
        if self.chars.get(at) == Some(&c) && c == '@' {
            at += 1; // Ruby class variables: @@name
        }
        match self.chars.get(at) {
            Some('{') => {
                while self.chars.get(at).is_some_and(|&c| c != '}' && c != '\n') {
                    at += 1;
                }
                at = (at + 1).min(self.chars.len());
            }
            Some(&n) if n.is_alphabetic() || n == '_' => {
                while self
                    .chars
                    .get(at)
                    .is_some_and(|&c| c.is_alphanumeric() || c == '_')
                {
                    at += 1;
                }
            }
            Some(&n) if c == '$' && (n.is_ascii_digit() || "?#@*!$-".contains(n)) => at += 1,
            _ => return false,
        }
        self.pos = at;
        self.push(TokenKind::Variable, start, at);
        true
    }

    /// A preprocessor directive or section header at the start of a line.
    fn line_directive(&mut self, c: char) -> bool {
        let start = self.pos;
        if c == '#' && self.spec.preprocessor {
            self.pos += 1;
            while self.peek(0).is_some_and(|c| c == ' ' || c == '\t') {
                self.pos += 1;
            }
            while self
                .peek(0)
                .is_some_and(|c| c.is_alphanumeric() || c == '_')
            {
                self.pos += 1;
            }
            self.push(TokenKind::Attribute, start, self.pos);
            return true;
        }
        if c == '[' && self.spec.sections {
            while self.peek(0).is_some_and(|c| c != '\n') {
                let close = self.peek(0) == Some(']') && self.peek(1) != Some(']');
                self.pos += 1;
                if close {
                    break;
                }
            }
            self.push(TokenKind::Attribute, start, self.pos);
            return true;
        }
        false
    }

    fn annotation(&mut self) -> bool {
        let start = self.pos;
        let Some(prefix) = self
            .spec
            .annotations
            .iter()
            .find(|p| self.starts_with(start, p))
        else {
            return false;
        };
        let mut at = start + prefix.chars().count();
        if prefix.ends_with('[') {
            let mut depth = 1;
            while let Some(&c) = self.chars.get(at) {
                at += 1;
                match c {
                    '[' => depth += 1,
                    ']' => {
                        depth -= 1;
                        if depth == 0 {
                            break;
                        }
                    }
                    _ => {}
                }
            }
        } else {
            if !self.chars.get(at).is_some_and(|&c| self.is_name_start(c)) {
                return false;
            }
            while self
                .chars
                .get(at)
                .is_some_and(|&c| self.is_name_char(c) || c == '.')
            {
                at += 1;
            }
        }
        self.pos = at;
        self.push(TokenKind::Attribute, start, at);
        true
    }

    fn number(&mut self) {
        let start = self.pos;
        let hex = self.peek(0) == Some('0') && matches!(self.peek(1), Some('x' | 'X'));
        while let Some(c) = self.peek(0) {
            let take = c.is_alphanumeric()
                || c == '_'
                || (c == '.' && self.peek(1).is_some_and(|n| n.is_ascii_digit()))
                || ((c == '+' || c == '-')
                    && !hex
                    && self.pos > start
                    && matches!(self.chars[self.pos - 1], 'e' | 'E'));
            if !take {
                break;
            }
            self.pos += 1;
        }
        self.push(TokenKind::Number, start, self.pos);
    }

    fn word(&mut self, line_start: bool) {
        let start = self.pos;
        while self.peek(0).is_some_and(|c| self.is_name_char(c)) {
            self.pos += 1;
        }
        // A name never ends in `-`: `a--` is `a` and an operator.
        while self.pos > start + 1 && self.chars[self.pos - 1] == '-' {
            self.pos -= 1;
        }
        let word: String = self.chars[start..self.pos].iter().collect();
        let spec = self.spec;
        let after_function_keyword = std::mem::take(&mut self.after_function_keyword);
        let kind = if self.is_key(line_start, false) {
            Some(TokenKind::Property)
        } else if spec.is_word(&word, spec.keywords) {
            self.after_function_keyword = spec.is_word(&word, spec.function_keywords);
            Some(TokenKind::Keyword)
        } else if spec.is_word(&word, spec.constants) {
            Some(TokenKind::Constant)
        } else if spec.is_word(&word, spec.types) {
            Some(TokenKind::Type)
        } else if after_function_keyword {
            Some(TokenKind::Function)
        } else if spec.macro_bang && self.peek(0) == Some('!') && self.peek(1) != Some('=') {
            self.pos += 1;
            Some(TokenKind::Function)
        } else if self.peek(0) == Some('(') {
            Some(TokenKind::Function)
        } else if spec.capitalized_types && word.starts_with(|c: char| c.is_uppercase()) {
            Some(TokenKind::Type)
        } else {
            None
        };
        if let Some(kind) = kind {
            self.push(kind, start, self.pos);
        }
    }
}
