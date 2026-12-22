//! Lays out with mermaid-svg in the colors of a palette, then makes the
//! result easy to read on any theme.

use mermaid_svg::{Diagram, Theme};

use crate::color::{self, contrast, is_gray, luminance, mix, over};
use crate::geometry::{Outline, Transform};
use crate::{
    svg, DiagramError, DiagramItem, DiagramLayout, DiagramText, Palette, PathCommand, TextAnchor,
};

/// Diagrams with more drawing commands than this are refused: drawing them
/// would take too long, and nobody could read them.
const MAX_ITEMS: usize = 20_000;
/// The most connections between nodes, as Mermaid's own limit: laying out
/// more takes seconds.
const MAX_EDGES: usize = 500;
/// The largest width and height of a diagram.
const MAX_SIZE: f32 = 16_000.0;

pub(crate) fn layout(source: &str, palette: &Palette) -> Result<DiagramLayout, DiagramError> {
    let (diagram, meta) =
        mermaid_svg::parse_with_meta(source).map_err(|e| DiagramError::new(e.to_string()))?;
    let edges = match &diagram {
        Diagram::Flowchart(d) => d.edges.len(),
        Diagram::State(d) => d.transitions.len(),
        Diagram::Class(d) => d.relations.len(),
        Diagram::Er(d) => d.relations.len(),
        Diagram::Requirement(d) => d.relations.len(),
        Diagram::Architecture(d) => d.edges.len(),
        _ => 0,
    };
    if edges > MAX_EDGES {
        return Err(too_large());
    }
    let look = Look::new(palette);
    // A theme that the diagram names itself brings its own background.
    let named = meta.theme.as_deref().and_then(Theme::by_name);
    let background = named
        .as_ref()
        .and_then(|theme| color::parse(&theme.bg))
        .unwrap_or(look.background);
    let svg = mermaid_svg::render_with(source, &look.theme())
        .map_err(|e| DiagramError::new(e.to_string()))?;
    let mut drawing = svg::read(&svg, background)
        .ok_or_else(|| DiagramError::new("internal error: the diagram could not be read back"))?;
    if drawing.items.is_empty() {
        return Err(DiagramError::new("the diagram is empty"));
    }
    if drawing.items.len() > MAX_ITEMS || drawing.width.max(drawing.height) > MAX_SIZE {
        return Err(too_large());
    }
    let text = named
        .as_ref()
        .and_then(|theme| color::parse(&theme.fg))
        .unwrap_or(look.text);
    make_legible(&mut drawing.items, background, text);
    grow_to_text(&mut drawing);

    let kind = kind_name(&drawing.role);
    let label = label(
        kind,
        drawing.title.as_deref().or(meta.title.as_deref()),
        drawing.description.as_deref(),
        &drawing.items,
    );
    Ok(DiagramLayout {
        kind: kind.to_owned(),
        label,
        width: drawing.width,
        height: drawing.height,
        background,
        items: drawing.items,
    })
}

fn too_large() -> DiagramError {
    DiagramError::new("the diagram is too large")
}

// MARK: Colors

/// A palette with its translucent colors flattened.
struct Look {
    dark: bool,
    /// Whether thin lines have to stand out, as in high contrast themes.
    strong: bool,
    text: u32,
    secondary: u32,
    background: u32,
    accent: u32,
    line: u32,
}

impl Look {
    fn new(palette: &Palette) -> Self {
        let dark = luminance(palette.text | 0xFF) > 0.4;
        let page = if dark { 0x1C1C_1EFF } else { 0xFFFF_FFFF };
        let background = over(palette.background, page);
        let line = over(palette.line, background);
        Look {
            dark,
            strong: contrast(line, background) >= 3.0,
            text: over(palette.text, background),
            secondary: over(palette.secondary_text, background),
            background,
            accent: over(palette.accent, background),
            line,
        }
    }

    fn theme(&self) -> Theme {
        let css = |color: u32| color::css(color).0;
        // What nodes are filled with: closer to white than the background
        // in a light look, a little lighter than it in a dark one.
        let base = if self.dark {
            mix(0xFFFF_FFFF, self.background, 0.06)
        } else {
            mix(0xFFFF_FFFF, self.background, 0.7)
        };
        let fill = if self.strong {
            base
        } else {
            mix(self.accent, base, if self.dark { 0.14 } else { 0.08 })
        };
        let border = if self.strong {
            self.text
        } else {
            mix(self.accent, self.background, 0.75)
        };
        let edge = if self.strong {
            self.text
        } else {
            mix(self.text, self.background, 0.75)
        };
        let cluster = mix(self.text, self.background, 0.04);
        let note = mix(0xFFC8_00FF, self.background, 0.18);
        let note_border = if self.strong {
            self.text
        } else {
            mix(0xD9A4_00FF, self.background, 0.7)
        };
        let base_theme = if self.dark {
            Theme::dark()
        } else {
            Theme::default_theme()
        };
        let tint = |amount: f32| css(mix(self.accent, self.background, amount)).into();
        Theme {
            fg: css(self.text).into(),
            fg_muted: css(self.secondary).into(),
            bg: css(self.background).into(),
            actor_fill: css(fill).into(),
            actor_stroke: css(border).into(),
            lifeline: css(if self.strong {
                self.text
            } else {
                mix(self.text, self.background, 0.35)
            })
            .into(),
            arrow_stroke: css(edge).into(),
            note_fill: css(note).into(),
            note_stroke: css(note_border).into(),
            activation_fill: css(mix(self.accent, base, 0.25)).into(),
            activation_stroke: css(border).into(),
            frame_label_fill: css(mix(self.accent, base, 0.2)).into(),
            flow_node_fill: css(fill).into(),
            flow_node_stroke: css(border).into(),
            flow_edge_stroke: css(edge).into(),
            flow_label_bg: css(self.background).into(),
            flow_cluster_fill: css(cluster).into(),
            flow_cluster_stroke: css(if self.strong {
                self.text
            } else {
                mix(self.line, self.text, 0.6)
            })
            .into(),
            pie_stroke: Some(css(self.background).into()),
            // Mermaid's own colors for light bars are too pale to see on
            // anything but white.
            xychart_palette: SERIES
                .iter()
                .map(|&hue| css(mix(hue.unwrap_or(self.accent), self.background, 0.7)).into())
                .collect(),
            quadrant_default_fills: [tint(0.18), tint(0.12), tint(0.06), tint(0.12)],
            ..base_theme
        }
    }
}

/// The colors of a chart's series; `None` is the palette's accent.
const SERIES: [Option<u32>; 8] = [
    None,
    Some(0xE67E_22FF),
    Some(0x27AE_60FF),
    Some(0x8E44_ADFF),
    Some(0xC039_2BFF),
    Some(0x16A0_85FF),
    Some(0xD4A0_17FF),
    Some(0x7F8C_8DFF),
];

/// The least contrast between a line of text and what is behind it.
const MIN_TEXT_CONTRAST: f32 = 4.0;
/// The same for lines and shapes drawn straight on the background.
const MIN_LINE_CONTRAST: f32 = 1.6;

/// Changes colors that cannot be seen on what they are drawn over, such as
/// light text on a node that the source fills with a light color, or black
/// lines on a dark background, and finds the room that text has in the
/// shape around it.
fn make_legible(items: &mut [DiagramItem], background: u32, foreground: u32) {
    // The filled shapes so far, in the order they are painted.
    let mut shapes: Vec<(Outline, u32)> = Vec::new();
    // The last line color that was replaced, and by what: the heads of the
    // line follow it.
    let mut replaced = None;
    for item in items {
        match item {
            DiagramItem::Path {
                commands,
                fill,
                stroke,
            } => {
                if let (None, Some(stroke), Some(&PathCommand::MoveTo { x, y })) =
                    (&fill, &stroke, commands.first())
                {
                    let color = stroke.color;
                    let unseen = |on: u32| contrast(over(color, on), on) < MIN_LINE_CONTRAST;
                    replaced = (color & 0xFF == 0xFF
                        && is_gray(color)
                        && unseen(background)
                        && unseen(behind(&shapes, x, y, background)))
                    .then(|| (color, mix(foreground, background, 0.6)));
                }
                if let Some((old, new)) = replaced {
                    if let Some(stroke) = stroke.as_mut().filter(|s| s.color == old) {
                        stroke.color = new;
                    }
                    if *fill == Some(old) {
                        *fill = Some(new);
                    }
                }
                if let Some(color) = *fill {
                    if let Some(outline) = Outline::new(commands) {
                        shapes.push((outline, color));
                    }
                }
            }
            DiagramItem::Text(text) => fit_text(text, &shapes, background, foreground),
        }
    }
}

/// The color at a point: the filled shapes there, one over the other.
fn behind(shapes: &[(Outline, u32)], x: f32, y: f32, background: u32) -> u32 {
    shapes
        .iter()
        .filter(|(outline, _)| outline.contains(x, y))
        .fold(background, |under, (_, color)| over(*color, under))
}

fn fit_text(text: &mut DiagramText, shapes: &[(Outline, u32)], background: u32, foreground: u32) {
    let width = estimated_width(text);
    // The middle of the line, a little above its baseline.
    let (left, right) = extent(text, width);
    let (x, y) = turned(text, (left + right) / 2.0, -0.35 * text.size);

    let under = behind(shapes, x, y, background);
    if contrast(over(text.color, under), under) < MIN_TEXT_CONTRAST {
        text.color = [foreground, background, 0x0000_00FF, 0xFFFF_FFFF]
            .into_iter()
            .find(|&color| contrast(color, under) >= 4.5)
            .unwrap_or(if luminance(under) > 0.18 {
                0x0000_00FF
            } else {
                0xFFFF_FFFF
            });
    }

    // The smallest shape around the text that was meant to hold it.
    if text.max_width.is_none() && text.angle.abs() < 0.01 {
        text.max_width = shapes
            .iter()
            .filter(|(outline, _)| outline.contains(x, y))
            .map(|(outline, _)| match text.anchor {
                TextAnchor::Start => outline.bounds.right - text.x,
                TextAnchor::End => text.x - outline.bounds.left,
                TextAnchor::Middle => {
                    2.0 * (text.x - outline.bounds.left).min(outline.bounds.right - text.x)
                }
            })
            .map(|room| room - 4.0)
            .filter(|&room| room >= width)
            .min_by(f32::total_cmp);
    }
}

/// Where a line of text `width` wide starts and ends, from its anchor.
fn extent(text: &DiagramText, width: f32) -> (f32, f32) {
    match text.anchor {
        TextAnchor::Start => (0.0, width),
        TextAnchor::Middle => (-width / 2.0, width / 2.0),
        TextAnchor::End => (-width, 0.0),
    }
}

/// The point `along` the baseline of a text from its anchor, and `down`
/// from it.
fn turned(text: &DiagramText, along: f32, down: f32) -> (f32, f32) {
    let (sin, cos) = text.angle.to_radians().sin_cos();
    (
        text.x + along * cos - down * sin,
        text.y + along * sin + down * cos,
    )
}

/// The least space between text and the edge of the diagram.
const MARGIN: f32 = 6.0;

/// Makes the canvas larger where text would stick out of it.
fn grow_to_text(drawing: &mut svg::Drawing) {
    let (mut left, mut top) = (0.0f32, 0.0f32);
    let (mut right, mut bottom) = (drawing.width, drawing.height);
    for item in &drawing.items {
        let DiagramItem::Text(text) = item else {
            continue;
        };
        let (start, end) = extent(text, estimated_width(text));
        for along in [start, end] {
            for down in [-0.8 * text.size, 0.25 * text.size] {
                let (x, y) = turned(text, along, down);
                left = left.min(x - MARGIN);
                right = right.max(x + MARGIN);
                top = top.min(y - MARGIN);
                bottom = bottom.max(y + MARGIN);
            }
        }
    }
    let shift = Transform::translate(-left, -top);
    if left < 0.0 || top < 0.0 {
        for item in &mut drawing.items {
            match item {
                DiagramItem::Path { commands, .. } => shift.map(commands),
                DiagramItem::Text(text) => (text.x, text.y) = shift.apply(text.x, text.y),
            }
        }
    }
    drawing.width = right - left;
    drawing.height = bottom - top;
}

/// About how wide a line of text comes out in a system font.
pub(crate) fn estimated_width(text: &DiagramText) -> f32 {
    let em: f32 = text
        .runs
        .iter()
        .map(|run| {
            let em: f32 = run.text.chars().map(advance).sum();
            em * if run.bold { 1.06 } else { 1.0 }
        })
        .sum();
    em * text.size
}

/// A character's advance in em.
fn advance(c: char) -> f32 {
    match c {
        ' ' | 'i' | 'l' | 'I' | 'j' | '.' | ',' | ':' | ';' | '\'' | '!' | '|' => 0.28,
        'f' | 'r' | 't' | '(' | ')' | '[' | ']' | '/' | '-' => 0.38,
        'M' | 'W' | 'm' | 'w' | '@' | '%' => 0.86,
        'A'..='Z' => 0.67,
        '\0'..='\u{10FF}' => 0.56,
        // From Hangul Jamo on, mostly East Asian characters, one em wide.
        _ => 1.0,
    }
}

// MARK: Words

/// The name of a diagram's kind, from mermaid's own (`flowchart-v2`).
fn kind_name(role: &str) -> &'static str {
    match role {
        "pie" => "Pie chart",
        "sequence" => "Sequence diagram",
        "flowchart-v2" => "Flowchart",
        "stateDiagram" => "State diagram",
        "classDiagram" => "Class diagram",
        "er" => "Entity relationship diagram",
        "gantt" => "Gantt chart",
        "journey" => "User journey",
        "timeline" => "Timeline",
        "sankey" => "Sankey diagram",
        "quadrantChart" => "Quadrant chart",
        "xychart" => "Chart",
        "radar" => "Radar chart",
        "packet" => "Packet diagram",
        "mindmap" => "Mind map",
        "gitGraph" => "Git graph",
        "requirement" => "Requirement diagram",
        "c4" => "C4 diagram",
        "block" => "Block diagram",
        "architecture" => "Architecture diagram",
        "kanban" => "Kanban board",
        "treemap" => "Treemap",
        _ => "Diagram",
    }
}

/// How much of a diagram's text its description holds, in characters.
const MAX_LABEL_LEN: usize = 1000;

fn label(
    kind: &str,
    title: Option<&str>,
    description: Option<&str>,
    items: &[DiagramItem],
) -> String {
    let mut out = kind.to_owned();
    for part in [title, description].into_iter().flatten() {
        out.push_str(": ");
        out.push_str(part.trim());
    }
    // An author's description says more than the labels in drawing order.
    if description.is_some() {
        return out;
    }
    let mut length = 0;
    let mut previous = String::new();
    for item in items {
        let DiagramItem::Text(text) = item else {
            continue;
        };
        let text = text.text();
        if text.trim().is_empty() || text == previous || Some(text.as_str()) == title {
            continue;
        }
        length += text.chars().count();
        if length > MAX_LABEL_LEN {
            out.push('…');
            break;
        }
        out.push_str(if previous.is_empty() { ". " } else { ", " });
        out.push_str(&text);
        previous = text;
    }
    out
}
