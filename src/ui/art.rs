//! Retained NSH drawings in points. All artwork is local, including the
//! travel-poster illustration, tokens, focus indicators and toolbar icons.
use super::INK;
use aeroboard::rules::{Board, Side};
use nsh_core::{
    canvas::{CanvasGradient, CanvasTextAlign, CanvasTextBaseline},
    prelude::*,
};
use std::f32::consts::TAU;

fn at(x: f32, y: f32) -> Point<Points> {
    point(px(x), px(y))
}
fn rect(x: f32, y: f32, w: f32, h: f32) -> Bounds<Points> {
    Bounds::new(at(x, y), Size::new(px(w), px(h)))
}

fn fade(w: f32, h: f32, top: u32, bottom: u32) -> CanvasGradient {
    CanvasGradient::linear(at(0., 0.), at(w, h))
        .add_color_stop(Percentage(0.), rgb(top))
        .add_color_stop(Percentage(1.), rgb(bottom))
}

fn circle(p: Painter, x: f32, y: f32, r: f32) -> Painter {
    p.begin_path().arc(x, y, r, 0., TAU).close_path()
}

fn disc(p: Painter, x: f32, y: f32, r: f32, side: Side) -> Painter {
    let (lip, edge, light, mid, shade) = match side {
        Side::Black => (0x091522, 0x0c1920, 0x596771, 0x273641, 0x101c27),
        Side::White => (0xb5ad95, 0xe7dbc0, 0xffffff, 0xfffdf2, 0xe6ddc4),
    };
    let surface = CanvasGradient::radial(at(x - r * 0.35, y - r * 0.51), px(0.), at(x, y), px(r))
        .add_color_stop(Percentage(0.), rgb(light))
        .add_color_stop(Percentage(0.7), rgb(mid))
        .add_color_stop(Percentage(1.), rgb(shade));
    let p = circle(p, x + r * 0.04, y + r * 0.19, r * 1.03)
        .fill_color(rgba(0x041e2280))
        .fill();
    let p = circle(p, x, y + r * 0.105, r).fill_color(rgb(lip)).fill();
    let p = circle(p, x, y, r)
        .fill_style(surface)
        .fill()
        .stroke_color(rgb(edge))
        .line_width(r * 0.04)
        .stroke();
    let p = p
        .begin_path()
        .arc(x, y, r * 0.89, 3.8, 5.38)
        .stroke_color(rgba(0xffffff66))
        .line_width(r * 0.055)
        .stroke();
    // An inset ring distinguishes ivory from the solid dark disc by shape.
    if side == Side::White {
        circle(p, x, y, r * 0.66)
            .stroke_color(rgba(0x897e625e))
            .line_width((r * 0.055).max(0.75))
            .stroke()
    } else {
        p
    }
}

pub fn token(side: Side, size: f32) -> CanvasView {
    canvas(disc(
        Painter::new(),
        size * 0.5,
        size * 0.46,
        size * 0.39,
        side,
    ))
    .w(px(size))
    .h(px(size))
    .accessible(false)
}

#[derive(Clone, Copy)]
pub enum Icon {
    Plane,
    Back,
    Right,
    Book,
    Chip,
    Nearby,
    Resume,
    Replay,
    Check,
}

pub fn icon(kind: Icon, color: u32, size: f32) -> CanvasView {
    let p = Painter::new()
        .scale(size / 24., size / 24.)
        .fill_color(rgb(color))
        .stroke_color(rgb(color))
        .line_width(1.9);
    let p=match kind {
        Icon::Plane=>p.fill_svg("M21.7 2.3 C20.8 1.4 19.2 2 18.1 3.1 L13 8.1 3.2 6.2 1.7 7.8 9.6 11.7 5 17 1.9 16.7 1 17.6 4.9 19.2 6.3 23 7.3 22 7 19 12.4 14.3 16.2 22.3 17.9 20.7 15.9 11 21 5.8 C22 4.7 22.6 3.2 21.7 2.3 Z"),
        Icon::Back=>p.stroke_svg("M14.8 4.8 L7.6 12 14.8 19.2"),
        Icon::Right=>p.stroke_svg("M9 5 L16 12 9 19"),
        Icon::Book=>p.stroke_svg("M12 6 Q7 3 2 5 V19 Q7 17 12 20 Q17 17 22 19 V5 Q17 3 12 6 Z M12 6 V20"),
        Icon::Chip=>p.begin_path().round_rect(rect(4.5,5.,15.,14.),px(3.)).stroke()
            .stroke_svg("M8 2 V5 M12 2 V5 M16 2 V5 M8 19 V22 M12 19 V22 M16 19 V22 M1 9 H5 M1 15 H5 M19 9 H23 M19 15 H23 M9 10 V14 M15 10 V14"),
        Icon::Nearby=>circle(p,12.,12.,2.65).fill().stroke_svg("M7.6 7.4 A6.4 6.4 0 0 0 7.6 16.6 M16.4 7.4 A6.4 6.4 0 0 1 16.4 16.6 M4.9 4.6 A10.2 10.2 0 0 0 4.9 19.4 M19.1 4.6 A10.2 10.2 0 0 1 19.1 19.4"),
        Icon::Resume=>p.fill_svg("M6 3.6 Q6 2.5 7.2 3.2 L20.4 11.4 Q21.5 12 20.4 12.7 L7.2 20.8 Q6 21.5 6 20.2 Z"),
        Icon::Replay=>p.stroke_svg("M3 9 A9.3 9.3 0 1 1 3 15 M3 3 V9 H9"),
        Icon::Check=>p.stroke_svg("M3 12 L9 18 21 5"),
    };
    canvas(p).w(px(size)).h(px(size)).accessible(false)
}

/// Draw in a fixed poster coordinate system, then scale into the available
/// safe-area width. The board is an oblique projection with a visible lip.
pub fn poster(w: f32, h: f32) -> CanvasView {
    let mut p = Painter::new()
        .scale(w / 400., h / 268.)
        .fill_style(fade(0., 192., 0x91d5d5, 0xffecc1))
        .fill_rect(0., 0., 400., 268.);
    for (r, col) in [(60., 0xffedb642), (48., 0xffe3a299), (37., 0xffb954ff)] {
        p = circle(p, 301., 68., r).fill_color(rgba(col)).fill();
    }
    p=p.fill_color(rgba(0xfffbedbb))
        .fill_svg("M-8 68 Q1 59 18 59 C30 39 51 44 58 56 C78 52 81 63 98 66 L117 68 Z M218 75 Q238 68 247 69 C255 53 266 55 273 65 C291 62 295 71 306 73 Z M322 32 Q336 28 345 28 C359 10 370 19 375 24 Q393 19 411 31 Z")
        .stroke_color(rgba(0x286269a8)).line_width(1.7).line_dash(&[px(4.),px(5.)])
        .stroke_svg("M-8 30 C52 10 90 76 138 39 S106 9 118 35 C130 63 171 41 201 28")
        .line_dash(&[])
        .save().translate(211.,24.).rotate(-0.41)
        .fill_color(rgb(INK)).fill_svg("M-21 -4 L-17 -5 -12 -2 -3 -2 -10 -13 -6 -13 5 -2 16 -2 Q24 0 16 2 L5 2 -6 13 -10 13 -3 2 -12 2 -17 5 -21 4 -17 0 Z").restore()
        .fill_color(rgb(0x8fbeb5)).fill_svg("M0 126 L25 94 42 110 77 78 104 98 135 73 177 115 227 89 255 102 286 86 327 129 365 70 405 110 V205 H0Z")
        .fill_color(rgb(0xfff6da)).fill_svg("M42 110 L77 78 104 98 81 90 74 96 70 91 Z M104 98 L135 73 162 100 135 85 132 92 128 87 Z M332 121 L365 70 396 101 370 87 362 95 360 89 Z")
        .fill_color(rgb(0x529c99)).fill_svg("M0 81 L38 113 58 104 129 146 188 124 230 151 298 101 318 113 363 87 406 123 V212 H0Z")
        .fill_color(rgb(0x287a7b)).fill_svg("M0 114 Q47 128 96 164 L257 170 Q316 146 342 120 Q378 135 403 99 V230 H0Z")
        .fill_style(fade(0.,260.,0x418785,0x0f4c54)).fill_svg("M0 168 Q72 148 134 191 T274 189 T403 149 V270 H0Z");
    // Distant glints on the water.
    for i in 0..42 {
        let x = ((i * 181) % 398) as f32;
        let y = (183 + (i * 17) % 85) as f32;
        p = p
            .fill_color(rgba(0xb4e8db50))
            .fill_rect(x, y, 4. + (i % 10) as f32, 1.1);
    }
    let transform = |p: Painter, y: f32| {
        p.save()
            .translate(155., y)
            .transform([1.04, 0.25, -0.56, 0.56, 0., 0.])
    };
    for (dy, color) in [
        (16., 0x072f3980),
        (10., 0x482e24ff),
        (7., 0x9a572fff),
        (3., 0x713e27ff),
        (0., 0xe1a063ff),
    ] {
        p = transform(p, 80. + dy)
            .begin_path()
            .round_rect(rect(-3., -3., 192., 192.), px(6.))
            .fill_color(rgba(color))
            .fill()
            .restore();
    }
    p = transform(p, 80.)
        .fill_color(rgb(0x502f20))
        .fill_rect(1., 1., 184., 184.)
        .fill_color(rgb(0x095344))
        .fill_rect(4., 4., 178., 178.);
    for i in 0..64 {
        let x = 5. + 22. * (i % 8) as f32;
        let y = 5. + 22. * (i / 8) as f32;
        p = p
            .fill_color(rgb(
                [0x25916a, 0x248a61, 0x288e64, 0x2a986e][(i * 7 + i / 8) % 4]
            ))
            .fill_rect(x, y, 21., 21.);
    }
    p = p.restore();
    for (row, line) in [
        "........", "..W.B...", "..WBB.W.", ".BWBWW..", "..WBWB..", "..BBWW..", "..W..B..",
        "........",
    ]
    .iter()
    .enumerate()
    {
        for (col, ch) in line.bytes().enumerate() {
            if ch == b'.' {
                continue;
            }
            let u = 15.5 + 22. * col as f32;
            let v = 15.5 + 22. * row as f32;
            p = disc(
                p.save()
                    .translate(155. + 1.04 * u - 0.56 * v, 77. + 0.25 * u + 0.56 * v)
                    .scale(1., 0.76),
                0.,
                0.,
                10.5,
                if ch == b'W' { Side::White } else { Side::Black },
            )
            .restore();
        }
    }
    for (x, y, r, side) in [
        (348., 205., 20., Side::White),
        (348., 199., 20., Side::White),
        (348., 193., 20., Side::White),
        (315., 227., 20., Side::Black),
        (57., 229., 19., Side::Black),
        (57., 223., 19., Side::Black),
    ] {
        p = disc(p.save().translate(x, y).scale(1., 0.77), 0., 0., r, side).restore();
    }
    canvas(p).w(px(w)).h(px(h)).accessible(false)
}

pub fn board_size(edge: f32) -> (f32, f32) {
    let border = (edge * 0.038).clamp(11., 20.);
    (border, (edge - 2. * border) / 8.)
}

pub fn board(edge: f32, b: Board, last: Option<u8>, playable: bool, focus: Option<u8>) -> Painter {
    let (rim, s) = board_size(edge);
    let mut p = Painter::new();
    for (inset, depth, top, bottom) in [
        (0., 0., 0x774628, 0x3f2e23),
        (1., 3., 0xc79058, 0x86502c),
        (3., 5., 0xa96c3c, 0x643b26),
        (rim - 2., rim - 2., 0x27281d, 0xd3a36b),
        (rim - 1., rim - 1., 0x0d3b2d, 0x0d3b2d),
    ] {
        p = p
            .begin_path()
            .round_rect(
                rect(inset, inset, edge - 2. * inset, edge - inset - depth),
                px((12. - inset).max(2.)),
            )
            .fill_style(fade(edge * 0.2, edge, top, bottom))
            .fill();
    }
    p = p
        .font(&format!("600 {}px sans-serif", (rim * 0.66).round()))
        .text_align(CanvasTextAlign::Center)
        .text_baseline(CanvasTextBaseline::Middle)
        .fill_color(rgb(0xffeed0));
    for i in 0..8 {
        let mid = rim + s * (0.5 + i as f32);
        let file = ((b'A' + i) as char).to_string();
        p = p
            .fill_text(&file, mid, rim * 0.53)
            .fill_text(&(i + 1).to_string(), rim * 0.50, mid);
    }
    let legal = if playable { b.legal() } else { 0 };
    for i in 0..64 {
        let x = rim + s * (i % 8) as f32;
        let y = rim + s * (i / 8) as f32;
        let (cx, cy) = (x + s * 0.5, y + s * 0.48);
        let light = (i + i / 8) % 2 == 0;
        let field = if Some(i) == last {
            0x4d9962
        } else if light {
            0x247e5d
        } else {
            0x207857
        };
        p = p
            .fill_color(rgb(field))
            .fill_rect(x + 0.55, y + 0.55, s - 1.1, s - 1.1)
            .fill_color(rgba(0xc4f1ce24))
            .fill_rect(x + 0.55, y + 0.55, s - 1.1, 0.85);
        if let Some(owner) = b.at(i) {
            p = disc(p, cx, cy, s * 0.395, owner);
            if Some(i) == last {
                p = circle(p, cx, cy, s * 0.095)
                    .fill_color(rgb(0xffb739))
                    .fill()
                    .stroke_color(rgb(0x915017))
                    .line_width(1.)
                    .stroke();
            }
        } else if legal & (1 << i) != 0 {
            p = circle(p, cx, cy, s * 0.193)
                .fill_color(rgba(0xffdf662e))
                .fill()
                .stroke_color(rgb(0xffde7f))
                .line_width((s * 0.052).max(1.8))
                .stroke();
        }
        if focus == Some(i) {
            p = p
                .begin_path()
                .round_rect(rect(x + 2., y + 2., s - 4., s - 4.), px(4.))
                .stroke_color(rgb(0xfff9e7))
                .line_width(2.5)
                .stroke();
        }
    }
    p
}
