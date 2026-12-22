//! Paths: building them from shapes and SVG path data, moving them, and
//! finding out what is inside one.

use crate::PathCommand;
use std::f32::consts::{FRAC_PI_2, PI, TAU};

/// How far the control points of a quarter circle are from its ends, for a
/// radius of 1.
const KAPPA: f32 = 0.552_284_8;

/// An affine map: `x' = a x + c y + e`, `y' = b x + d y + f`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Transform {
    pub a: f32,
    pub b: f32,
    pub c: f32,
    pub d: f32,
    pub e: f32,
    pub f: f32,
}

impl Transform {
    pub const IDENTITY: Transform = Transform {
        a: 1.0,
        b: 0.0,
        c: 0.0,
        d: 1.0,
        e: 0.0,
        f: 0.0,
    };

    pub fn translate(e: f32, f: f32) -> Self {
        Transform {
            e,
            f,
            ..Self::IDENTITY
        }
    }

    pub fn scale(a: f32, d: f32) -> Self {
        Transform {
            a,
            d,
            ..Self::IDENTITY
        }
    }

    /// A clockwise rotation (y points down) by `angle` radians.
    pub fn rotate(angle: f32) -> Self {
        let (sin, cos) = angle.sin_cos();
        Transform {
            a: cos,
            b: sin,
            c: -sin,
            d: cos,
            ..Self::IDENTITY
        }
    }

    /// `inner` first, then `self`.
    pub fn then(self, inner: Transform) -> Self {
        let (e, f) = self.apply(inner.e, inner.f);
        Transform {
            a: self.a * inner.a + self.c * inner.b,
            b: self.b * inner.a + self.d * inner.b,
            c: self.a * inner.c + self.c * inner.d,
            d: self.b * inner.c + self.d * inner.d,
            e,
            f,
        }
    }

    pub fn apply(self, x: f32, y: f32) -> (f32, f32) {
        (
            self.a * x + self.c * y + self.e,
            self.b * x + self.d * y + self.f,
        )
    }

    /// How much lengths grow.
    pub fn factor(self) -> f32 {
        (self.a * self.d - self.b * self.c).abs().sqrt()
    }

    /// The rotation, clockwise in degrees.
    pub fn angle(self) -> f32 {
        self.b.atan2(self.a).to_degrees()
    }

    pub fn map(self, commands: &mut [PathCommand]) {
        for command in commands {
            *command = match *command {
                PathCommand::MoveTo { x, y } => {
                    let (x, y) = self.apply(x, y);
                    PathCommand::MoveTo { x, y }
                }
                PathCommand::LineTo { x, y } => {
                    let (x, y) = self.apply(x, y);
                    PathCommand::LineTo { x, y }
                }
                PathCommand::CubicTo {
                    x1,
                    y1,
                    x2,
                    y2,
                    x,
                    y,
                } => {
                    let (x1, y1) = self.apply(x1, y1);
                    let (x2, y2) = self.apply(x2, y2);
                    let (x, y) = self.apply(x, y);
                    PathCommand::CubicTo {
                        x1,
                        y1,
                        x2,
                        y2,
                        x,
                        y,
                    }
                }
                PathCommand::QuadTo { x1, y1, x, y } => {
                    let (x1, y1) = self.apply(x1, y1);
                    let (x, y) = self.apply(x, y);
                    PathCommand::QuadTo { x1, y1, x, y }
                }
                PathCommand::Close => PathCommand::Close,
            };
        }
    }
}

/// A rectangle with corners rounded by `rx` and `ry`.
pub(crate) fn rect(x: f32, y: f32, w: f32, h: f32, rx: f32, ry: f32) -> Vec<PathCommand> {
    let (rx, ry) = (rx.clamp(0.0, w / 2.0), ry.clamp(0.0, h / 2.0));
    let (right, bottom) = (x + w, y + h);
    if rx <= 0.0 || ry <= 0.0 {
        return vec![
            PathCommand::MoveTo { x, y },
            PathCommand::LineTo { x: right, y },
            PathCommand::LineTo {
                x: right,
                y: bottom,
            },
            PathCommand::LineTo { x, y: bottom },
            PathCommand::Close,
        ];
    }
    let (kx, ky) = (rx * (1.0 - KAPPA), ry * (1.0 - KAPPA));
    let corner = |x1, y1, x2, y2, x, y| PathCommand::CubicTo {
        x1,
        y1,
        x2,
        y2,
        x,
        y,
    };
    vec![
        PathCommand::MoveTo { x: x + rx, y },
        PathCommand::LineTo { x: right - rx, y },
        corner(right - kx, y, right, y + ky, right, y + ry),
        PathCommand::LineTo {
            x: right,
            y: bottom - ry,
        },
        corner(right, bottom - ky, right - kx, bottom, right - rx, bottom),
        PathCommand::LineTo {
            x: x + rx,
            y: bottom,
        },
        corner(x + kx, bottom, x, bottom - ky, x, bottom - ry),
        PathCommand::LineTo { x, y: y + ry },
        corner(x, y + ky, x + kx, y, x + rx, y),
        PathCommand::Close,
    ]
}

/// An ellipse around (`cx`, `cy`).
pub(crate) fn ellipse(cx: f32, cy: f32, rx: f32, ry: f32) -> Vec<PathCommand> {
    rect(cx - rx, cy - ry, 2.0 * rx, 2.0 * ry, rx, ry)
}

/// Straight lines through `points`.
pub(crate) fn polyline(points: &[(f32, f32)], close: bool) -> Vec<PathCommand> {
    let mut commands: Vec<PathCommand> = points
        .iter()
        .enumerate()
        .map(|(i, &(x, y))| {
            if i == 0 {
                PathCommand::MoveTo { x, y }
            } else {
                PathCommand::LineTo { x, y }
            }
        })
        .collect();
    if close && !commands.is_empty() {
        commands.push(PathCommand::Close);
    }
    commands
}

/// The numbers in `text`, as SVG separates them.
pub(crate) fn numbers(text: &str) -> Vec<f32> {
    let mut scanner = Scanner { rest: text };
    std::iter::from_fn(|| scanner.number()).collect()
}

struct Scanner<'a> {
    rest: &'a str,
}

impl Scanner<'_> {
    fn skip_separators(&mut self) {
        self.rest = self
            .rest
            .trim_start_matches(|c: char| c == ',' || c.is_ascii_whitespace());
    }

    fn number(&mut self) -> Option<f32> {
        self.skip_separators();
        let bytes = self.rest.as_bytes();
        let mut end = 0;
        let mut dot = false;
        let mut exponent = false;
        while let Some(&b) = bytes.get(end) {
            match b {
                b'0'..=b'9' => {}
                b'+' | b'-' if end == 0 || matches!(bytes[end - 1], b'e' | b'E') => {}
                b'.' if !dot && !exponent => dot = true,
                b'e' | b'E' if !exponent && end > 0 => exponent = true,
                _ => break,
            }
            end += 1;
        }
        let value: f32 = self.rest[..end].parse().ok()?;
        self.rest = &self.rest[end..];
        value.is_finite().then_some(value)
    }

    /// Two numbers, from (`ox`, `oy`) on.
    fn point(&mut self, ox: f32, oy: f32) -> Option<(f32, f32)> {
        Some((self.number()? + ox, self.number()? + oy))
    }

    /// A flag of an arc, a single digit that needs no separator after it.
    fn flag(&mut self) -> Option<bool> {
        self.skip_separators();
        let flag = match self.rest.as_bytes().first()? {
            b'0' => false,
            b'1' => true,
            _ => return None,
        };
        self.rest = &self.rest[1..];
        Some(flag)
    }

    fn command(&mut self) -> Option<char> {
        self.skip_separators();
        let c = self.rest.chars().next()?;
        if !c.is_ascii_alphabetic() {
            return None;
        }
        self.rest = &self.rest[1..];
        Some(c)
    }
}

/// Reads the `d` attribute of an SVG path, up to the first mistake.
pub(crate) fn parse_path(d: &str) -> Vec<PathCommand> {
    let mut out = Vec::new();
    let mut scanner = Scanner { rest: d };
    let mut command = None;
    // The current point, where the subpath started, and the last control
    // point, for the smooth curves.
    let (mut px, mut py) = (0.0f32, 0.0f32);
    let (mut sx, mut sy) = (0.0f32, 0.0f32);
    let mut control: Option<(char, f32, f32)> = None;
    loop {
        if let Some(c) = scanner.command() {
            command = Some(c);
        } else if scanner.rest.is_empty() {
            break;
        }
        let Some(c) = command else { break };
        let relative = c.is_ascii_lowercase();
        let (ox, oy) = if relative { (px, py) } else { (0.0, 0.0) };
        let kind = c.to_ascii_uppercase();
        if out.is_empty() && kind != 'M' {
            break;
        }
        let next = (|| {
            Some(match kind {
                'M' => {
                    let (x, y) = scanner.point(ox, oy)?;
                    (sx, sy) = (x, y);
                    // More points after the first are lines.
                    command = Some(if relative { 'l' } else { 'L' });
                    out.push(PathCommand::MoveTo { x, y });
                    (x, y, None)
                }
                'L' => {
                    let (x, y) = scanner.point(ox, oy)?;
                    out.push(PathCommand::LineTo { x, y });
                    (x, y, None)
                }
                'H' | 'V' => {
                    let v = scanner.number()?;
                    let (x, y) = if kind == 'H' {
                        (v + ox, py)
                    } else {
                        (px, v + oy)
                    };
                    out.push(PathCommand::LineTo { x, y });
                    (x, y, None)
                }
                'C' | 'S' => {
                    let (x1, y1) = if kind == 'C' {
                        scanner.point(ox, oy)?
                    } else {
                        reflected(control, 'C', px, py)
                    };
                    let (x2, y2) = scanner.point(ox, oy)?;
                    let (x, y) = scanner.point(ox, oy)?;
                    out.push(PathCommand::CubicTo {
                        x1,
                        y1,
                        x2,
                        y2,
                        x,
                        y,
                    });
                    (x, y, Some(('C', x2, y2)))
                }
                'Q' | 'T' => {
                    let (x1, y1) = if kind == 'Q' {
                        scanner.point(ox, oy)?
                    } else {
                        reflected(control, 'Q', px, py)
                    };
                    let (x, y) = scanner.point(ox, oy)?;
                    out.push(PathCommand::QuadTo { x1, y1, x, y });
                    (x, y, Some(('Q', x1, y1)))
                }
                'A' => {
                    let (rx, ry) = (scanner.number()?, scanner.number()?);
                    let rotation = scanner.number()?;
                    let (large, sweep) = (scanner.flag()?, scanner.flag()?);
                    let (x, y) = scanner.point(ox, oy)?;
                    arc(&mut out, (px, py), (rx, ry), rotation, large, sweep, (x, y));
                    (x, y, None)
                }
                'Z' => {
                    out.push(PathCommand::Close);
                    command = None;
                    (sx, sy, None)
                }
                _ => return None,
            })
        })();
        let Some((x, y, c)) = next else { break };
        (px, py, control) = (x, y, c);
    }
    out
}

/// The control point of a smooth curve: the last one, mirrored.
fn reflected(control: Option<(char, f32, f32)>, kind: char, px: f32, py: f32) -> (f32, f32) {
    match control {
        Some((k, x, y)) if k == kind => (2.0 * px - x, 2.0 * py - y),
        _ => (px, py),
    }
}

/// Appends an elliptical arc as cubic curves, by the conversion from
/// endpoints to a center in the SVG specification (appendix B.2.4).
fn arc(
    out: &mut Vec<PathCommand>,
    (x0, y0): (f32, f32),
    (rx, ry): (f32, f32),
    rotation: f32,
    large: bool,
    sweep: bool,
    (x, y): (f32, f32),
) {
    let (mut rx, mut ry) = (rx.abs(), ry.abs());
    if rx < 1e-6 || ry < 1e-6 {
        out.push(PathCommand::LineTo { x, y });
        return;
    }
    if (x0 - x).abs() < 1e-6 && (y0 - y).abs() < 1e-6 {
        return;
    }
    let phi = rotation.to_radians();
    let (sin, cos) = phi.sin_cos();
    let (dx, dy) = ((x0 - x) / 2.0, (y0 - y) / 2.0);
    let (x1, y1) = (cos * dx + sin * dy, -sin * dx + cos * dy);
    let lambda = (x1 / rx).powi(2) + (y1 / ry).powi(2);
    if lambda > 1.0 {
        rx *= lambda.sqrt();
        ry *= lambda.sqrt();
    }
    let denominator = (rx * y1).powi(2) + (ry * x1).powi(2);
    let numerator = (rx * ry).powi(2) - denominator;
    let mut k = (numerator / denominator).max(0.0).sqrt();
    if large == sweep {
        k = -k;
    }
    let (cx1, cy1) = (k * rx * y1 / ry, -k * ry * x1 / rx);
    let center = Transform::translate((x0 + x) / 2.0, (y0 + y) / 2.0)
        .then(Transform::rotate(phi))
        .then(Transform::translate(cx1, cy1))
        .then(Transform::scale(rx, ry));
    let start = ((y1 - cy1) / ry).atan2((x1 - cx1) / rx);
    let end = ((-y1 - cy1) / ry).atan2((-x1 - cx1) / rx);
    let mut delta = end - start;
    if sweep && delta < 0.0 {
        delta += TAU;
    } else if !sweep && delta > 0.0 {
        delta -= TAU;
    }
    let pieces = (delta.abs() / FRAC_PI_2 - 1e-4).ceil().max(1.0);
    let step = delta / pieces;
    let k = 4.0 / 3.0 * (step / 4.0).tan();
    for i in 0..pieces as usize {
        let from = start + step * i as f32;
        let to = from + step;
        let ((s0, c0), (s1, c1)) = (from.sin_cos(), to.sin_cos());
        let (x1, y1) = center.apply(c0 - k * s0, s0 + k * c0);
        let (x2, y2) = center.apply(c1 + k * s1, s1 - k * c1);
        let (ex, ey) = if i + 1 == pieces as usize {
            (x, y)
        } else {
            center.apply(c1, s1)
        };
        out.push(PathCommand::CubicTo {
            x1,
            y1,
            x2,
            y2,
            x: ex,
            y: ey,
        });
    }
}

/// The ends of a path and the directions it runs in there, in radians.
pub(crate) struct Ends {
    pub start: (f32, f32),
    pub start_angle: f32,
    pub end: (f32, f32),
    pub end_angle: f32,
}

/// The ends of `commands`, if it goes anywhere.
pub(crate) fn ends(commands: &[PathCommand]) -> Option<Ends> {
    // Every point that shapes the path, in order: the directions at its
    // ends are those between the first and last two that differ.
    let mut points: Vec<(f32, f32)> = Vec::with_capacity(commands.len() * 3);
    for command in commands {
        match *command {
            PathCommand::MoveTo { x, y } | PathCommand::LineTo { x, y } => points.push((x, y)),
            PathCommand::CubicTo {
                x1,
                y1,
                x2,
                y2,
                x,
                y,
            } => points.extend([(x1, y1), (x2, y2), (x, y)]),
            PathCommand::QuadTo { x1, y1, x, y } => points.extend([(x1, y1), (x, y)]),
            PathCommand::Close => points.extend(points.first().copied()),
        }
    }
    let (&start, &end) = (points.first()?, points.last()?);
    let apart = |a: (f32, f32), b: (f32, f32)| (a.0 - b.0).hypot(a.1 - b.1) > 1e-3;
    let next = *points.iter().find(|&&p| apart(p, start))?;
    let previous = *points.iter().rev().find(|&&p| apart(p, end))?;
    Some(Ends {
        start,
        start_angle: (next.1 - start.1).atan2(next.0 - start.0),
        end,
        end_angle: (end.1 - previous.1).atan2(end.0 - previous.0),
    })
}

/// A box around something.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Bounds {
    pub left: f32,
    pub top: f32,
    pub right: f32,
    pub bottom: f32,
}

impl Bounds {
    pub fn contains(&self, x: f32, y: f32) -> bool {
        x >= self.left && x <= self.right && y >= self.top && y <= self.bottom
    }
}

/// The outline of a filled path, as polygons.
pub(crate) struct Outline {
    pub bounds: Bounds,
    polygons: Vec<Vec<(f32, f32)>>,
}

impl Outline {
    pub fn new(commands: &[PathCommand]) -> Option<Self> {
        const STEPS: usize = 8;
        let mut polygons: Vec<Vec<(f32, f32)>> = Vec::new();
        let mut at = (0.0f32, 0.0f32);
        for command in commands {
            match *command {
                PathCommand::MoveTo { x, y } => {
                    polygons.push(vec![(x, y)]);
                    at = (x, y);
                }
                PathCommand::LineTo { x, y } => {
                    polygons.last_mut()?.push((x, y));
                    at = (x, y);
                }
                PathCommand::CubicTo {
                    x1,
                    y1,
                    x2,
                    y2,
                    x,
                    y,
                } => {
                    let polygon = polygons.last_mut()?;
                    for i in 1..=STEPS {
                        let t = i as f32 / STEPS as f32;
                        let u = 1.0 - t;
                        let mix = |a: f32, b: f32, c: f32, d: f32| {
                            u * u * u * a
                                + 3.0 * u * u * t * b
                                + 3.0 * u * t * t * c
                                + t * t * t * d
                        };
                        polygon.push((mix(at.0, x1, x2, x), mix(at.1, y1, y2, y)));
                    }
                    at = (x, y);
                }
                PathCommand::QuadTo { x1, y1, x, y } => {
                    let polygon = polygons.last_mut()?;
                    for i in 1..=STEPS {
                        let t = i as f32 / STEPS as f32;
                        let u = 1.0 - t;
                        let mix = |a: f32, b: f32, c: f32| u * u * a + 2.0 * u * t * b + t * t * c;
                        polygon.push((mix(at.0, x1, x), mix(at.1, y1, y)));
                    }
                    at = (x, y);
                }
                PathCommand::Close => at = *polygons.last()?.first()?,
            }
        }
        let first = *polygons.first()?.first()?;
        let mut bounds = Bounds {
            left: first.0,
            top: first.1,
            right: first.0,
            bottom: first.1,
        };
        for &(x, y) in polygons.iter().flatten() {
            bounds.left = bounds.left.min(x);
            bounds.top = bounds.top.min(y);
            bounds.right = bounds.right.max(x);
            bounds.bottom = bounds.bottom.max(y);
        }
        Some(Outline { bounds, polygons })
    }

    /// Whether the point is inside, by the nonzero rule.
    pub fn contains(&self, x: f32, y: f32) -> bool {
        if !self.bounds.contains(x, y) {
            return false;
        }
        let mut winding = 0;
        for polygon in &self.polygons {
            for (i, &(x0, y0)) in polygon.iter().enumerate() {
                let (x1, y1) = polygon[(i + 1) % polygon.len()];
                if (y0 <= y) != (y1 <= y) {
                    let crossing = x0 + (y - y0) / (y1 - y0) * (x1 - x0);
                    if crossing > x {
                        winding += if y1 > y0 { 1 } else { -1 };
                    }
                }
            }
        }
        winding != 0
    }
}

/// Turns an angle in radians around.
pub(crate) fn reverse(angle: f32) -> f32 {
    angle + PI
}

#[cfg(test)]
mod tests {
    use super::*;

    fn end(commands: &[PathCommand]) -> (f32, f32) {
        ends(commands).unwrap().end
    }

    #[test]
    fn reads_path_data() {
        let path = parse_path("M10,20 L30 40h5v-5l1-1.5.5.5Z");
        assert_eq!(path.len(), 7);
        assert_eq!(path[2], PathCommand::LineTo { x: 35.0, y: 40.0 });
        assert_eq!(path[3], PathCommand::LineTo { x: 35.0, y: 35.0 });
        assert_eq!(path[5], PathCommand::LineTo { x: 36.5, y: 34.0 });
        assert_eq!(path[6], PathCommand::Close);
        // More points after a move are lines, and a mistake ends the path.
        assert_eq!(parse_path("m1 1 2 2 x").len(), 2);
        assert_eq!(parse_path("L1 1"), vec![]);
        assert_eq!(parse_path("M1"), vec![]);
        assert_eq!(parse_path("M1 1 Z 3"), parse_path("M1 1 Z"));
    }

    #[test]
    fn smooth_curves_mirror_the_control_point() {
        let path = parse_path("M0 0 C0 10 10 10 10 0 S20 -10 20 0 Q25 5 30 0 T40 0");
        assert_eq!(
            path[2],
            PathCommand::CubicTo {
                x1: 10.0,
                y1: -10.0,
                x2: 20.0,
                y2: -10.0,
                x: 20.0,
                y: 0.0
            }
        );
        assert_eq!(
            path[4],
            PathCommand::QuadTo {
                x1: 35.0,
                y1: -5.0,
                x: 40.0,
                y: 0.0
            }
        );
    }

    #[test]
    fn arcs_become_curves() {
        // Half a circle of radius 10 around (10, 0), through (10, -10).
        let path = parse_path("M0 0 A10 10 0 0 1 20 0");
        assert_eq!(path.len(), 3);
        assert_eq!(end(&path), (20.0, 0.0));
        let outline = Outline::new(&path).unwrap();
        assert!(
            (outline.bounds.top + 10.0).abs() < 0.05,
            "{:?}",
            outline.bounds
        );
        assert!(outline.bounds.bottom < 0.05);
        // The other way around.
        let below = Outline::new(&parse_path("M0 0 A10 10 0 0 0 20 0")).unwrap();
        assert!((below.bounds.bottom - 10.0).abs() < 0.05);
        // Three quarters.
        let large = Outline::new(&parse_path("M0 0 A10 10 0 1 1 10 10")).unwrap();
        assert!(large.bounds.right - large.bounds.left > 19.0);
        // Radii that are too small grow; none at all is a line.
        assert_eq!(end(&parse_path("M0 0 A1 1 0 0 1 20 0")), (20.0, 0.0));
        assert_eq!(
            parse_path("M0 0 A0 1 0 0 1 20 0")[1],
            PathCommand::LineTo { x: 20.0, y: 0.0 }
        );
    }

    #[test]
    fn ends_point_along_the_path() {
        let e = ends(&parse_path("M0 0 L0 10 C0 20 0 20 10 20")).unwrap();
        assert!((e.start_angle - FRAC_PI_2).abs() < 1e-5);
        assert!(e.end_angle.abs() < 1e-5);
        assert!(ends(&parse_path("M1 1 L1 1")).is_none());
    }

    #[test]
    fn inside_and_outside() {
        let circle = Outline::new(&ellipse(10.0, 10.0, 5.0, 5.0)).unwrap();
        assert!(circle.contains(10.0, 10.0));
        assert!(!circle.contains(6.0, 6.0), "in the box, outside the circle");
        assert!(!circle.contains(20.0, 10.0));
    }

    #[test]
    fn transforms_compose() {
        let t = Transform::translate(10.0, 0.0).then(Transform::rotate(FRAC_PI_2));
        let (x, y) = t.apply(1.0, 0.0);
        assert!((x - 10.0).abs() < 1e-5 && (y - 1.0).abs() < 1e-5);
        assert!((t.angle() - 90.0).abs() < 1e-3);
        assert!((Transform::scale(2.0, 2.0).factor() - 2.0).abs() < 1e-6);
    }
}
