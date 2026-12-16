//! Line ending normalization.
//!
//! CommonMark treats `\n`, `\r\n` and a lone `\r` as line endings. A lone
//! `\r` is rewritten to `\n` before parsing. The rewrite keeps every byte
//! offset (and therefore every block id) unchanged, and it avoids
//! inconsistencies in how lone `\r` line endings are handled downstream.

use std::borrow::Cow;

/// Replaces every `\r` that is not followed by `\n` with `\n`.
///
/// With `at_end == false`, a `\r` at the very end of the text is kept,
/// because the next chunk of a stream may start with `\n`.
pub(crate) fn lone_cr(text: &str, at_end: bool) -> Cow<'_, str> {
    let bytes = text.as_bytes();
    let needs = bytes.iter().enumerate().any(|(i, &b)| {
        b == b'\r' && bytes.get(i + 1) != Some(&b'\n') && (at_end || i + 1 < bytes.len())
    });
    if !needs {
        return Cow::Borrowed(text);
    }
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(i) = rest.find('\r') {
        out.push_str(&rest[..i]);
        let after = &rest[i + 1..];
        if after.starts_with('\n') || (!at_end && after.is_empty()) {
            out.push('\r');
        } else {
            out.push('\n');
        }
        rest = after;
    }
    out.push_str(rest);
    Cow::Owned(out)
}

#[cfg(test)]
mod tests {
    use super::lone_cr;

    #[test]
    fn rewrites_only_lone_cr() {
        assert_eq!(lone_cr("a\rb\r\nc\r", true), "a\nb\r\nc\n");
        assert_eq!(lone_cr("a\rb\r\nc\r", false), "a\nb\r\nc\r");
        assert!(matches!(
            lone_cr("plain\n", true),
            std::borrow::Cow::Borrowed(_)
        ));
    }
}
