// Procedural 2x4 Unicode Braille + 24-bit ANSI Truecolor renderer for the
// AnidOS geometric emblem (double-stroke triangle A + recursive twisted vortex).
// Zero external dependencies; instant (<3ms) static rendering and smooth 30fps animation.

use std::io::{self, Write};
use std::thread;
use std::time::{Duration, Instant};

const BRAILLE_BITS: [[u8; 2]; 4] = [
    [0x01, 0x08],
    [0x02, 0x10],
    [0x04, 0x20],
    [0x40, 0x80],
];

struct Canvas {
    w: usize, // pixel width (cols * 2)
    h: usize, // pixel height (rows * 4)
    buf: Vec<f32>,
    glow: Vec<f32>,
}

impl Canvas {
    fn new(cols: usize, rows: usize) -> Self {
        let w = cols * 2;
        let h = rows * 4;
        Self {
            w,
            h,
            buf: vec![0.0; w * h],
            glow: vec![0.0; w * h],
        }
    }

    #[inline]
    fn plot(&mut self, x: isize, y: isize, val: f32, g: f32) {
        if x >= 0 && y >= 0 && (x as usize) < self.w && (y as usize) < self.h {
            let idx = (y as usize) * self.w + (x as usize);
            if val > self.buf[idx] {
                self.buf[idx] = val;
            }
            if g > self.glow[idx] {
                self.glow[idx] = g;
            }
        }
    }

    fn draw_segment(&mut self, x0: f32, y0: f32, x1: f32, y1: f32, thickness: f32, intensity: f32) {
        let dx = x1 - x0;
        let dy = y1 - y0;
        let len = (dx * dx + dy * dy).sqrt();
        if len < 0.001 {
            return;
        }
        let steps = (len * 1.5).ceil() as usize;
        let r = (thickness * 0.5).max(0.5);
        let ri = r.ceil() as isize;
        for s in 0..=steps {
            let t = s as f32 / steps as f32;
            let px = x0 + dx * t;
            let py = y0 + dy * t;
            let ix = px.round() as isize;
            let iy = py.round() as isize;
            for oy in -ri..=ri {
                for ox in -ri..=ri {
                    let dist = ((ox as f32).powi(2) + (oy as f32).powi(2)).sqrt();
                    if dist <= r + 0.35 {
                        let cov = (1.0 - (dist / (r + 0.5)).clamp(0.0, 1.0)).powf(0.6);
                        self.plot(ix + ox, iy + oy, intensity * cov, intensity);
                    }
                }
            }
        }
    }

    fn draw_poly(&mut self, pts: &[(f32, f32)], thickness: f32, intensity: f32) {
        for i in 0..pts.len() {
            let (x0, y0) = pts[i];
            let (x1, y1) = pts[(i + 1) % pts.len()];
            self.draw_segment(x0, y0, x1, y1, thickness, intensity);
        }
    }

    fn draw_circle(&mut self, cx: f32, cy: f32, radius: f32, thickness: f32, intensity: f32) {
        let segs = 28;
        let mut pts = Vec::with_capacity(segs);
        for i in 0..segs {
            let a = (i as f32 / segs as f32) * std::f32::consts::TAU;
            pts.push((cx + a.cos() * radius, cy + a.sin() * radius));
        }
        self.draw_poly(&pts, thickness, intensity);
    }
}

fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn palette_rgb(u: f32, v: f32, shimmer: f32) -> (u8, u8, u8) {
    // Signature Atrium OS luminous cyan (#01d2fb) -> azure (#0b80ea) -> violet (#6228df)
    let t = (u * 0.55 + v * 0.45).clamp(0.0, 1.0);
    let (r, g, b) = if t < 0.5 {
        let k = t * 2.0;
        (lerp(1.0, 11.0, k), lerp(210.0, 128.0, k), lerp(251.0, 234.0, k))
    } else {
        let k = (t - 0.5) * 2.0;
        (lerp(11.0, 98.0, k), lerp(128.0, 40.0, k), lerp(234.0, 223.0, k))
    };
    let boost = (shimmer * 45.0).clamp(0.0, 60.0);
    (
        (r + boost).min(255.0) as u8,
        (g + boost).min(255.0) as u8,
        (b + boost * 0.8).min(255.0) as u8,
    )
}

pub fn render_frame(cols: usize, rows: usize, phase: f32, plain: bool, _compact: bool) -> String {
    let mut c = Canvas::new(cols, rows);
    let wf = c.w as f32;
    let hf = c.h as f32;
    let cx = wf * 0.5;

    // Pure geometric Atrium triangle vortex emblem — zero text underneath
    let emblem_h = hf * 0.90;
    let top_y = hf * 0.05;
    let bot_y = top_y + emblem_h;
    let half_w = (emblem_h * 0.58).min(wf * 0.44);

    // 1. Outer double-stroke triangle 'A'
    let outer = [
        (cx, top_y),
        (cx + half_w, bot_y),
        (cx - half_w, bot_y),
    ];
    let inset = (half_w * 0.10).max(2.2);
    let cy_tri = (top_y + bot_y + bot_y) / 3.0;
    let shrink = |p: (f32, f32), f: f32| -> (f32, f32) {
        (lerp(p.0, cx, f), lerp(p.1, cy_tri, f))
    };
    let outer_in = [
        shrink(outer[0], inset / half_w),
        shrink(outer[1], inset / half_w),
        shrink(outer[2], inset / half_w),
    ];

    c.draw_poly(&outer, 1.8, 1.0);
    c.draw_poly(&outer_in, 1.2, 0.85);

    // 2. Recursive twisted triangular spiral vortex inside
    let mut cur = [
        shrink(outer[0], 0.17),
        shrink(outer[1], 0.17),
        shrink(outer[2], 0.17),
    ];

    // Smooth breathing twist angle driven by `phase`
    let base_alpha = 0.15 + 0.06 * (phase * 1.4).sin();
    let layers = 7usize;
    for layer in 0..layers {
        let fade = 1.0 - (layer as f32 / (layers as f32 + 1.5)) * 0.52;
        let thick = if layer < 2 { 1.35 } else { 1.0 };
        c.draw_poly(&cur, thick, fade);

        // Rotate/interpolate vertices along edges to form the recursive vortex
        let a = (base_alpha + 0.025 * (phase * 2.1 + layer as f32 * 0.65).cos()).clamp(0.08, 0.28);
        let next = [
            (lerp(cur[0].0, cur[1].0, a), lerp(cur[0].1, cur[1].1, a)),
            (lerp(cur[1].0, cur[2].0, a), lerp(cur[1].1, cur[2].1, a)),
            (lerp(cur[2].0, cur[0].0, a), lerp(cur[2].1, cur[0].1, a)),
        ];
        cur = next;
    }

    // Center glowing vortex core dot
    c.draw_circle(cx, cy_tri, (half_w * 0.055).max(1.4), 1.2, 1.0);

    // 3. Signature 'A' crossbar across lower third
    let bar_t = 0.68;
    let bar_y = lerp(top_y, bot_y, bar_t);
    let bar_hw = half_w * bar_t * 0.78;
    c.draw_segment(cx - bar_hw, bar_y, cx + bar_hw, bar_y, 1.5, 0.95);

    // Convert pixel buffer into Braille Unicode grid
    let mut out = String::with_capacity(cols * rows * if plain { 4 } else { 22 });
    let wave_pos = (phase * 0.65).fract();

    for row in 0..rows {
        let mut last_rgb: Option<(u8, u8, u8)> = None;
        for col in 0..cols {
            let mut bits: u8 = 0;
            let mut max_g: f32 = 0.0;
            for sy in 0..4 {
                for sx in 0..2 {
                    let px = col * 2 + sx;
                    let py = row * 4 + sy;
                    let idx = py * c.w + px;
                    if c.buf[idx] >= 0.28 {
                        bits |= BRAILLE_BITS[sy][sx];
                        if c.glow[idx] > max_g {
                            max_g = c.glow[idx];
                        }
                    }
                }
            }
            if bits == 0 {
                if !plain && last_rgb.is_some() {
                    out.push_str("\x1b[0m");
                    last_rgb = None;
                }
                // Use Braille Pattern Blank (U+2800) so empty cells have the exact same
                // glyph advance width as Braille dots in every proportional/fallback font!
                out.push('\u{2800}');
            } else {
                let ch = char::from_u32(0x2800 + bits as u32).unwrap_or(' ');
                if plain {
                    out.push(ch);
                } else {
                    let u = col as f32 / cols.max(1) as f32;
                    let v = row as f32 / rows.max(1) as f32;
                    let diag = (u * 0.6 + v * 0.4 - wave_pos).abs();
                    let d_wrap = diag.min(1.0 - diag);
                    let shimmer = if phase != 0.0 {
                        (1.0 - (d_wrap * 7.5).min(1.0)).powi(2) * max_g
                    } else {
                        0.0
                    };
                    let rgb = palette_rgb(u, v, shimmer);
                    if last_rgb != Some(rgb) {
                        out.push_str(&format!("\x1b[38;2;{};{};{}m", rgb.0, rgb.1, rgb.2));
                        last_rgb = Some(rgb);
                    }
                    out.push(ch);
                }
            }
        }
        if !plain && last_rgb.is_some() {
            out.push_str("\x1b[0m");
        }
        if row + 1 < rows {
            out.push('\n');
        }
    }
    out
}

pub fn run(args: &[String]) {
    let mut animate = false;
    let mut plain = false;
    let mut compact = false;
    let mut cols: usize = 36;
    let mut rows: usize = 18;
    let mut fps: u64 = 24;
    let mut duration: f32 = 0.0; // 0 = infinite
    let mut frame_phase: Option<f32> = None;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--animate" | "-a" => animate = true,
            "--static" | "-s" => animate = false,
            "--plain" | "-p" => plain = true,
            "--compact" | "-c" => compact = true,
            "--width" | "-w" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<usize>().ok()) {
                    cols = v.clamp(12, 160);
                    rows = (cols / 2).max(8);
                    i += 1;
                }
            }
            "--height" | "-h" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<usize>().ok()) {
                    rows = v.clamp(6, 80);
                    i += 1;
                }
            }
            "--fps" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<u64>().ok()) {
                    fps = v.clamp(5, 60);
                    i += 1;
                }
            }
            "--duration" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<f32>().ok()) {
                    duration = v.max(0.0);
                    i += 1;
                }
            }
            "--frame" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<f32>().ok()) {
                    frame_phase = Some(v);
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    let mut stdout = io::stdout().lock();

    if let Some(ph) = frame_phase {
        let frame = render_frame(cols, rows, ph, plain, compact);
        let _ = writeln!(stdout, "{}", frame);
        return;
    }

    if !animate {
        let frame = render_frame(cols, rows, 0.0, plain, compact);
        let _ = writeln!(stdout, "{}", frame);
        return;
    }

    // Smooth non-flickering animated terminal loop (hide cursor, home, draw)
    let start = Instant::now();
    let step = Duration::from_micros(1_000_000 / fps);
    let _ = write!(stdout, "\x1b[?25l\x1b[2J");
    let _ = stdout.flush();

    loop {
        let elapsed = start.elapsed().as_secs_f32();
        if duration > 0.0 && elapsed >= duration {
            break;
        }
        let frame = render_frame(cols, rows, elapsed, plain, compact);
        let _ = write!(stdout, "\x1b[H{}", frame);
        if stdout.flush().is_err() {
            break;
        }
        thread::sleep(step);
    }

    let _ = write!(stdout, "\x1b[?25h\x1b[0m\n");
    let _ = stdout.flush();
}
