//! Closing markers for optimistic rendering of unfinished inline syntax.
//!
//! While a model is still writing a paragraph, its text often ends inside an
//! emphasis, a code span or a link. [`closers`] scans that text and returns
//! the markers that would close whatever is still open, so the streaming
//! parser can render the paragraph as if it were finished.
//!
//! The scan follows the CommonMark delimiter rules closely but not
//! exactly. The streaming parser re-parses the text with the closers
//! appended and keeps the result only if the block structure is unchanged,
//! and frozen blocks never use it, so an imperfect guess only affects how
//! the block being written looks for a moment.

#[derive(Debug)]
enum Open {
    /// A run of `*`, `_` or `~` that can still be closed.
    Delim { ch: char, len: usize },
    /// `[` or `![`.
    Bracket { image: bool },
}

/// The position in `text` where closers should be inserted: before trailing
/// spaces, tabs and line endings.
pub(crate) fn insertion_point(text: &str) -> usize {
    text.trim_end_matches([' ', '\t', '\r', '\n']).len()
}

/// Returns the markers that close the inline syntax left open at the end of
/// `text`, innermost first. `text` should end at [`insertion_point`].
pub(crate) fn closers(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut stack: Vec<Open> = Vec::new();
    // Length of the backtick run that opened the current code span.
    let mut code: Option<usize> = None;
    // Parenthesis depth inside a link destination, if in one.
    let mut dest: Option<usize> = None;

    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if let Some(n) = code {
            if c == '`' {
                let run = run_len(&chars, i);
                if run == n {
                    code = None;
                }
                i += run;
            } else {
                i += 1;
            }
            continue;
        }
        if let Some(depth) = dest {
            match c {
                '\\' => i += 1,
                '(' => dest = Some(depth + 1),
                ')' if depth == 0 => dest = None,
                ')' => dest = Some(depth - 1),
                _ => {}
            }
            i += 1;
            continue;
        }
        match c {
            '\\' => {
                // An escaped punctuation character is literal.
                i += if chars.get(i + 1).is_some_and(char::is_ascii_punctuation) {
                    2
                } else {
                    1
                };
            }
            '`' => {
                let run = run_len(&chars, i);
                code = Some(run);
                i += run;
            }
            '*' | '_' | '~' => {
                let run = run_len(&chars, i);
                let prev = i.checked_sub(1).map(|p| chars[p]);
                let next = chars.get(i + run).copied();
                delimiter(&mut stack, c, run, prev, next);
                i += run;
            }
            '!' if chars.get(i + 1) == Some(&'[') => {
                stack.push(Open::Bracket { image: true });
                i += 2;
            }
            '[' => {
                stack.push(Open::Bracket { image: false });
                i += 1;
            }
            ']' => {
                if let Some(pos) = stack
                    .iter()
                    .rposition(|o| matches!(o, Open::Bracket { .. }))
                {
                    // Delimiters left open inside the link text stay literal.
                    stack.truncate(pos);
                    if chars.get(i + 1) == Some(&'(') {
                        dest = Some(0);
                        i += 1;
                    }
                }
                i += 1;
            }
            _ => i += 1,
        }
    }

    let mut out = String::new();
    if let Some(n) = code {
        out.extend(std::iter::repeat_n('`', n));
    }
    if dest.is_some() {
        out.push(')');
    }
    for open in stack.iter().rev() {
        match *open {
            Open::Delim { ch, len } => out.extend(std::iter::repeat_n(ch, len)),
            Open::Bracket { image: false } => out.push_str("]()"),
            // An image without a source has nothing to show; leave it as
            // text until it is complete.
            Open::Bracket { image: true } => {}
        }
    }
    out
}

fn run_len(chars: &[char], i: usize) -> usize {
    chars[i..].iter().take_while(|&&c| c == chars[i]).count()
}

fn delimiter(stack: &mut Vec<Open>, ch: char, run: usize, prev: Option<char>, next: Option<char>) {
    // The end of the text counts as whitespace: nothing follows yet.
    let ws = |c: Option<char>| c.is_none_or(char::is_whitespace);
    let punct = |c: Option<char>| c.is_some_and(is_punctuation);
    let left = !ws(next) && (!punct(next) || ws(prev) || punct(prev));
    let right = !ws(prev) && (!punct(prev) || ws(next) || punct(next));
    let (can_open, can_close) = match ch {
        '_' => (
            left && (!right || punct(prev)),
            right && (!left || punct(next)),
        ),
        // GFM strikethrough uses one or two tildes.
        '~' if run > 2 => (false, false),
        _ => (left, right),
    };

    let mut remaining = run;
    if can_close {
        let found = stack.iter().rposition(|o| match *o {
            Open::Delim { ch: c, len } => c == ch && (ch != '~' || len == run),
            Open::Bracket { .. } => false,
        });
        // Emphasis cannot close across an open bracket.
        let blocked = found.is_some_and(|pos| {
            stack[pos + 1..]
                .iter()
                .any(|o| matches!(o, Open::Bracket { .. }))
        });
        if let (Some(pos), false) = (found, blocked) {
            stack.truncate(pos + 1);
            if let Some(Open::Delim { len, .. }) = stack.last_mut() {
                let used = (*len).min(remaining);
                *len -= used;
                remaining -= used;
                if *len == 0 {
                    stack.pop();
                }
            }
        }
    }
    if remaining > 0 && can_open {
        stack.push(Open::Delim { ch, len: remaining });
    }
}

/// Unicode punctuation as CommonMark defines it, approximated by ASCII
/// punctuation plus the general punctuation and symbol characters that
/// `char` can classify.
fn is_punctuation(c: char) -> bool {
    c.is_ascii_punctuation() || (!c.is_alphanumeric() && !c.is_whitespace() && !c.is_control())
}

#[cfg(test)]
mod tests {
    use super::closers;

    #[test]
    fn closes_open_markers() {
        let cases = [
            ("plain text", ""),
            ("**bold", "**"),
            ("**bold** and *it", "*"),
            ("_under", "_"),
            ("snake_case_name", ""),
            ("~~gone", "~~"),
            ("`code", "`"),
            ("``co`de", "``"),
            ("**bold `code", "`**"),
            ("[link", "]()"),
            ("[link **bold", "**]()"),
            ("[link](https://exa", ")"),
            ("[link](https://a.b/(x", ")"),
            ("[done](url) and **more", "**"),
            ("![alt", ""),
            ("2 * 3", ""),
            ("a \\*not", ""),
            ("***both", "***"),
            ("***both* still", "**"),
        ];
        for (text, expected) in cases {
            assert_eq!(closers(text), expected, "{text:?}");
        }
    }
}
