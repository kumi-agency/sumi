use super::*;

fn html(markdown: &str) -> String {
    render_fragment(markdown, &HtmlOptions::new("Test"))
}

#[test]
fn renders_commonmark_and_github_extensions() {
    let out = html("# Title\n\nSome **bold**, ~~gone~~ and `code`.\n\n- [x] done\n- [ ] todo\n\n| A | B |\n|---|:-:|\n| 1 | 2 |\n");
    assert!(out.contains(r#"<h1 id="title">Title</h1>"#), "{out}");
    assert!(out.contains("<strong>bold</strong>"));
    assert!(out.contains("<del>gone</del>"));
    assert!(out.contains("<code>code</code>"));
    assert!(
        out.contains(r#"<input disabled="" type="checkbox" checked=""/>"#),
        "{out}"
    );
    assert!(out.contains("<table>"));
    assert!(
        out.contains(r#"<th style="text-align: center">B</th>"#),
        "{out}"
    );
}

#[test]
fn headings_get_github_style_anchors_and_repeats_are_numbered() {
    let out = html(
        "# Getting Started!\n\n## Usage\n\n## Usage\n\n## `run()` and *more*\n\n## Ünïcode 2\n",
    );
    assert!(out.contains(r#"<h1 id="getting-started">"#), "{out}");
    assert!(out.contains(r#"<h2 id="usage">Usage</h2>"#));
    assert!(out.contains(r#"<h2 id="usage-1">Usage</h2>"#));
    assert!(out.contains(r#"<h2 id="run-and-more">"#), "{out}");
    assert!(out.contains(r#"<h2 id="ünïcode-2">"#), "{out}");
}

#[test]
fn highlights_code_in_known_languages() {
    let out = html("```rust\nlet x = \"a<b\"; // done\n```\n");
    assert!(
        out.contains(r#"<pre><code class="language-rust">"#),
        "{out}"
    );
    assert!(
        out.contains(r#"<span class="tok-keyword">let</span>"#),
        "{out}"
    );
    assert!(
        out.contains(r#"<span class="tok-string">&quot;a&lt;b&quot;</span>"#),
        "{out}"
    );
    assert!(
        out.contains(r#"<span class="tok-comment">// done</span>"#),
        "{out}"
    );
}

#[test]
fn code_in_unknown_languages_and_without_highlighting_is_escaped_text() {
    let out = html("```nothing\n<b>&</b>\n```\n\n    indented <i>\n");
    assert!(
        out.contains(r#"<pre><code class="language-nothing">&lt;b&gt;&amp;&lt;/b&gt;"#),
        "{out}"
    );
    assert!(
        out.contains("<pre><code>indented &lt;i&gt;\n</code></pre>"),
        "{out}"
    );

    let plain = render_fragment(
        "```rust\nlet x = 1;\n```\n",
        &HtmlOptions {
            highlight: false,
            ..HtmlOptions::new("t")
        },
    );
    assert!(
        plain.contains("let x = 1;") && !plain.contains("tok-"),
        "{plain}"
    );
}

#[test]
fn highlighting_counts_characters_outside_the_basic_plane() {
    let out = html("```rust\nlet s = \"😀\"; let t = 1;\n```\n");
    assert!(
        out.contains(r#"<span class="tok-string">&quot;😀&quot;</span>"#),
        "{out}"
    );
    assert!(
        out.contains(r#"<span class="tok-number">1</span>"#),
        "{out}"
    );
}

#[test]
fn formulas_keep_their_source() {
    let out = html("Inline $a<b$ here.\n\n$$\nx^2\n$$\n\n```math\n\\frac{1}{2}\n```\n");
    assert!(
        out.contains(r#"<span class="math math-inline">\(a&lt;b\)</span>"#),
        "{out}"
    );
    assert!(
        out.contains(r#"<span class="math math-display">\["#),
        "{out}"
    );
    assert!(
        out.contains(r#"<div class="math math-display">\[\frac{1}{2}\]</div>"#),
        "{out}"
    );

    let off = render_fragment(
        "Costs $5 and $10.",
        &HtmlOptions {
            math: false,
            ..HtmlOptions::new("t")
        },
    );
    assert!(off.contains("Costs $5 and $10."), "{off}");
}

#[test]
fn a_page_has_a_title_a_style_and_the_content() {
    let page = render_page("# Hi\n", &HtmlOptions::new("A <b> & c"));
    assert!(page.starts_with("<!DOCTYPE html>"));
    assert!(page.contains("<title>A &lt;b&gt; &amp; c</title>"));
    assert!(page.contains("<meta charset=\"utf-8\">"));
    assert!(page.contains("prefers-color-scheme: dark"));
    assert!(page.contains(r#"<main class="sumi">"#));
    assert!(page.contains(r#"<h1 id="hi">Hi</h1>"#));
    assert!(page.trim_end().ends_with("</html>"));
}

#[test]
fn a_style_sheet_of_ones_own_replaces_the_built_in_one_and_cannot_close_its_element() {
    let options = HtmlOptions {
        css: Some("body { color: red; } </style><script>".into()),
        ..HtmlOptions::new("t")
    };
    let page = render_page("text", &options);
    assert!(page.contains("body { color: red; }"));
    assert!(!page.contains("prefers-color-scheme: dark"));
    assert!(!page.contains("</style><script>"), "{page}");
}

#[test]
fn a_page_for_print_has_the_light_look_alone() {
    let page = render_page(
        "text",
        &HtmlOptions {
            print: true,
            ..HtmlOptions::new("t")
        },
    );
    assert!(page.contains("--text: #1f2328"));
    assert!(page.contains("@media print"));
    assert!(!page.contains("prefers-color-scheme: dark"), "{page}");
}

#[test]
fn line_endings_of_any_kind_are_read() {
    assert_eq!(html("a\r\nb\rc"), html("a\nb\nc"));
}

#[test]
fn raw_html_in_the_document_is_kept() {
    let out = html("<details><summary>More</summary>\n\nHidden.\n\n</details>\n");
    assert!(out.contains("<details><summary>More</summary>"), "{out}");
}

#[test]
fn mermaid_blocks_are_drawn() {
    let source = "```mermaid\nflowchart LR\n A[开始] --> B\n```\n";
    let page = render_page(source, &HtmlOptions::new("t"));
    assert_eq!(page.matches("<svg ").count(), 2, "a light and a dark one");
    assert!(page.contains("<figure class=\"diagram\"><span class=\"diagram-light\"><svg "));
    assert!(page.contains(">开始</text>"));
    assert!(!page.contains("language-mermaid"));

    let print = HtmlOptions {
        print: true,
        ..HtmlOptions::new("t")
    };
    let page = render_page(source, &print);
    assert_eq!(page.matches("<svg ").count(), 1, "the light one alone");
    assert!(page.contains("<figure class=\"diagram\"><svg "));

    let off = HtmlOptions {
        diagrams: false,
        ..HtmlOptions::new("t")
    };
    assert!(render_fragment(source, &off).starts_with("<pre><code class=\"language-mermaid\">"));
}

#[test]
fn a_diagram_with_a_mistake_stays_code() {
    let html = render_fragment("```mermaid\nnope <b>\n```\n", &HtmlOptions::new("t"));
    assert_eq!(
        html,
        "<pre><code class=\"language-mermaid\">nope &lt;b&gt;\n</code></pre>\n"
    );
}
