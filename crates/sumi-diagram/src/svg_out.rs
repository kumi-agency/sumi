//! Writes a layout as SVG, for HTML pages.

use std::fmt::Write as _;

use crate::color;
use crate::{DiagramItem, DiagramLayout, PathCommand, TextAnchor};

/// `layout` as an `<svg>` element for an HTML page: shapes and text only,
/// with no scripts, links or references to anything outside. It is as wide
/// as the layout, or as the page when that is narrower.
pub fn to_svg(layout: &DiagramLayout) -> String {
    let mut out = String::with_capacity(layout.items.len() * 120 + 512);
    let (width, height) = (Number(layout.width), Number(layout.height));
    let _ = write!(
        out,
        "<svg xmlns=\"http://www.w3.org/2000/svg\" role=\"img\" width=\"{width}\" height=\"{height}\" \
         viewBox=\"0 0 {width} {height}\" style=\"max-width:100%;height:auto\" \
         font-family=\"system-ui, -apple-system, 'Segoe UI', Roboto, 'Noto Sans', sans-serif\">\
         <title>{}</title>",
        escape(&layout.label)
    );
    let _ = write!(out, "<rect width=\"{width}\" height=\"{height}\"");
    attribute(&mut out, "fill", layout.background);
    out.push_str("/>");
    for item in &layout.items {
        match item {
            DiagramItem::Path {
                commands,
                fill,
                stroke,
            } => {
                out.push_str("<path d=\"");
                for command in commands {
                    path_command(&mut out, command);
                }
                out.push('"');
                match fill {
                    Some(fill) => attribute(&mut out, "fill", *fill),
                    None => out.push_str(" fill=\"none\""),
                }
                if let Some(stroke) = stroke {
                    attribute(&mut out, "stroke", stroke.color);
                    let _ = write!(out, " stroke-width=\"{}\"", Number(stroke.width));
                    if !stroke.dash.is_empty() {
                        out.push_str(" stroke-dasharray=\"");
                        for (i, dash) in stroke.dash.iter().enumerate() {
                            let space = if i == 0 { "" } else { " " };
                            let _ = write!(out, "{space}{}", Number(*dash));
                        }
                        out.push('"');
                    }
                    if stroke.round {
                        out.push_str(" stroke-linecap=\"round\" stroke-linejoin=\"round\"");
                    }
                }
                out.push_str("/>");
            }
            DiagramItem::Text(text) => {
                let (x, y) = (Number(text.x), Number(text.y));
                let _ = write!(
                    out,
                    "<text x=\"{x}\" y=\"{y}\" font-size=\"{}\"",
                    Number(text.size)
                );
                match text.anchor {
                    TextAnchor::Start => {}
                    TextAnchor::Middle => out.push_str(" text-anchor=\"middle\""),
                    TextAnchor::End => out.push_str(" text-anchor=\"end\""),
                }
                if text.angle != 0.0 {
                    let _ = write!(out, " transform=\"rotate({} {x} {y})\"", Number(text.angle));
                }
                attribute(&mut out, "fill", text.color);
                out.push('>');
                for run in &text.runs {
                    let styled = run.bold || run.italic || run.underline;
                    if styled {
                        out.push_str("<tspan");
                        for (set, attribute) in [
                            (run.bold, " font-weight=\"bold\""),
                            (run.italic, " font-style=\"italic\""),
                            (run.underline, " text-decoration=\"underline\""),
                        ] {
                            if set {
                                out.push_str(attribute);
                            }
                        }
                        out.push('>');
                    }
                    out.push_str(&escape(&run.text));
                    if styled {
                        out.push_str("</tspan>");
                    }
                }
                out.push_str("</text>");
            }
        }
    }
    out.push_str("</svg>");
    out
}

/// A paint attribute, with its opacity when it is translucent.
fn attribute(out: &mut String, name: &str, color: u32) {
    let (css, alpha) = color::css(color);
    let _ = write!(out, " {name}=\"{css}\"");
    if alpha < 1.0 {
        let _ = write!(out, " {name}-opacity=\"{}\"", Number(alpha));
    }
}

fn path_command(out: &mut String, command: &PathCommand) {
    let mut write_command = |name: char, numbers: &[f32]| {
        out.push(name);
        for (i, n) in numbers.iter().enumerate() {
            let space = if i == 0 { "" } else { " " };
            let _ = write!(out, "{space}{}", Number(*n));
        }
    };
    match *command {
        PathCommand::MoveTo { x, y } => write_command('M', &[x, y]),
        PathCommand::LineTo { x, y } => write_command('L', &[x, y]),
        PathCommand::CubicTo {
            x1,
            y1,
            x2,
            y2,
            x,
            y,
        } => write_command('C', &[x1, y1, x2, y2, x, y]),
        PathCommand::QuadTo { x1, y1, x, y } => write_command('Q', &[x1, y1, x, y]),
        PathCommand::Close => write_command('Z', &[]),
    }
}

/// A number with at most two decimals.
struct Number(f32);

impl std::fmt::Display for Number {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        // Adding 0 turns -0 into 0.
        write!(f, "{}", (self.0 * 100.0).round() / 100.0 + 0.0)
    }
}

fn escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            // Not allowed in XML.
            c if c.is_control() && !matches!(c, '\n' | '\t') => {}
            c => out.push(c),
        }
    }
    out
}
