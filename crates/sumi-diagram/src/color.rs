//! Colors as `0xRRGGBBAA`: reading CSS colors, mixing, and contrast.

/// Red, green, blue and alpha, each from 0 to 1.
pub(crate) type Rgba = [f32; 4];

pub(crate) fn unpack(color: u32) -> Rgba {
    [24, 16, 8, 0].map(|shift| ((color >> shift) & 0xFF) as f32 / 255.0)
}

pub(crate) fn pack(color: Rgba) -> u32 {
    color.iter().fold(0, |packed, c| {
        (packed << 8) | (c.clamp(0.0, 1.0) * 255.0).round() as u32
    })
}

/// `top` drawn over the opaque color `bottom`.
#[cfg(feature = "layout")]
pub(crate) fn over(top: u32, bottom: u32) -> u32 {
    let (t, b) = (unpack(top), unpack(bottom));
    let a = t[3];
    pack([
        t[0] * a + b[0] * (1.0 - a),
        t[1] * a + b[1] * (1.0 - a),
        t[2] * a + b[2] * (1.0 - a),
        1.0,
    ])
}

/// `amount` (0 to 1) of `a` mixed into `b`; both opaque.
#[cfg(feature = "layout")]
pub(crate) fn mix(a: u32, b: u32, amount: f32) -> u32 {
    let mut a = unpack(a);
    a[3] = amount;
    over(pack(a), b)
}

/// `color` with its alpha multiplied by `opacity`.
#[cfg(feature = "layout")]
pub(crate) fn fade(color: u32, opacity: f32) -> u32 {
    let mut c = unpack(color);
    c[3] *= opacity.clamp(0.0, 1.0);
    pack(c)
}

/// The relative luminance of WCAG, 0 for black to 1 for white.
#[cfg(feature = "layout")]
pub(crate) fn luminance(color: u32) -> f32 {
    let [r, g, b, _] = unpack(color).map(|c| {
        if c <= 0.040_45 {
            c / 12.92
        } else {
            ((c + 0.055) / 1.055).powf(2.4)
        }
    });
    0.2126 * r + 0.7152 * g + 0.0722 * b
}

/// Whether a color is black, white or a gray.
#[cfg(feature = "layout")]
pub(crate) fn is_gray(color: u32) -> bool {
    let [r, g, b, _] = unpack(color);
    r.max(g).max(b) - r.min(g).min(b) < 0.08
}

/// The contrast ratio of WCAG between two opaque colors, from 1 to 21.
#[cfg(feature = "layout")]
pub(crate) fn contrast(a: u32, b: u32) -> f32 {
    let (a, b) = (luminance(a), luminance(b));
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}

/// `#rrggbb` for an opaque color, and its alpha.
pub(crate) fn css(color: u32) -> (String, f32) {
    (
        format!("#{:06x}", color >> 8),
        (color & 0xFF) as f32 / 255.0,
    )
}

/// Reads a CSS color: hexadecimal, `rgb()`, `hsl()` or a name. `None` for
/// `none`, `transparent` and anything else.
#[cfg(feature = "layout")]
pub(crate) fn parse(text: &str) -> Option<u32> {
    let text = text.trim();
    if let Some(hex) = text.strip_prefix('#') {
        return parse_hex(hex);
    }
    let lower = text.to_ascii_lowercase();
    if let Some((name, rest)) = lower.split_once('(') {
        let rest = rest.strip_suffix(')')?;
        let parts: Vec<&str> = rest
            .split([',', ' ', '/'])
            .filter(|p| !p.is_empty())
            .collect();
        let alpha = match parts.get(3) {
            Some(a) => number(a, 1.0)?,
            None => 1.0,
        };
        let (a, b, c) = (parts.first()?, parts.get(1)?, parts.get(2)?);
        return match name.trim() {
            "rgb" | "rgba" => Some(pack([
                number(a, 255.0)? / 255.0,
                number(b, 255.0)? / 255.0,
                number(c, 255.0)? / 255.0,
                alpha,
            ])),
            "hsl" | "hsla" => {
                let hue: f32 = a.trim_end_matches("deg").parse().ok()?;
                let [r, g, b] = hsl(hue, number(b, 1.0)?, number(c, 1.0)?);
                Some(pack([r, g, b, alpha]))
            }
            _ => None,
        };
    }
    NAMES
        .binary_search_by_key(&lower.as_str(), |(name, _)| name)
        .ok()
        .map(|i| (NAMES[i].1 << 8) | 0xFF)
}

/// A number, or a percentage of `whole`.
#[cfg(feature = "layout")]
fn number(text: &str, whole: f32) -> Option<f32> {
    let value = match text.strip_suffix('%') {
        Some(percent) => percent.parse::<f32>().ok()? / 100.0 * whole,
        None => text.parse().ok()?,
    };
    value.is_finite().then_some(value)
}

#[cfg(feature = "layout")]
fn parse_hex(hex: &str) -> Option<u32> {
    if !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let value = u32::from_str_radix(hex, 16).ok()?;
    // Doubles each digit of #rgb and #rgba.
    let double = |v: u32| {
        (0..4).fold(0, |out, i| {
            let digit = (v >> (12 - 4 * i)) & 0xF;
            (out << 8) | (digit * 0x11)
        })
    };
    match hex.len() {
        3 => Some(double((value << 4) | 0xF)),
        4 => Some(double(value)),
        6 => Some((value << 8) | 0xFF),
        8 => Some(value),
        _ => None,
    }
}

#[cfg(feature = "layout")]
fn hsl(hue: f32, saturation: f32, lightness: f32) -> [f32; 3] {
    let (s, l) = (saturation.clamp(0.0, 1.0), lightness.clamp(0.0, 1.0));
    let a = s * l.min(1.0 - l);
    [0.0, 8.0, 4.0].map(|n| {
        let k = (n + hue / 30.0).rem_euclid(12.0);
        l - a * (k - 3.0).min(9.0 - k).clamp(-1.0, 1.0)
    })
}

/// The named colors of CSS, sorted by name, as `0xRRGGBB`.
#[cfg(feature = "layout")]
#[rustfmt::skip]
const NAMES: &[(&str, u32)] = &[
    ("aliceblue", 0xF0F8FF), ("antiquewhite", 0xFAEBD7), ("aqua", 0x00FFFF),
    ("aquamarine", 0x7FFFD4), ("azure", 0xF0FFFF), ("beige", 0xF5F5DC),
    ("bisque", 0xFFE4C4), ("black", 0x000000), ("blanchedalmond", 0xFFEBCD),
    ("blue", 0x0000FF), ("blueviolet", 0x8A2BE2), ("brown", 0xA52A2A),
    ("burlywood", 0xDEB887), ("cadetblue", 0x5F9EA0), ("chartreuse", 0x7FFF00),
    ("chocolate", 0xD2691E), ("coral", 0xFF7F50), ("cornflowerblue", 0x6495ED),
    ("cornsilk", 0xFFF8DC), ("crimson", 0xDC143C), ("cyan", 0x00FFFF),
    ("darkblue", 0x00008B), ("darkcyan", 0x008B8B), ("darkgoldenrod", 0xB8860B),
    ("darkgray", 0xA9A9A9), ("darkgreen", 0x006400), ("darkgrey", 0xA9A9A9),
    ("darkkhaki", 0xBDB76B), ("darkmagenta", 0x8B008B), ("darkolivegreen", 0x556B2F),
    ("darkorange", 0xFF8C00), ("darkorchid", 0x9932CC), ("darkred", 0x8B0000),
    ("darksalmon", 0xE9967A), ("darkseagreen", 0x8FBC8F), ("darkslateblue", 0x483D8B),
    ("darkslategray", 0x2F4F4F), ("darkslategrey", 0x2F4F4F), ("darkturquoise", 0x00CED1),
    ("darkviolet", 0x9400D3), ("deeppink", 0xFF1493), ("deepskyblue", 0x00BFFF),
    ("dimgray", 0x696969), ("dimgrey", 0x696969), ("dodgerblue", 0x1E90FF),
    ("firebrick", 0xB22222), ("floralwhite", 0xFFFAF0), ("forestgreen", 0x228B22),
    ("fuchsia", 0xFF00FF), ("gainsboro", 0xDCDCDC), ("ghostwhite", 0xF8F8FF),
    ("gold", 0xFFD700), ("goldenrod", 0xDAA520), ("gray", 0x808080),
    ("green", 0x008000), ("greenyellow", 0xADFF2F), ("grey", 0x808080),
    ("honeydew", 0xF0FFF0), ("hotpink", 0xFF69B4), ("indianred", 0xCD5C5C),
    ("indigo", 0x4B0082), ("ivory", 0xFFFFF0), ("khaki", 0xF0E68C),
    ("lavender", 0xE6E6FA), ("lavenderblush", 0xFFF0F5), ("lawngreen", 0x7CFC00),
    ("lemonchiffon", 0xFFFACD), ("lightblue", 0xADD8E6), ("lightcoral", 0xF08080),
    ("lightcyan", 0xE0FFFF), ("lightgoldenrodyellow", 0xFAFAD2), ("lightgray", 0xD3D3D3),
    ("lightgreen", 0x90EE90), ("lightgrey", 0xD3D3D3), ("lightpink", 0xFFB6C1),
    ("lightsalmon", 0xFFA07A), ("lightseagreen", 0x20B2AA), ("lightskyblue", 0x87CEFA),
    ("lightslategray", 0x778899), ("lightslategrey", 0x778899), ("lightsteelblue", 0xB0C4DE),
    ("lightyellow", 0xFFFFE0), ("lime", 0x00FF00), ("limegreen", 0x32CD32),
    ("linen", 0xFAF0E6), ("magenta", 0xFF00FF), ("maroon", 0x800000),
    ("mediumaquamarine", 0x66CDAA), ("mediumblue", 0x0000CD), ("mediumorchid", 0xBA55D3),
    ("mediumpurple", 0x9370DB), ("mediumseagreen", 0x3CB371), ("mediumslateblue", 0x7B68EE),
    ("mediumspringgreen", 0x00FA9A), ("mediumturquoise", 0x48D1CC), ("mediumvioletred", 0xC71585),
    ("midnightblue", 0x191970), ("mintcream", 0xF5FFFA), ("mistyrose", 0xFFE4E1),
    ("moccasin", 0xFFE4B5), ("navajowhite", 0xFFDEAD), ("navy", 0x000080),
    ("oldlace", 0xFDF5E6), ("olive", 0x808000), ("olivedrab", 0x6B8E23),
    ("orange", 0xFFA500), ("orangered", 0xFF4500), ("orchid", 0xDA70D6),
    ("palegoldenrod", 0xEEE8AA), ("palegreen", 0x98FB98), ("paleturquoise", 0xAFEEEE),
    ("palevioletred", 0xDB7093), ("papayawhip", 0xFFEFD5), ("peachpuff", 0xFFDAB9),
    ("peru", 0xCD853F), ("pink", 0xFFC0CB), ("plum", 0xDDA0DD),
    ("powderblue", 0xB0E0E6), ("purple", 0x800080), ("rebeccapurple", 0x663399),
    ("red", 0xFF0000), ("rosybrown", 0xBC8F8F), ("royalblue", 0x4169E1),
    ("saddlebrown", 0x8B4513), ("salmon", 0xFA8072), ("sandybrown", 0xF4A460),
    ("seagreen", 0x2E8B57), ("seashell", 0xFFF5EE), ("sienna", 0xA0522D),
    ("silver", 0xC0C0C0), ("skyblue", 0x87CEEB), ("slateblue", 0x6A5ACD),
    ("slategray", 0x708090), ("slategrey", 0x708090), ("snow", 0xFFFAFA),
    ("springgreen", 0x00FF7F), ("steelblue", 0x4682B4), ("tan", 0xD2B48C),
    ("teal", 0x008080), ("thistle", 0xD8BFD8), ("tomato", 0xFF6347),
    ("turquoise", 0x40E0D0), ("violet", 0xEE82EE), ("wheat", 0xF5DEB3),
    ("white", 0xFFFFFF), ("whitesmoke", 0xF5F5F5), ("yellow", 0xFFFF00),
    ("yellowgreen", 0x9ACD32),
];

#[cfg(all(test, feature = "layout"))]
mod tests {
    use super::*;

    #[test]
    fn reads_css_colors() {
        for (text, color) in [
            ("#f9f", Some(0xFF99_FFFF)),
            ("#f9f8", Some(0xFF99_FF88)),
            ("#112233", Some(0x1122_33FF)),
            ("#11223344", Some(0x1122_3344)),
            ("rgb(200, 220, 255)", Some(0xC8DC_FFFF)),
            ("rgba(0,0,0,0.5)", Some(0x0000_0080)),
            ("rgb(100% 0% 0% / 50%)", Some(0xFF00_0080)),
            ("hsl(120, 100%, 25%)", Some(0x0080_00FF)),
            (" Purple ", Some(0x8000_80FF)),
            ("aliceblue", Some(0xF0F8_FFFF)),
            ("yellowgreen", Some(0x9ACD_32FF)),
            ("none", None),
            ("transparent", None),
            ("#ggg", None),
            ("#+12", None),
            ("url(#a)", None),
            ("rgb(1)", None),
            ("", None),
        ] {
            assert_eq!(parse(text), color, "{text}");
        }
    }

    #[test]
    fn names_are_sorted() {
        assert!(NAMES.windows(2).all(|w| w[0].0 < w[1].0));
    }

    #[test]
    fn mixes_and_compares() {
        assert_eq!(over(0x0000_0080, 0xFFFF_FFFF), 0x7F7F_7FFF);
        assert_eq!(mix(0x0000_00FF, 0xFFFF_FFFF, 1.0), 0x0000_00FF);
        assert_eq!(fade(0x1122_33FF, 0.5), 0x1122_3380);
        assert!((contrast(0x0000_00FF, 0xFFFF_FFFF) - 21.0).abs() < 0.01);
        assert_eq!(css(0x1122_33FF), ("#112233".to_owned(), 1.0));
    }
}
