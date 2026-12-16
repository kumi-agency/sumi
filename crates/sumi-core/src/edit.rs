//! Small edits to Markdown source, driven by block ids.

use crate::{parse, BlockKind};

/// Sets the checkbox of a GFM task list item in `markdown`.
///
/// `block_id` is the id of the task's list item block, as found in a
/// [`Document`](crate::Document) parsed from the same text. Returns the
/// edited text, or `None` if `block_id` is not a task list item of
/// `markdown`. Only the one character inside the brackets changes, so the
/// ids of every block stay the same.
///
/// ```
/// let markdown = "- [ ] write tests\n- [x] ship";
/// let doc = sumi_core::parse(markdown);
/// let first = doc.blocks[1].id;
/// assert_eq!(
///     sumi_core::set_task_checked(markdown, first, true).as_deref(),
///     Some("- [x] write tests\n- [x] ship"),
/// );
/// ```
pub fn set_task_checked(markdown: &str, block_id: u64, checked: bool) -> Option<String> {
    let doc = parse(markdown);
    let block = doc.blocks.iter().find(|b| b.id == block_id)?;
    if !matches!(block.kind, BlockKind::ListItem { task: Some(_) }) {
        return None;
    }
    let start = usize::try_from(block_id >> 8).ok()?;
    let at = checkbox_position(markdown.as_bytes(), start)?;
    let mut text = markdown.to_owned();
    text.replace_range(at..at + 1, if checked { "x" } else { " " });
    Some(text)
}

/// The byte offset of the character between the brackets of the task
/// checkbox of the list item that starts at `start`.
fn checkbox_position(bytes: &[u8], start: usize) -> Option<usize> {
    let mut i = start;
    match bytes.get(i)? {
        b'-' | b'+' | b'*' => i += 1,
        b'0'..=b'9' => {
            while bytes.get(i)?.is_ascii_digit() {
                i += 1;
            }
            if !matches!(bytes.get(i)?, b'.' | b')') {
                return None;
            }
            i += 1;
        }
        _ => return None,
    }
    let spaces = i;
    while matches!(bytes.get(i), Some(b' ' | b'\t')) {
        i += 1;
    }
    if i == spaces {
        return None;
    }
    match (bytes.get(i), bytes.get(i + 1), bytes.get(i + 2)) {
        (Some(b'['), Some(b' ' | b'x' | b'X'), Some(b']')) => Some(i + 1),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn task_ids(markdown: &str) -> Vec<u64> {
        parse(markdown)
            .blocks
            .iter()
            .filter(|b| matches!(b.kind, BlockKind::ListItem { task: Some(_) }))
            .map(|b| b.id)
            .collect()
    }

    fn checked(markdown: &str) -> Vec<bool> {
        parse(markdown)
            .blocks
            .iter()
            .filter_map(|b| match b.kind {
                BlockKind::ListItem { task } => task,
                _ => None,
            })
            .collect()
    }

    #[test]
    fn toggles_each_kind_of_task_item() {
        let markdown = "- [ ] one\n* [x] two\n\n1. [X] three\n2) [ ] four\n\n> - [ ] quoted\n>   - [ ] nested 中文\n";
        let ids = task_ids(markdown);
        assert_eq!(ids.len(), 6);
        for (n, &id) in ids.iter().enumerate() {
            let before = checked(markdown);
            let edited = set_task_checked(markdown, id, !before[n]).unwrap();
            let after = checked(&edited);
            for (m, value) in after.iter().enumerate() {
                assert_eq!(
                    *value,
                    if m == n { !before[m] } else { before[m] },
                    "item {m} after toggling {n}"
                );
            }
            // Block ids do not move.
            assert_eq!(task_ids(&edited), ids);
        }
    }

    #[test]
    fn setting_the_same_state_keeps_the_text() {
        let markdown = "- [x] done";
        let id = task_ids(markdown)[0];
        assert_eq!(
            set_task_checked(markdown, id, true).as_deref(),
            Some("- [x] done")
        );
    }

    #[test]
    fn rejects_other_blocks() {
        let markdown = "- plain item\n\nparagraph [ ]\n";
        for block in parse(markdown).blocks {
            assert_eq!(set_task_checked(markdown, block.id, true), None);
        }
        assert_eq!(set_task_checked(markdown, 12345, true), None);
    }

    #[test]
    fn crlf_and_tabs() {
        let markdown = "-\t[ ] tab\r\n- [ ] crlf\r\n";
        let ids = task_ids(markdown);
        let edited = set_task_checked(markdown, ids[1], true).unwrap();
        assert_eq!(edited, "-\t[ ] tab\r\n- [x] crlf\r\n");
        let edited = set_task_checked(markdown, ids[0], true).unwrap();
        assert_eq!(edited, "-\t[x] tab\r\n- [ ] crlf\r\n");
    }
}
