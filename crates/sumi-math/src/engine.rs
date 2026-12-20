//! The layout itself, with RaTeX.

use ratex_layout::{to_display_list, validate_layout, LayoutOptions};
use ratex_types::color::Color;
use ratex_types::display_item::DisplayItem;
use ratex_types::math_style::MathStyle;
use ratex_types::path_command::PathCommand as RaPath;

use crate::{MathError, MathFont, MathItem, MathLayout, PathCommand};

/// The color that the layout is asked to use for the surrounding text, so
/// that items in it can be told from items with an explicit color. Fully
/// transparent magenta: no formula asks for it.
const TEXT_COLOR: Color = Color {
    r: 1.0,
    g: 0.0,
    b: 1.0,
    a: 0.0,
};

pub(crate) fn layout(latex: &str, display: bool) -> Result<MathLayout, MathError> {
    let nodes = ratex_parser::parse(latex).map_err(|e| MathError {
        message: e.to_string(),
    })?;
    let style = if display {
        MathStyle::Display
    } else {
        MathStyle::Text
    };
    let options = LayoutOptions::default()
        .with_style(style)
        .with_color(TEXT_COLOR);
    let layout_box = ratex_layout::layout(&nodes, &options);
    validate_layout(&layout_box).map_err(|message| MathError { message })?;
    let list = to_display_list(&layout_box);
    Ok(MathLayout {
        width: finite(list.width),
        height: finite(list.height),
        depth: finite(list.depth),
        items: list.items.into_iter().map(item).collect(),
    })
}

fn finite(v: f64) -> f32 {
    if v.is_finite() {
        v as f32
    } else {
        0.0
    }
}

fn color(c: Color) -> Option<u32> {
    if c == TEXT_COLOR {
        return None;
    }
    let byte = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u32;
    Some(byte(c.r) << 24 | byte(c.g) << 16 | byte(c.b) << 8 | byte(c.a))
}

fn item(item: DisplayItem) -> MathItem {
    match item {
        DisplayItem::GlyphPath {
            x,
            y,
            scale,
            font,
            char_code,
            color: c,
        } => MathItem::Glyph {
            x: finite(x),
            y: finite(y),
            size: finite(scale),
            font: MathFont::from_name(&font),
            char: char_code,
            color: color(c),
        },
        DisplayItem::Line {
            x,
            y,
            width,
            thickness,
            color: c,
            dashed,
        } => MathItem::Line {
            x: finite(x),
            y: finite(y),
            width: finite(width),
            thickness: finite(thickness),
            dashed,
            color: color(c),
        },
        DisplayItem::Rect {
            x,
            y,
            width,
            height,
            color: c,
        } => MathItem::Rect {
            x: finite(x),
            y: finite(y),
            width: finite(width),
            height: finite(height),
            color: color(c),
        },
        DisplayItem::Path {
            x,
            y,
            commands,
            fill,
            color: c,
        } => MathItem::Path {
            x: finite(x),
            y: finite(y),
            fill,
            commands: commands.into_iter().map(path_command).collect(),
            color: color(c),
        },
    }
}

fn path_command(c: RaPath) -> PathCommand {
    match c {
        RaPath::MoveTo { x, y } => PathCommand::MoveTo {
            x: finite(x),
            y: finite(y),
        },
        RaPath::LineTo { x, y } => PathCommand::LineTo {
            x: finite(x),
            y: finite(y),
        },
        RaPath::CubicTo {
            x1,
            y1,
            x2,
            y2,
            x,
            y,
        } => PathCommand::CubicTo {
            x1: finite(x1),
            y1: finite(y1),
            x2: finite(x2),
            y2: finite(y2),
            x: finite(x),
            y: finite(y),
        },
        RaPath::QuadTo { x1, y1, x, y } => PathCommand::QuadTo {
            x1: finite(x1),
            y1: finite(y1),
            x: finite(x),
            y: finite(y),
        },
        RaPath::Close => PathCommand::Close,
    }
}
