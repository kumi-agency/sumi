//! # sumi-html
//!
//! HTML export for Sumi: [`render_page`] turns a Markdown document into one
//! self-contained HTML page, and [`render_fragment`] into the HTML of its
//! body alone.
//!
//! The Markdown is read as Sumi reads it (CommonMark with GitHub's tables,
//! strikethrough and task lists, and optionally math), so that an export
//! holds what the reader shows:
//!
//! * headings get GitHub-style `id`s, so `#heading` links keep working;
//! * code blocks are highlighted with [`sumi_highlight`], as `<span>`s with
//!   one class per token kind;
//! * Mermaid diagrams are drawn by [`sumi_diagram`], as SVG in the page;
//! * formulas are kept as their LaTeX source in `math` elements;
//! * a page carries a small style sheet with a light and a dark look that
//!   follow the reader's system ([`HtmlOptions::print`] keeps the light one
//!   alone), which [`HtmlOptions::css`] can replace.
//!
//! ```
//! let page = sumi_html::render_page("# Hello\n\nSome *text*.", &sumi_html::HtmlOptions::new("Notes"));
//! assert!(page.contains("<title>Notes</title>"));
//! assert!(page.contains(r#"<h1 id="hello">Hello</h1>"#));
//! assert!(page.contains("<p>Some <em>text</em>.</p>"));
//! ```

#![forbid(unsafe_code)]

use std::collections::HashMap;
use std::fmt::Write as _;

use pulldown_cmark::{CodeBlockKind, CowStr, Event, Options, Parser, Tag, TagEnd};
use sumi_diagram::Palette;
use sumi_highlight::TokenKind;

/// How to export.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct HtmlOptions {
    /// The page's title, such as the file's name.
    pub title: String,
    /// Recognize LaTeX math: `$...$`, `$$...$$` and `math` code blocks.
    pub math: bool,
    /// Draw `mermaid` code blocks as diagrams. One that cannot be drawn
    /// stays a code block.
    pub diagrams: bool,
    /// Highlight code blocks in languages that [`sumi_highlight`] knows.
    pub highlight: bool,
    /// A style sheet to use instead of the built-in one ([`LIGHT_CSS`] and
    /// [`DARK_CSS`]).
    pub css: Option<String>,
    /// For printing and PDF: the built-in style sheet's light look alone,
    /// whatever the system's appearance, as on paper.
    pub print: bool,
}

impl HtmlOptions {
    /// Options with math, diagrams and highlighting on and the built-in style sheet.
    pub fn new(title: impl Into<String>) -> Self {
        HtmlOptions {
            title: title.into(),
            math: true,
            diagrams: true,
            highlight: true,
            css: None,
            print: false,
        }
    }
}

/// The built-in style sheet: readable type, the colors of the light look and
/// of each kind of code token, and the rules for print.
pub const LIGHT_CSS: &str = include_str!("light.css");

/// The colors of the dark look, for screens set to dark mode. Added after
/// [`LIGHT_CSS`] unless [`HtmlOptions::print`] is set.
pub const DARK_CSS: &str = include_str!("dark.css");

/// One self-contained HTML page for `markdown`.
pub fn render_page(markdown: &str, options: &HtmlOptions) -> String {
    let body = render_fragment(markdown, options);
    let css = match &options.css {
        Some(css) => css.clone(),
        None if options.print => LIGHT_CSS.to_owned(),
        None => format!("{LIGHT_CSS}{DARK_CSS}"),
    };
    let mut page = String::with_capacity(body.len() + css.len() + 512);
    page.push_str("<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n");
    page.push_str("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n");
    page.push_str("<meta name=\"color-scheme\" content=\"light dark\">\n");
    page.push_str("<meta name=\"generator\" content=\"SumiApp\">\n");
    let _ = writeln!(page, "<title>{}</title>", escape(&options.title));
    page.push_str("<style>\n");
    // A style sheet cannot end the element it is in.
    page.push_str(&css.replace("</style", "<\\/style"));
    page.push_str("\n</style>\n</head>\n<body>\n<main class=\"sumi\">\n");
    page.push_str(&body);
    page.push_str("</main>\n</body>\n</html>\n");
    page
}

/// The HTML of `markdown`'s content alone, without a page around it.
pub fn render_fragment(markdown: &str, options: &HtmlOptions) -> String {
    let markdown = lone_cr(markdown);
    let mut flags =
        Options::ENABLE_TABLES | Options::ENABLE_STRIKETHROUGH | Options::ENABLE_TASKLISTS;
    if options.math {
        flags |= Options::ENABLE_MATH;
    }
    let events = Exporter::new(options).run(Parser::new_ext(&markdown, flags));
    let mut html = String::with_capacity(markdown.len() * 3 / 2);
    pulldown_cmark::html::push_html(&mut html, events.into_iter());
    html
}

/// Turns the parser's events into the events to write: ids on headings,
/// highlighted code, formulas in their own elements.
struct Exporter<'o> {
    options: &'o HtmlOptions,
    slugs: HashMap<String, usize>,
}

impl<'o> Exporter<'o> {
    fn new(options: &'o HtmlOptions) -> Self {
        Exporter {
            options,
            slugs: HashMap::new(),
        }
    }

    fn run<'a>(mut self, parser: Parser<'a>) -> Vec<Event<'a>> {
        let mut out = Vec::new();
        let mut events = parser.into_iter();
        while let Some(event) = events.next() {
            match event {
                Event::Start(Tag::Heading {
                    level,
                    id,
                    classes,
                    attrs,
                }) => {
                    let mut inner = Vec::new();
                    for event in events.by_ref() {
                        if matches!(event, Event::End(TagEnd::Heading(_))) {
                            break;
                        }
                        inner.push(event);
                    }
                    let id = id.unwrap_or_else(|| CowStr::from(self.slug(&heading_text(&inner))));
                    out.push(Event::Start(Tag::Heading {
                        level,
                        id: Some(id),
                        classes,
                        attrs,
                    }));
                    out.extend(inner);
                    out.push(Event::End(TagEnd::Heading(level)));
                }
                Event::Start(Tag::CodeBlock(kind)) => {
                    let mut code = String::new();
                    for event in events.by_ref() {
                        match event {
                            Event::End(TagEnd::CodeBlock) => break,
                            Event::Text(text) => code.push_str(&text),
                            _ => {}
                        }
                    }
                    let language = match &kind {
                        CodeBlockKind::Fenced(info) => info.split_whitespace().next().unwrap_or(""),
                        CodeBlockKind::Indented => "",
                    };
                    out.push(Event::Html(CowStr::from(self.code_block(&code, language))));
                }
                Event::InlineMath(latex) => {
                    out.push(Event::InlineHtml(CowStr::from(math(&latex, Math::Inline))))
                }
                Event::DisplayMath(latex) => {
                    out.push(Event::InlineHtml(CowStr::from(math(&latex, Math::Display))))
                }
                other => out.push(other),
            }
        }
        out
    }

    /// A GitHub-style anchor for a heading: lower case, spaces as hyphens,
    /// other punctuation dropped, and `-1`, `-2` added to repeats.
    fn slug(&mut self, text: &str) -> String {
        let base = slugify(text);
        let count = self.slugs.entry(base.clone()).or_insert(0);
        let slug = if *count == 0 {
            base.clone()
        } else {
            format!("{base}-{count}")
        };
        *count += 1;
        slug
    }

    /// A Mermaid diagram as SVG: one for each look the page has, of which
    /// the style sheet shows one. `None` when it cannot be drawn.
    fn diagram(&self, source: &str) -> Option<String> {
        let draw = |palette| {
            let layout = sumi_diagram::layout(source, palette).ok()?;
            Some(sumi_diagram::to_svg(&layout))
        };
        let light = draw(&LIGHT_DIAGRAMS)?;
        if self.options.print || self.options.css.is_some() {
            return Some(format!("<figure class=\"diagram\">{light}</figure>\n"));
        }
        let dark = draw(&DARK_DIAGRAMS)?;
        Some(format!(
            "<figure class=\"diagram\"><span class=\"diagram-light\">{light}</span>\
             <span class=\"diagram-dark\">{dark}</span></figure>\n"
        ))
    }

    fn code_block(&self, code: &str, language: &str) -> String {
        if self.options.math && language.eq_ignore_ascii_case("math") {
            return format!("{}\n", math(code.trim_end_matches('\n'), Math::Block));
        }
        if sumi_diagram::AVAILABLE
            && self.options.diagrams
            && language.eq_ignore_ascii_case("mermaid")
        {
            if let Some(figure) = self.diagram(code) {
                return figure;
            }
        }
        let mut html = String::with_capacity(code.len() * 2 + 64);
        html.push_str("<pre><code");
        if !language.is_empty() {
            let _ = write!(html, " class=\"language-{}\"", escape(language));
        }
        html.push('>');
        let tokens = if self.options.highlight {
            sumi_highlight::highlight(code, language)
        } else {
            Vec::new()
        };
        if tokens.is_empty() {
            html.push_str(&escape(code));
        } else {
            let offsets = Utf16Offsets::new(code);
            let mut at = 0;
            for token in tokens {
                let (start, end) = (
                    offsets.byte(token.utf16_start),
                    offsets.byte(token.utf16_end),
                );
                if start < at || end <= start {
                    continue;
                }
                html.push_str(&escape(&code[at..start]));
                let _ = write!(
                    html,
                    "<span class=\"tok-{}\">{}</span>",
                    token_class(token.kind),
                    escape(&code[start..end])
                );
                at = end;
            }
            html.push_str(&escape(&code[at..]));
        }
        html.push_str("</code></pre>\n");
        html
    }
}

/// The colors of diagrams in the light look of the built-in style sheet.
const LIGHT_DIAGRAMS: Palette = Palette {
    text: 0x1F23_28FF,
    secondary_text: 0x5963_6EFF,
    background: 0xFFFF_FFFF,
    accent: 0x0969_DAFF,
    line: 0xD1D9_E0FF,
};

/// The colors of diagrams in its dark look.
const DARK_DIAGRAMS: Palette = Palette {
    text: 0xE6ED_F3FF,
    secondary_text: 0x9198_A1FF,
    background: 0x0D11_17FF,
    accent: 0x4493_F8FF,
    line: 0x3D44_4DFF,
};

/// The text of a heading's events, as its anchor is made from.
fn heading_text(events: &[Event<'_>]) -> String {
    let mut text = String::new();
    for event in events {
        match event {
            Event::Text(t) | Event::Code(t) | Event::InlineMath(t) => text.push_str(t),
            Event::SoftBreak | Event::HardBreak => text.push(' '),
            _ => {}
        }
    }
    text
}

fn slugify(text: &str) -> String {
    let mut slug = String::with_capacity(text.len());
    for c in text.trim().chars() {
        if c.is_alphanumeric() || c == '_' || c == '-' {
            slug.extend(c.to_lowercase());
        } else if c == ' ' {
            slug.push('-');
        }
    }
    slug
}

/// Where a formula is.
#[derive(Clone, Copy)]
enum Math {
    /// Within a line of text: `$...$`.
    Inline,
    /// On a line of its own, within a paragraph: `$$...$$`.
    Display,
    /// A `math` code block.
    Block,
}

/// A formula as its source, in an element that says it is math, with the
/// delimiters that KaTeX's and MathJax's auto-render read.
fn math(latex: &str, kind: Math) -> String {
    let latex = escape(latex);
    match kind {
        Math::Inline => format!("<span class=\"math math-inline\">\\({latex}\\)</span>"),
        Math::Display => format!("<span class=\"math math-display\">\\[{latex}\\]</span>"),
        Math::Block => format!("<div class=\"math math-display\">\\[{latex}\\]</div>"),
    }
}

fn token_class(kind: TokenKind) -> &'static str {
    match kind {
        TokenKind::Keyword => "keyword",
        TokenKind::Type => "type",
        TokenKind::Constant => "constant",
        TokenKind::String => "string",
        TokenKind::Number => "number",
        TokenKind::Comment => "comment",
        TokenKind::Function => "function",
        TokenKind::Attribute => "attribute",
        TokenKind::Variable => "variable",
        TokenKind::Property => "property",
    }
}

/// Byte offsets of UTF-16 offsets in a string, as the highlighter counts.
struct Utf16Offsets {
    /// For each UTF-16 offset that starts a character, its byte offset; the
    /// end of the text last.
    bytes: Vec<(u32, usize)>,
}

impl Utf16Offsets {
    fn new(text: &str) -> Self {
        let mut bytes = Vec::with_capacity(text.len() + 1);
        let mut unit = 0u32;
        for (byte, c) in text.char_indices() {
            bytes.push((unit, byte));
            unit += c.len_utf16() as u32;
        }
        bytes.push((unit, text.len()));
        Utf16Offsets { bytes }
    }

    /// The byte offset of `unit`, or of the character it falls in.
    fn byte(&self, unit: u32) -> usize {
        match self.bytes.binary_search_by_key(&unit, |&(u, _)| u) {
            Ok(i) => self.bytes[i].1,
            Err(i) => self.bytes[i.saturating_sub(1)].1,
        }
    }
}

/// Text with `&`, `<`, `>` and `"` escaped, for text and attribute values.
fn escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            c => out.push(c),
        }
    }
    out
}

/// Lone carriage returns as line feeds, as Sumi reads them.
fn lone_cr(text: &str) -> std::borrow::Cow<'_, str> {
    if !text.contains('\r') {
        return std::borrow::Cow::Borrowed(text);
    }
    std::borrow::Cow::Owned(text.replace("\r\n", "\n").replace('\r', "\n"))
}

#[cfg(test)]
mod tests;
