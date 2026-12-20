//! # sumi-math
//!
//! Lays out a LaTeX formula, in the syntax of [KaTeX](https://katex.org),
//! as a flat list of drawing commands: glyphs of the KaTeX fonts, rules and
//! filled paths, with positions in em. Each platform draws the list with its
//! own graphics API (Core Graphics, Android `Canvas`), so formulas look the
//! same everywhere and need no WebView.
//!
//! The layout comes from [RaTeX](https://github.com/erweixin/RaTeX), a
//! KaTeX-compatible engine in pure Rust. The fonts are KaTeX's (SIL Open
//! Font License 1.1); the Apple and Android packages of Sumi ship them.
//!
//! ```
//! let layout = sumi_math::layout(r"\frac{a}{b}", false).unwrap();
//! assert!(layout.width > 0.0 && layout.height > 0.0);
//! assert!(sumi_math::layout(r"\frac{a}{", false).is_err());
//! ```

#![forbid(unsafe_code)]
#![warn(missing_docs)]

#[cfg(feature = "layout")]
mod engine;

/// A laid out formula.
///
/// Coordinates are in em, the font size of the surrounding text: multiply
/// by the font size in points or pixels to draw. The origin is the top left
/// corner of the formula and y grows downwards; the baseline is at
/// `y = height`.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct MathLayout {
    /// Width of the formula.
    pub width: f32,
    /// Height above the baseline.
    pub height: f32,
    /// Depth below the baseline.
    pub depth: f32,
    /// What to draw, in order.
    pub items: Vec<MathItem>,
}

/// One drawing command of a [`MathLayout`].
///
/// `color` is `None` for the color of the surrounding text, or an explicit
/// color from `\color` or `\textcolor` as `0xRRGGBBAA`.
#[derive(Clone, Debug, PartialEq)]
pub enum MathItem {
    /// A character of one of the KaTeX fonts, with its baseline origin at
    /// (`x`, `y`) and a font size of `size` em.
    Glyph {
        /// Left edge of the glyph's advance.
        x: f32,
        /// Baseline.
        y: f32,
        /// Font size in em.
        size: f32,
        /// The font.
        font: MathFont,
        /// The Unicode scalar value to draw.
        char: u32,
        /// Explicit color, if any.
        color: Option<u32>,
    },
    /// A horizontal rule, such as a fraction bar, centered on `y`.
    Line {
        /// Left end.
        x: f32,
        /// Vertical center.
        y: f32,
        /// Length.
        width: f32,
        /// Thickness.
        thickness: f32,
        /// Whether the rule is dashed (`\hdashline`).
        dashed: bool,
        /// Explicit color, if any.
        color: Option<u32>,
    },
    /// A filled rectangle, such as a vertical rule of an array or the
    /// background of `\colorbox`.
    Rect {
        /// Left edge.
        x: f32,
        /// Top edge.
        y: f32,
        /// Width.
        width: f32,
        /// Height.
        height: f32,
        /// Explicit color, if any.
        color: Option<u32>,
    },
    /// A path, such as a stretched radical sign or brace, with its commands
    /// relative to (`x`, `y`).
    ///
    /// When `fill` is set, fill each subpath (each `MoveTo` starts one) on
    /// its own with the nonzero rule. Otherwise stroke the path with a line
    /// of [`STROKE_WIDTH`] em and round caps and joins.
    Path {
        /// Origin of the commands.
        x: f32,
        /// Origin of the commands.
        y: f32,
        /// Whether to fill rather than stroke.
        fill: bool,
        /// The path.
        commands: Vec<PathCommand>,
        /// Explicit color, if any.
        color: Option<u32>,
    },
}

/// The width, in em, of the line that strokes an unfilled
/// [`MathItem::Path`].
pub const STROKE_WIDTH: f32 = 0.04;

/// A command of a [`MathItem::Path`], in em relative to the item's origin.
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

/// The fonts that formulas use: KaTeX's, plus a system font for
/// characters that KaTeX's fonts do not have, such as CJK text in `\text{}`.
///
/// The file of each KaTeX font is `KaTeX_<name>.ttf`, see [`MathFont::name`].
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(u8)]
#[allow(missing_docs)]
pub enum MathFont {
    AmsRegular = 0,
    CaligraphicRegular = 1,
    FrakturRegular = 2,
    FrakturBold = 3,
    MainBold = 4,
    MainBoldItalic = 5,
    MainItalic = 6,
    MainRegular = 7,
    MathBoldItalic = 8,
    MathItalic = 9,
    SansSerifBold = 10,
    SansSerifItalic = 11,
    SansSerifRegular = 12,
    ScriptRegular = 13,
    Size1Regular = 14,
    Size2Regular = 15,
    Size3Regular = 16,
    Size4Regular = 17,
    TypewriterRegular = 18,
    /// The platform's text font, for characters the KaTeX fonts lack. The
    /// layout gives such a character an advance of 1 em.
    System = 255,
}

impl MathFont {
    /// Every KaTeX font, in the order of their numbers.
    pub const KATEX: [MathFont; 19] = [
        MathFont::AmsRegular,
        MathFont::CaligraphicRegular,
        MathFont::FrakturRegular,
        MathFont::FrakturBold,
        MathFont::MainBold,
        MathFont::MainBoldItalic,
        MathFont::MainItalic,
        MathFont::MainRegular,
        MathFont::MathBoldItalic,
        MathFont::MathItalic,
        MathFont::SansSerifBold,
        MathFont::SansSerifItalic,
        MathFont::SansSerifRegular,
        MathFont::ScriptRegular,
        MathFont::Size1Regular,
        MathFont::Size2Regular,
        MathFont::Size3Regular,
        MathFont::Size4Regular,
        MathFont::TypewriterRegular,
    ];

    /// The font's number, as the bindings encode it.
    pub fn code(self) -> u8 {
        self as u8
    }

    /// The KaTeX name of the font, such as `Main-Regular`; its file is
    /// `KaTeX_Main-Regular.ttf`. `None` for [`MathFont::System`].
    pub fn name(self) -> Option<&'static str> {
        Some(match self {
            MathFont::AmsRegular => "AMS-Regular",
            MathFont::CaligraphicRegular => "Caligraphic-Regular",
            MathFont::FrakturRegular => "Fraktur-Regular",
            MathFont::FrakturBold => "Fraktur-Bold",
            MathFont::MainBold => "Main-Bold",
            MathFont::MainBoldItalic => "Main-BoldItalic",
            MathFont::MainItalic => "Main-Italic",
            MathFont::MainRegular => "Main-Regular",
            MathFont::MathBoldItalic => "Math-BoldItalic",
            MathFont::MathItalic => "Math-Italic",
            MathFont::SansSerifBold => "SansSerif-Bold",
            MathFont::SansSerifItalic => "SansSerif-Italic",
            MathFont::SansSerifRegular => "SansSerif-Regular",
            MathFont::ScriptRegular => "Script-Regular",
            MathFont::Size1Regular => "Size1-Regular",
            MathFont::Size2Regular => "Size2-Regular",
            MathFont::Size3Regular => "Size3-Regular",
            MathFont::Size4Regular => "Size4-Regular",
            MathFont::TypewriterRegular => "Typewriter-Regular",
            MathFont::System => return None,
        })
    }

    /// The font with the KaTeX name `name`, or [`MathFont::System`].
    pub fn from_name(name: &str) -> MathFont {
        MathFont::KATEX
            .into_iter()
            .find(|f| f.name() == Some(name))
            .unwrap_or(MathFont::System)
    }
}

/// Why a formula could not be laid out.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MathError {
    /// A description in English, such as
    /// `ParseError at position 9: Unexpected end of input`.
    pub message: String,
}

impl std::fmt::Display for MathError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for MathError {}

/// Inputs longer than this many bytes are refused rather than laid out.
pub const MAX_SOURCE_LEN: usize = 64 * 1024;

/// Lays out `latex`, a formula without its dollar signs, in display style
/// (as for `$$...$$`: large operators with limits above and below) or in
/// text style (as for `$...$` within a line).
///
/// Without the `layout` feature, this always returns an error.
pub fn layout(latex: &str, display: bool) -> Result<MathLayout, MathError> {
    if latex.len() > MAX_SOURCE_LEN {
        return Err(MathError {
            message: format!("formula longer than {MAX_SOURCE_LEN} bytes"),
        });
    }
    #[cfg(feature = "layout")]
    {
        // The engine is young; a panic in it must not take the app down.
        std::panic::catch_unwind(|| engine::layout(latex, display)).unwrap_or_else(|_| {
            Err(MathError {
                message: "internal error in the math layout".to_owned(),
            })
        })
    }
    #[cfg(not(feature = "layout"))]
    {
        let _ = display;
        Err(MathError {
            message: "sumi-math was built without the `layout` feature".to_owned(),
        })
    }
}

#[cfg(all(test, feature = "layout"))]
mod tests {
    use super::*;

    fn glyphs(layout: &MathLayout) -> Vec<(MathFont, char)> {
        layout
            .items
            .iter()
            .filter_map(|i| match i {
                MathItem::Glyph { font, char, .. } => Some((*font, char::from_u32(*char)?)),
                _ => None,
            })
            .collect()
    }

    #[test]
    fn superscript() {
        let l = layout("x^2", false).unwrap();
        assert_eq!(
            glyphs(&l),
            vec![(MathFont::MathItalic, 'x'), (MathFont::MainRegular, '2')]
        );
        let MathItem::Glyph { y, size, .. } = l.items[1] else {
            panic!("glyph")
        };
        assert!(size < 1.0, "the exponent is smaller");
        assert!(y < l.height, "the exponent is raised above the baseline");
        assert!(l.width > 0.9 && l.width < 1.1);
    }

    #[test]
    fn fraction_has_a_bar_and_depth() {
        let l = layout(r"\frac{a}{b}", false).unwrap();
        assert!(l.items.iter().any(|i| matches!(i, MathItem::Line { .. })));
        assert!(l.depth > 0.0);
    }

    #[test]
    fn display_style_makes_large_operators() {
        let text = layout(r"\sum_{i=1}^n i", false).unwrap();
        let display = layout(r"\sum_{i=1}^n i", true).unwrap();
        assert!(display.height > text.height);
        assert!(glyphs(&display).contains(&(MathFont::Size2Regular, '∑')));
    }

    #[test]
    fn radicals_and_matrices() {
        let l = layout(
            r"\sqrt{\frac{1}{2}} + \begin{pmatrix}a&b\\c&d\end{pmatrix}",
            true,
        )
        .unwrap();
        assert!(l.items.len() > 6);
        assert!(l.height > 1.0 && l.depth > 0.5);
    }

    #[test]
    fn colors() {
        let l = layout(r"x \color{red}{y}", false).unwrap();
        let colors: Vec<Option<u32>> = l
            .items
            .iter()
            .map(|i| match i {
                MathItem::Glyph { color, .. } => *color,
                _ => None,
            })
            .collect();
        assert_eq!(colors, vec![None, Some(0xFF00_00FF)]);
    }

    #[test]
    fn text_outside_the_katex_fonts_uses_the_system_font() {
        let l = layout(r"\text{速度}", false).unwrap();
        assert_eq!(glyphs(&l)[0], (MathFont::System, '速'));
    }

    #[test]
    fn errors() {
        assert!(layout(r"\frac{1}{", false).is_err());
        assert!(layout(r"\begin{matrix} a", false).is_err());
        let long = "x+".repeat(MAX_SOURCE_LEN);
        assert!(layout(&long, false).is_err());
    }

    #[test]
    fn every_katex_font_has_a_name() {
        for (n, font) in MathFont::KATEX.into_iter().enumerate() {
            assert_eq!(font.code() as usize, n);
            assert_eq!(MathFont::from_name(font.name().unwrap()), font);
        }
        assert_eq!(MathFont::System.name(), None);
    }

    #[test]
    fn the_empty_formula() {
        let l = layout("", false).unwrap();
        assert!(l.items.is_empty());
    }
}
