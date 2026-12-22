//! Reads the SVG that mermaid-svg writes: shapes, paths, text with
//! `<tspan>`s, groups, markers, clips and gradients, with presentation
//! attributes. Not a general SVG reader: there are no style sheets, no
//! images, and shadows and animations are left out.

use std::collections::HashMap;

use crate::color;
use crate::geometry::{self, Transform};
use crate::{DiagramItem, DiagramText, PathCommand, Stroke, TextAnchor, TextRun};

/// What an SVG document draws.
#[derive(Default)]
pub(crate) struct Drawing {
    pub role: String,
    pub title: Option<String>,
    pub description: Option<String>,
    pub width: f32,
    pub height: f32,
    pub items: Vec<DiagramItem>,
}

/// Reads an SVG document. `None` when it is not one, or has no size.
/// `background` is the color behind it: hollow arrow heads, which
/// mermaid-svg fills with white, are filled with that instead.
pub(crate) fn read(svg: &str, background: u32) -> Option<Drawing> {
    let root = parse(svg)?;
    if root.name != "svg" {
        return None;
    }
    let view_box = geometry::numbers(root.attr("viewBox")?);
    let &[left, top, width, height] = view_box.as_slice() else {
        return None;
    };
    if width <= 0.0 || height <= 0.0 {
        return None;
    }
    let child_text = |name: &str| {
        root.children
            .iter()
            .find(|n| n.name == name)
            .map(|n| n.all_text())
            .filter(|t| !t.is_empty())
    };
    let mut reader = Reader {
        definitions: HashMap::new(),
        items: Vec::new(),
        background,
    };
    reader.define(&root);
    let mut state = State::root();
    state.transform = Transform::translate(-left, -top);
    state.apply(&root);
    reader.children(&root, &state);
    Some(Drawing {
        role: root.attr("aria-roledescription").unwrap_or("").to_owned(),
        title: child_text("title"),
        description: child_text("desc"),
        width,
        height,
        items: reader.items,
    })
}

// MARK: XML

#[derive(Debug, Default)]
struct Node<'a> {
    /// Empty for text.
    name: &'a str,
    attrs: Vec<(&'a str, String)>,
    text: String,
    children: Vec<Node<'a>>,
}

impl Node<'_> {
    fn attr(&self, name: &str) -> Option<&str> {
        self.attrs
            .iter()
            .find(|(n, _)| *n == name)
            .map(|(_, v)| v.as_str())
    }

    fn number(&self, name: &str) -> f32 {
        self.attr(name).and_then(length).unwrap_or(0.0)
    }

    fn all_text(&self) -> String {
        let mut out = self.text.clone();
        for child in &self.children {
            out.push_str(&child.all_text());
        }
        out
    }
}

/// A length in pixels, such as `12` or `12px`.
fn length(text: &str) -> Option<f32> {
    let value: f32 = text.trim().trim_end_matches("px").parse().ok()?;
    value.is_finite().then_some(value)
}

/// Parses the elements and text of an XML document, without namespaces or
/// a DTD. `None` when a tag is not closed.
fn parse(xml: &str) -> Option<Node<'_>> {
    let mut stack: Vec<Node<'_>> = vec![Node::default()];
    let mut rest = xml;
    while let Some(open) = rest.find('<') {
        if open > 0 {
            stack.last_mut()?.children.push(Node {
                text: unescape(&rest[..open]),
                ..Node::default()
            });
        }
        rest = &rest[open..];
        if let Some(after) = rest.strip_prefix("<!--") {
            rest = &after[after.find("-->")? + 3..];
            continue;
        }
        if rest.starts_with("<?") || rest.starts_with("<!") {
            rest = &rest[rest.find('>')? + 1..];
            continue;
        }
        let end = tag_end(rest)?;
        let tag = &rest[1..end];
        rest = &rest[end + 1..];
        if tag.starts_with('/') {
            let node = stack.pop()?;
            stack.last_mut()?.children.push(node);
            continue;
        }
        let (tag, empty) = match tag.strip_suffix('/') {
            Some(tag) => (tag, true),
            None => (tag, false),
        };
        let name_end = tag
            .find(|c: char| c.is_ascii_whitespace())
            .unwrap_or(tag.len());
        let node = Node {
            name: &tag[..name_end],
            attrs: attributes(&tag[name_end..]),
            ..Node::default()
        };
        if empty {
            stack.last_mut()?.children.push(node);
        } else {
            stack.push(node);
        }
    }
    let document = stack.pop()?;
    if !stack.is_empty() {
        return None;
    }
    document.children.into_iter().find(|n| !n.name.is_empty())
}

/// Where the tag at the start of `text` ends: the first `>` outside quotes.
fn tag_end(text: &str) -> Option<usize> {
    let mut quote = None;
    for (i, b) in text.bytes().enumerate() {
        match (quote, b) {
            (None, b'>') => return Some(i),
            (None, b'"' | b'\'') => quote = Some(b),
            (Some(q), b) if q == b => quote = None,
            _ => {}
        }
    }
    None
}

fn attributes(mut text: &str) -> Vec<(&str, String)> {
    let mut out = Vec::new();
    while let Some(equals) = text.find('=') {
        let name = text[..equals].trim();
        let value = text[equals + 1..].trim_start();
        let Some(quote) = value.chars().next().filter(|c| matches!(c, '"' | '\'')) else {
            break;
        };
        let value = &value[1..];
        let Some(end) = value.find(quote) else { break };
        out.push((name, unescape(&value[..end])));
        text = &value[end + 1..];
    }
    out
}

fn unescape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find('&') {
        out.push_str(&rest[..at]);
        rest = &rest[at..];
        let entity = rest.find(';').filter(|&end| end <= 10).and_then(|end| {
            let c = match &rest[1..end] {
                "amp" => '&',
                "lt" => '<',
                "gt" => '>',
                "quot" => '"',
                "apos" => '\'',
                name => {
                    let code = name.strip_prefix('#')?;
                    let code = match code.strip_prefix(['x', 'X']) {
                        Some(hex) => u32::from_str_radix(hex, 16).ok()?,
                        None => code.parse().ok()?,
                    };
                    char::from_u32(code)?
                }
            };
            Some((c, end))
        });
        match entity {
            Some((c, end)) => {
                out.push(c);
                rest = &rest[end + 1..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

// MARK: Drawing

/// Something in `<defs>` that shapes refer to by id.
enum Definition<'n, 'a> {
    Marker(&'n Node<'a>),
    /// The average color of a gradient.
    Gradient(u32),
    /// The box of a clip path.
    Clip(geometry::Bounds),
}

/// A paint: a color, or none.
type Paint = Option<u32>;

/// The inherited attributes at some place in the document.
#[derive(Clone)]
struct State {
    transform: Transform,
    fill: Paint,
    stroke: Paint,
    stroke_width: f32,
    dash: Vec<f32>,
    round_cap: bool,
    round_join: bool,
    opacity: f32,
    fill_opacity: f32,
    stroke_opacity: f32,
    font_size: f32,
    run: TextRun,
    anchor: TextAnchor,
    clip: Option<String>,
    fill_reference: Option<String>,
    stroke_reference: Option<String>,
    marker_start: Option<String>,
    marker_end: Option<String>,
}

impl State {
    fn root() -> Self {
        State {
            transform: Transform::IDENTITY,
            fill: Some(0x0000_00FF),
            stroke: None,
            stroke_width: 1.0,
            dash: Vec::new(),
            round_cap: false,
            round_join: false,
            opacity: 1.0,
            fill_opacity: 1.0,
            stroke_opacity: 1.0,
            font_size: crate::BASE_FONT_SIZE,
            run: TextRun::default(),
            anchor: TextAnchor::Start,
            clip: None,
            fill_reference: None,
            stroke_reference: None,
            marker_start: None,
            marker_end: None,
        }
    }

    /// The state inside `node`.
    fn within(&self, node: &Node<'_>) -> Self {
        let mut state = self.clone();
        state.apply(node);
        state
    }

    fn apply(&mut self, node: &Node<'_>) {
        for (name, value) in &node.attrs {
            self.set(name, value);
        }
        // Declarations in `style` win over attributes.
        for declaration in node.attr("style").unwrap_or("").split(';') {
            if let Some((name, value)) = declaration.split_once(':') {
                self.set(name.trim(), value.trim());
            }
        }
    }

    fn set(&mut self, name: &str, value: &str) {
        let value = value.trim_end_matches("!important").trim();
        let number = length(value);
        match name {
            "transform" => self.transform = self.transform.then(transform(value)),
            "fill" => paint(value, &mut self.fill, &mut self.fill_reference),
            "stroke" => paint(value, &mut self.stroke, &mut self.stroke_reference),
            "stroke-width" => self.stroke_width = number.unwrap_or(self.stroke_width).max(0.0),
            "stroke-dasharray" => {
                self.dash = geometry::numbers(value);
                if self.dash.iter().any(|d| *d < 0.0) || self.dash.iter().sum::<f32>() <= 0.0 {
                    self.dash.clear();
                }
                if self.dash.len() % 2 == 1 {
                    self.dash = self.dash.repeat(2);
                }
            }
            "stroke-linecap" => self.round_cap = value == "round",
            "stroke-linejoin" => self.round_join = value == "round",
            "opacity" => self.opacity *= number.unwrap_or(1.0),
            "fill-opacity" => self.fill_opacity = number.unwrap_or(1.0),
            "stroke-opacity" => self.stroke_opacity = number.unwrap_or(1.0),
            "font-size" => {
                self.font_size = match value.strip_suffix("em").and_then(length) {
                    Some(em) => self.font_size * em,
                    None => number.unwrap_or(self.font_size),
                }
            }
            "font-weight" => {
                self.run.bold = match value {
                    "bold" | "bolder" => true,
                    _ => number.is_some_and(|weight| weight >= 600.0),
                }
            }
            "font-style" => self.run.italic = matches!(value, "italic" | "oblique"),
            "text-decoration" => self.run.underline = value.contains("underline"),
            "text-anchor" => {
                self.anchor = match value {
                    "middle" => TextAnchor::Middle,
                    "end" => TextAnchor::End,
                    _ => TextAnchor::Start,
                }
            }
            "clip-path" => self.clip = reference(value).map(str::to_owned),
            "marker-start" => self.marker_start = reference(value).map(str::to_owned),
            "marker-end" => self.marker_end = reference(value).map(str::to_owned),
            _ => {}
        }
    }
}

/// The id in `url(#id)`.
fn reference(value: &str) -> Option<&str> {
    value.strip_prefix("url(#")?.strip_suffix(')')
}

fn paint(value: &str, paint: &mut Paint, id: &mut Option<String>) {
    *id = reference(value).map(str::to_owned);
    if matches!(value, "none" | "transparent") {
        *paint = None;
    } else if let Some(color) = color::parse(value) {
        *paint = Some(color);
    }
    // Anything else, such as a CSS variable, leaves the inherited paint.
}

fn transform(value: &str) -> Transform {
    let mut out = Transform::IDENTITY;
    for part in value.split(')') {
        let Some((name, arguments)) = part.split_once('(') else {
            continue;
        };
        let n = geometry::numbers(arguments);
        let at = |i: usize| n.get(i).copied();
        let step = match name.trim_matches(|c: char| c == ',' || c.is_ascii_whitespace()) {
            "translate" => Transform::translate(at(0).unwrap_or(0.0), at(1).unwrap_or(0.0)),
            "scale" => {
                let x = at(0).unwrap_or(1.0);
                Transform::scale(x, at(1).unwrap_or(x))
            }
            "rotate" => {
                let (x, y) = (at(1).unwrap_or(0.0), at(2).unwrap_or(0.0));
                Transform::translate(x, y)
                    .then(Transform::rotate(at(0).unwrap_or(0.0).to_radians()))
                    .then(Transform::translate(-x, -y))
            }
            "matrix" if n.len() == 6 => Transform {
                a: n[0],
                b: n[1],
                c: n[2],
                d: n[3],
                e: n[4],
                f: n[5],
            },
            _ => Transform::IDENTITY,
        };
        out = out.then(step);
    }
    out
}

struct Reader<'n, 'a> {
    definitions: HashMap<&'n str, Definition<'n, 'a>>,
    items: Vec<DiagramItem>,
    background: u32,
}

impl<'n, 'a> Reader<'n, 'a> {
    /// Finds the definitions in `node`, wherever they are.
    fn define(&mut self, node: &'n Node<'a>) {
        for child in &node.children {
            let definition = match child.name {
                "marker" => Some(Definition::Marker(child)),
                "linearGradient" | "radialGradient" => gradient(child).map(Definition::Gradient),
                "clipPath" => child
                    .children
                    .iter()
                    .find(|n| n.name == "rect")
                    .map(|rect| {
                        let (left, top) = (rect.number("x"), rect.number("y"));
                        Definition::Clip(geometry::Bounds {
                            left,
                            top,
                            right: left + rect.number("width"),
                            bottom: top + rect.number("height"),
                        })
                    }),
                _ => None,
            };
            if let (Some(id), Some(definition)) = (child.attr("id"), definition) {
                self.definitions.insert(id, definition);
            }
            self.define(child);
        }
    }

    fn children(&mut self, node: &'n Node<'a>, state: &State) {
        for child in &node.children {
            self.node(child, state);
        }
    }

    fn node(&mut self, node: &'n Node<'a>, state: &State) {
        match node.name {
            "g" | "a" | "svg" => {
                let state = state.within(node);
                self.children(node, &state);
            }
            "text" => {
                let state = state.within(node);
                self.text(node, &state);
            }
            _ => {
                if let Some(commands) = shape(node) {
                    let state = state.within(node);
                    self.path(commands, &state);
                }
            }
        }
    }

    fn color(&self, paint: Paint, reference: &Option<String>, opacity: f32) -> Paint {
        let color = match reference {
            Some(id) => match self.definitions.get(id.as_str()) {
                Some(Definition::Gradient(color)) => Some(*color),
                _ => paint,
            },
            None => paint,
        }?;
        let color = color::fade(color, opacity);
        (color & 0xFF != 0).then_some(color)
    }

    fn path(&mut self, mut commands: Vec<PathCommand>, state: &State) {
        if commands.len() < 2 {
            return;
        }
        let fill = self.color(
            state.fill,
            &state.fill_reference,
            state.fill_opacity * state.opacity,
        );
        let scale = state.transform.factor();
        let stroke = self
            .color(
                state.stroke,
                &state.stroke_reference,
                state.stroke_opacity * state.opacity,
            )
            .filter(|_| state.stroke_width > 0.0)
            .map(|color| Stroke {
                color,
                width: state.stroke_width * scale,
                dash: state.dash.iter().map(|d| d * scale).collect(),
                round: state.round_cap || state.round_join,
            });
        let ends = geometry::ends(&commands);
        state.transform.map(&mut commands);
        if fill.is_some() || stroke.is_some() {
            self.items.push(DiagramItem::Path {
                commands,
                fill,
                stroke,
            });
        }
        if let Some(ends) = ends {
            if let Some(id) = &state.marker_start {
                self.marker(id, ends.start, ends.start_angle, true, state);
            }
            if let Some(id) = &state.marker_end {
                self.marker(id, ends.end, ends.end_angle, false, state);
            }
        }
    }

    /// Draws a marker, such as an arrow head, at the end of a line that
    /// runs at `angle` there.
    fn marker(&mut self, id: &str, at: (f32, f32), angle: f32, start: bool, state: &State) {
        let Some(&Definition::Marker(marker)) = self.definitions.get(id) else {
            return;
        };
        let angle = match marker.attr("orient") {
            Some("auto") => angle,
            Some("auto-start-reverse") if start => geometry::reverse(angle),
            Some("auto-start-reverse") => angle,
            other => other.and_then(length).unwrap_or(0.0).to_radians(),
        };
        let view_box = marker.attr("viewBox").map(geometry::numbers);
        let (width, height) = (marker.number("markerWidth"), marker.number("markerHeight"));
        let scale = match view_box.as_deref() {
            Some(&[_, _, w, h]) if w > 0.0 && h > 0.0 => (width / w).min(height / h),
            _ => 1.0,
        };
        // Markers grow with the line, but by less than SVG says, where the
        // heads of thick lines come out larger than small nodes.
        let grow = match marker.attr("markerUnits") {
            Some("userSpaceOnUse") => 1.0,
            _ => state.stroke_width.max(0.1).powf(0.4),
        };
        // Heads in a neutral color take that of their line.
        let line = self.color(state.stroke, &state.stroke_reference, 1.0);
        let mut inner = State::root();
        inner.opacity = state.opacity;
        inner.transform = state
            .transform
            .then(Transform::translate(at.0, at.1))
            .then(Transform::rotate(angle))
            .then(Transform::scale(scale * grow, scale * grow))
            .then(Transform::translate(
                -marker.number("refX"),
                -marker.number("refY"),
            ));
        for child in &marker.children {
            // Shapes only: markers in markers would not end.
            if let Some(commands) = shape(child) {
                let mut state = inner.within(child);
                state.marker_start = None;
                state.marker_end = None;
                if state.fill == Some(0xFFFF_FFFF) {
                    state.fill = Some(self.background);
                } else if state.fill.is_some_and(color::is_gray) {
                    state.fill = line.or(state.fill);
                }
                if state.stroke.is_some_and(color::is_gray) {
                    state.stroke = line.or(state.stroke);
                }
                self.path(commands, &state);
            }
        }
    }

    fn text(&mut self, node: &'n Node<'a>, state: &State) {
        let mut lines = Lines {
            x: node.number("x"),
            y: node.number("y"),
            lines: Vec::new(),
        };
        lines.start(state);
        lines.y += offset(node, "dy", state);
        lines.add(node, state);

        let factor = state.transform.factor();
        let angle = state.transform.angle();
        let max_width =
            state
                .clip
                .as_ref()
                .and_then(|id| match self.definitions.get(id.as_str()) {
                    Some(Definition::Clip(bounds)) => Some(*bounds),
                    _ => None,
                });
        for (x, y, state, runs) in lines.lines {
            let runs = tidy(runs);
            let Some(color) = self.color(
                state.fill,
                &state.fill_reference,
                state.fill_opacity * state.opacity,
            ) else {
                continue;
            };
            if runs.is_empty() || state.font_size <= 0.0 {
                continue;
            }
            let room = max_width.map(|bounds| match state.anchor {
                TextAnchor::Start => bounds.right - x,
                TextAnchor::End => x - bounds.left,
                TextAnchor::Middle => 2.0 * (x - bounds.left).min(bounds.right - x),
            });
            let (x, y) = state.transform.apply(x, y);
            self.items.push(DiagramItem::Text(DiagramText {
                x,
                y,
                size: state.font_size * factor,
                anchor: state.anchor,
                angle,
                color,
                max_width: room.map(|r| r.max(1.0) * factor),
                runs,
            }));
        }
    }
}

/// `dy` or `dx`, in pixels.
fn offset(node: &Node<'_>, name: &str, state: &State) -> f32 {
    let Some(value) = node.attr(name) else {
        return 0.0;
    };
    match value.strip_suffix("em").and_then(length) {
        Some(em) => em * state.font_size,
        None => length(value).unwrap_or(0.0),
    }
}

/// The lines of a `<text>`: a `<tspan>` with a position starts a new one.
struct Lines {
    x: f32,
    y: f32,
    lines: Vec<(f32, f32, State, Vec<TextRun>)>,
}

impl Lines {
    fn start(&mut self, state: &State) {
        self.lines.push((self.x, self.y, state.clone(), Vec::new()));
    }

    fn add(&mut self, node: &Node<'_>, state: &State) {
        if let Some(line) = self.lines.last_mut() {
            line.0 = self.x;
            line.1 = self.y;
        }
        for child in &node.children {
            match child.name {
                "" => {
                    if let Some(line) = self.lines.last_mut() {
                        if line.3.is_empty() {
                            line.2 = state.clone();
                        }
                        line.3.push(TextRun {
                            text: child.text.clone(),
                            ..state.run.clone()
                        });
                    }
                }
                "tspan" | "a" => {
                    let state = state.within(child);
                    let x = child.attr("x").and_then(length);
                    let y = child.attr("y").and_then(length);
                    let dy = offset(child, "dy", &state);
                    if x.is_some() || y.is_some() || dy != 0.0 {
                        self.x = x.unwrap_or(self.x);
                        self.y = y.unwrap_or(self.y) + dy;
                        let blank = self
                            .lines
                            .last()
                            .is_some_and(|l| l.3.iter().all(|run| run.text.trim().is_empty()));
                        if blank {
                            self.lines.pop();
                        }
                        self.start(&state);
                    }
                    self.add(child, &state);
                }
                _ => {}
            }
        }
    }
}

/// Collapses white space as SVG does, and joins runs of the same style.
fn tidy(runs: Vec<TextRun>) -> Vec<TextRun> {
    let mut out: Vec<TextRun> = Vec::new();
    let mut space = true;
    for mut run in runs {
        let mut text = String::with_capacity(run.text.len());
        for c in run.text.chars() {
            // Not U+00A0, which keeps labels apart.
            if matches!(c, ' ' | '\t' | '\n' | '\r') {
                if !space {
                    text.push(' ');
                }
                space = true;
            } else if !c.is_control() {
                text.push(c);
                space = false;
            }
        }
        if text.is_empty() {
            continue;
        }
        match out.last_mut() {
            Some(last)
                if (last.bold, last.italic, last.underline)
                    == (run.bold, run.italic, run.underline) =>
            {
                last.text.push_str(&text);
            }
            _ => {
                run.text = text;
                out.push(run);
            }
        }
    }
    if let Some(last) = out.last_mut() {
        last.text.truncate(last.text.trim_end_matches(' ').len());
        if last.text.is_empty() {
            out.pop();
        }
    }
    out
}

/// The path of a shape element.
fn shape(node: &Node<'_>) -> Option<Vec<PathCommand>> {
    let n = |name| node.number(name);
    Some(match node.name {
        "rect" => {
            let (w, h) = (n("width"), n("height"));
            if w <= 0.0 || h <= 0.0 {
                return None;
            }
            let rx = node.attr("rx").and_then(length);
            let ry = node.attr("ry").and_then(length);
            let (rx, ry) = (rx.or(ry).unwrap_or(0.0), ry.or(rx).unwrap_or(0.0));
            geometry::rect(n("x"), n("y"), w, h, rx, ry)
        }
        "circle" if n("r") > 0.0 => geometry::ellipse(n("cx"), n("cy"), n("r"), n("r")),
        "ellipse" if n("rx") > 0.0 && n("ry") > 0.0 => {
            geometry::ellipse(n("cx"), n("cy"), n("rx"), n("ry"))
        }
        "line" => geometry::polyline(&[(n("x1"), n("y1")), (n("x2"), n("y2"))], false),
        "polygon" | "polyline" => {
            let numbers = geometry::numbers(node.attr("points")?);
            let points: Vec<(f32, f32)> = numbers
                .as_chunks::<2>()
                .0
                .iter()
                .map(|&[x, y]| (x, y))
                .collect();
            geometry::polyline(&points, node.name == "polygon")
        }
        "path" => geometry::parse_path(node.attr("d")?),
        _ => return None,
    })
}

/// The average color of a gradient's stops.
fn gradient(node: &Node<'_>) -> Option<u32> {
    let stops: Vec<color::Rgba> = node
        .children
        .iter()
        .filter(|n| n.name == "stop")
        .filter_map(|n| color::parse(n.attr("stop-color")?))
        .map(color::unpack)
        .collect();
    if stops.is_empty() {
        return None;
    }
    let count = stops.len() as f32;
    let mut sum = [0.0; 4];
    for stop in &stops {
        for (total, channel) in sum.iter_mut().zip(stop) {
            *total += channel / count;
        }
    }
    Some(color::pack(sum))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn draw(body: &str) -> Vec<DiagramItem> {
        read(
            &format!("<svg viewBox=\"0 0 100 50\">{body}</svg>"),
            0xFFFF_FFFF,
        )
        .expect("an SVG")
        .items
    }

    fn texts(items: &[DiagramItem]) -> Vec<&DiagramText> {
        items
            .iter()
            .filter_map(|i| match i {
                DiagramItem::Text(t) => Some(t),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn reads_the_root() {
        let d = read(
            "<svg aria-roledescription=\"pie\" viewBox=\"-10 -5 100 50\"><title>A &amp; B</title>\
             <desc>c</desc><line x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\" stroke=\"red\"/></svg>",
            0xFFFF_FFFF,
        )
        .unwrap();
        assert_eq!((d.width, d.height, d.role.as_str()), (100.0, 50.0, "pie"));
        assert_eq!(d.title.as_deref(), Some("A & B"));
        assert_eq!(d.description.as_deref(), Some("c"));
        let DiagramItem::Path {
            commands, stroke, ..
        } = &d.items[0]
        else {
            panic!("a path")
        };
        assert_eq!(commands[0], PathCommand::MoveTo { x: 10.0, y: 5.0 });
        assert_eq!(stroke.as_ref().unwrap().color, 0xFF00_00FF);
        for broken in [
            "",
            "<svg>",
            "<svg/>",
            "<g></g>",
            "<svg viewBox=\"0 0 0 0\"/>",
            "<svg <",
        ] {
            assert!(read(broken, 0xFFFF_FFFF).is_none(), "{broken}");
        }
    }

    #[test]
    fn attributes_are_inherited() {
        let items = draw(
            "<g fill=\"none\" stroke=\"#00f\" transform=\"translate(10 0) scale(2)\">\
             <rect width=\"5\" height=\"5\" style=\"stroke-width:3px;opacity:0.5\"/></g>",
        );
        let DiagramItem::Path {
            commands,
            fill,
            stroke,
        } = &items[0]
        else {
            panic!("a path")
        };
        assert_eq!(commands[2], PathCommand::LineTo { x: 20.0, y: 10.0 });
        assert_eq!(*fill, None);
        let stroke = stroke.as_ref().unwrap();
        assert_eq!((stroke.color, stroke.width), (0x0000_FF80, 6.0));
    }

    #[test]
    fn markers_are_drawn_at_the_ends() {
        let items = draw(
            "<defs><marker id=\"m\" viewBox=\"0 0 10 10\" refX=\"10\" refY=\"5\" markerWidth=\"10\" \
             markerHeight=\"10\" orient=\"auto-start-reverse\"><path d=\"M0 0L10 5L0 10z\" fill=\"#333\"/>\
             </marker></defs><line x1=\"20\" y1=\"20\" x2=\"60\" y2=\"20\" stroke=\"#333\" stroke-width=\"1\" \
             marker-start=\"url(#m)\" marker-end=\"url(#m)\"/>",
        );
        assert_eq!(items.len(), 3, "the line and two heads, not the definition");
        let tip = |item: &DiagramItem| match item {
            DiagramItem::Path { commands, .. } => commands[1],
            DiagramItem::Text(_) => panic!("a path"),
        };
        let PathCommand::LineTo { x, y } = tip(&items[1]) else {
            panic!()
        };
        assert!((x - 20.0).abs() < 1e-3 && (y - 20.0).abs() < 1e-3);
        let PathCommand::LineTo { x, .. } = tip(&items[2]) else {
            panic!()
        };
        assert!((x - 60.0).abs() < 1e-3);
    }

    #[test]
    fn text_lines_and_runs() {
        let items = draw(
            "<text x=\"5\" y=\"10\" text-anchor=\"middle\" font-size=\"12\" fill=\"#111\">a  <tspan \
             font-weight=\"bold\">b</tspan>\n<tspan x=\"5\" dy=\"18\">second &lt;line&gt;</tspan></text>",
        );
        let texts = texts(&items);
        assert_eq!(texts.len(), 2);
        assert_eq!(texts[0].text(), "a b");
        assert!(!texts[0].runs[0].bold && texts[0].runs[1].bold);
        assert_eq!(texts[0].anchor, TextAnchor::Middle);
        assert_eq!((texts[0].y, texts[1].y), (10.0, 28.0));
        assert_eq!(texts[1].text(), "second <line>");
        assert_eq!(texts[1].size, 12.0);
    }

    #[test]
    fn text_that_starts_with_a_positioned_line() {
        let items = draw("<text x=\"5\" y=\"10\"><tspan x=\"5\" dy=\"-9\">a</tspan><tspan x=\"5\" dy=\"18\">b</tspan></text>");
        let lines: Vec<(String, f32)> = texts(&items).iter().map(|t| (t.text(), t.y)).collect();
        assert_eq!(lines, [("a".to_owned(), 1.0), ("b".to_owned(), 19.0)]);
    }

    #[test]
    fn turned_text() {
        let items = draw("<text x=\"5\" y=\"10\" transform=\"rotate(-90 5 10)\">up</text>");
        let text = texts(&items)[0];
        assert!((text.x - 5.0).abs() < 1e-4 && (text.y - 10.0).abs() < 1e-4);
        assert!((text.angle + 90.0).abs() < 1e-3);
    }

    #[test]
    fn clips_and_gradients() {
        let items = draw(
            "<defs><clipPath id=\"c\"><rect x=\"0\" y=\"0\" width=\"30\" height=\"9\"/></clipPath>\
             <linearGradient id=\"g\"><stop offset=\"0\" stop-color=\"#000\"/><stop offset=\"1\" \
             stop-color=\"#fff\"/></linearGradient></defs>\
             <g clip-path=\"url(#c)\"><text x=\"10\" y=\"5\">long</text></g>\
             <path d=\"M0 0L9 9\" fill=\"none\" stroke=\"url(#g)\"/>",
        );
        assert_eq!(texts(&items)[0].max_width, Some(20.0));
        let DiagramItem::Path {
            stroke: Some(stroke),
            ..
        } = &items[1]
        else {
            panic!("a stroked path")
        };
        assert_eq!(stroke.color, 0x8080_80FF);
    }

    #[test]
    fn unknown_paints_keep_the_inherited_one() {
        let items =
            draw("<g fill=\"#123456\"><rect width=\"1\" height=\"1\" fill=\"var(--x)\"/></g>");
        let DiagramItem::Path { fill, .. } = &items[0] else {
            panic!("a path")
        };
        assert_eq!(*fill, Some(0x1234_56FF));
    }

    #[test]
    fn entities() {
        assert_eq!(unescape("&#65;&#x4e2d;&apos;&nope;&"), "A中'&nope;&");
    }
}
