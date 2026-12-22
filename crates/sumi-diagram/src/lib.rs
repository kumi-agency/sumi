//! # sumi-diagram
//!
//! Lays out a [Mermaid](https://mermaid.js.org) diagram as a flat list of
//! drawing commands: filled and stroked paths, and lines of text. Each
//! platform draws the list with its own graphics API (Core Graphics, Android
//! `Canvas`) and its own fonts, so diagrams need no WebView, no JavaScript
//! and no network.
//!
//! The layout comes from [mermaid-svg](https://github.com/xmiksay/mermaid),
//! which knows 23 diagram types. This crate gives it the colors of the
//! document's theme ([`Palette`]), reads its output and makes sure that text
//! can be read on whatever it is drawn over.
//!
//! ```
//! use sumi_diagram::{layout, Palette};
//!
//! let diagram = layout("flowchart LR\n A[Start] --> B[End]", &Palette::LIGHT).unwrap();
//! assert_eq!(diagram.kind, "Flowchart");
//! assert!(diagram.width > diagram.height);
//! assert!(diagram.label.contains("Start"));
//! assert!(layout("not a diagram", &Palette::LIGHT).is_err());
//! ```

#![forbid(unsafe_code)]
#![warn(missing_docs)]

#[cfg(feature = "layout")]
mod color;
#[cfg(feature = "layout")]
mod engine;
#[cfg(feature = "layout")]
mod geometry;
#[cfg(feature = "layout")]
mod svg;
#[cfg(feature = "layout")]
mod svg_out;

#[cfg(feature = "layout")]
pub use svg_out::to_svg;

/// Without the `layout` feature there is no layout to write, and this keeps
/// the code that would write it out of the build.
#[cfg(not(feature = "layout"))]
pub fn to_svg(_layout: &DiagramLayout) -> String {
    String::new()
}

/// A laid out diagram.
///
/// Coordinates are in points at a label size of [`BASE_FONT_SIZE`]; scale
/// them all to draw at another size. The origin is the top left corner and y
/// grows downwards.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct DiagramLayout {
    /// What kind of diagram it is, in English, such as `Flowchart`.
    pub kind: String,
    /// A description for screen readers, in the diagram's own words: its
    /// kind, its title and description when it has them, and its labels.
    pub label: String,
    /// Width.
    pub width: f32,
    /// Height.
    pub height: f32,
    /// The color to fill behind the diagram, as `0xRRGGBBAA`: the palette's
    /// background, or that of a theme the diagram names itself.
    pub background: u32,
    /// What to draw, in order.
    pub items: Vec<DiagramItem>,
}

/// The font size, in points, of a [`DiagramLayout`]'s ordinary labels.
pub const BASE_FONT_SIZE: f32 = 14.0;

/// One drawing command of a [`DiagramLayout`]. Colors are `0xRRGGBBAA`.
#[derive(Clone, Debug, PartialEq)]
pub enum DiagramItem {
    /// A path, filled with the nonzero rule, then stroked.
    Path {
        /// The path; it starts with a `MoveTo`.
        commands: Vec<PathCommand>,
        /// The fill color, if it is filled.
        fill: Option<u32>,
        /// The stroke, if it is stroked.
        stroke: Option<Stroke>,
    },
    /// One line of text.
    Text(DiagramText),
}

/// One line of text of a diagram.
#[derive(Clone, Debug, PartialEq)]
pub struct DiagramText {
    /// Where the line is anchored, see [`anchor`](Self::anchor).
    pub x: f32,
    /// The baseline.
    pub y: f32,
    /// Font size.
    pub size: f32,
    /// Which part of the line is at `x`.
    pub anchor: TextAnchor,
    /// Clockwise rotation around (`x`, `y`), in degrees.
    pub angle: f32,
    /// The text color.
    pub color: u32,
    /// The width the line has to fit in, such as that of the box around it.
    /// Fonts differ between platforms: a line that comes out wider is drawn
    /// smaller.
    pub max_width: Option<f32>,
    /// The text, in runs of one style each.
    pub runs: Vec<TextRun>,
}

impl DiagramText {
    /// The text of all runs.
    pub fn text(&self) -> String {
        self.runs.iter().map(|r| r.text.as_str()).collect()
    }
}

/// A part of a line of text in one style.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct TextRun {
    /// The text.
    pub text: String,
    /// Bold.
    pub bold: bool,
    /// Italic.
    pub italic: bool,
    /// Underlined.
    pub underline: bool,
}

/// Which part of a line of text is at its x coordinate.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum TextAnchor {
    /// The left end.
    #[default]
    Start,
    /// The middle.
    Middle,
    /// The right end.
    End,
}

/// How a path is stroked.
#[derive(Clone, Debug, PartialEq)]
pub struct Stroke {
    /// The color.
    pub color: u32,
    /// The line width.
    pub width: f32,
    /// The lengths of dashes and gaps in turn; empty for a solid line.
    pub dash: Vec<f32>,
    /// Whether ends and corners are round, rather than butt and miter.
    pub round: bool,
}

/// A command of a [`DiagramItem::Path`].
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum PathCommand {
    /// Starts a subpath.
    MoveTo {
        /// x
        x: f32,
        /// y
        y: f32,
    },
    /// A straight line.
    LineTo {
        /// x
        x: f32,
        /// y
        y: f32,
    },
    /// A cubic Bézier curve.
    CubicTo {
        /// First control point.
        x1: f32,
        /// First control point.
        y1: f32,
        /// Second control point.
        x2: f32,
        /// Second control point.
        y2: f32,
        /// End point.
        x: f32,
        /// End point.
        y: f32,
    },
    /// A quadratic Bézier curve.
    QuadTo {
        /// Control point.
        x1: f32,
        /// Control point.
        y1: f32,
        /// End point.
        x: f32,
        /// End point.
        y: f32,
    },
    /// Closes the subpath.
    Close,
}

/// The colors a diagram is drawn in, from the theme of the document around
/// it, as `0xRRGGBBAA`. Everything else, such as the fill of a node, is
/// mixed from these.
///
/// Whether the diagram gets a light or a dark look follows from `text`:
/// light text means a dark one.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Palette {
    /// The color of text.
    pub text: u32,
    /// The color of less important text.
    pub secondary_text: u32,
    /// The color behind the diagram. When it is translucent, it is taken to
    /// be over a white page, or over a nearly black one with light text.
    pub background: u32,
    /// The color of borders and other highlights, such as that of links.
    pub accent: u32,
    /// The color of thin lines, such as rules. When it stands out strongly,
    /// as in a high contrast theme, the lines of the diagram do too.
    pub line: u32,
}

impl Palette {
    /// Dark text on white.
    pub const LIGHT: Palette = Palette {
        text: 0x1C1B_1FFF,
        secondary_text: 0x5F63_68FF,
        background: 0xFFFF_FFFF,
        accent: 0x1A66_D2FF,
        line: 0x0000_001F,
    };

    /// Light text on nearly black.
    pub const DARK: Palette = Palette {
        text: 0xE6E1_E5FF,
        secondary_text: 0xA8A8_ADFF,
        background: 0x1C1C_1EFF,
        accent: 0x8AB4_F8FF,
        line: 0xFFFF_FF29,
    };
}

impl Default for Palette {
    fn default() -> Self {
        Palette::LIGHT
    }
}

/// Why a diagram could not be laid out: a mistake in its source, or a kind
/// of diagram that is not supported. Show its source instead.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DiagramError {
    /// A description in English.
    pub message: String,
}

impl DiagramError {
    fn new(message: impl Into<String>) -> Self {
        DiagramError {
            message: message.into(),
        }
    }
}

impl std::fmt::Display for DiagramError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for DiagramError {}

/// Sources longer than this many bytes are refused rather than laid out.
pub const MAX_SOURCE_LEN: usize = 32 * 1024;

/// Whether this build can lay out diagrams: it has the `layout` feature.
pub const AVAILABLE: bool = cfg!(feature = "layout");

/// Lays out `source`, a Mermaid diagram without its code fence, in the
/// colors of `palette`.
///
/// Without the `layout` feature, this always returns an error.
pub fn layout(source: &str, palette: &Palette) -> Result<DiagramLayout, DiagramError> {
    if source.len() > MAX_SOURCE_LEN {
        return Err(DiagramError::new(format!(
            "diagram longer than {MAX_SOURCE_LEN} bytes"
        )));
    }
    #[cfg(feature = "layout")]
    {
        // The engine recurses into nested diagrams, and callers may be on a
        // thread with a small stack; a panic in it must not take the app
        // down either.
        std::thread::scope(|scope| {
            std::thread::Builder::new()
                .name("sumi-diagram".to_owned())
                .stack_size(STACK_SIZE)
                .spawn_scoped(scope, || engine::layout(source, palette))
                .map_err(|e| DiagramError::new(format!("no thread for the layout: {e}")))?
                .join()
                .unwrap_or_else(|_| Err(DiagramError::new("internal error in the diagram layout")))
        })
    }
    #[cfg(not(feature = "layout"))]
    {
        let _ = palette;
        Err(DiagramError::new(
            "sumi-diagram was built without the `layout` feature",
        ))
    }
}

/// The stack of the thread that a diagram is laid out on.
#[cfg(feature = "layout")]
const STACK_SIZE: usize = 16 * 1024 * 1024;

#[cfg(all(test, feature = "layout"))]
mod tests;
