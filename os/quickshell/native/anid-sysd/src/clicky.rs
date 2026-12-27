// Ultra-fast HeyClicky Rust helpers:
// 1. `ptt-rpc <cmd> [json]`: <2ms direct Unix socket RPC to anid-assistant.sock
// 2. `clicky-capture [--max-width 960] [--out path]`: grim -> PPM -> fast bilinear
//    downscale -> subtle [0..1000] normalized coordinate ruler ticks -> JPEG q=72
//    (~65-95KB in <35ms) + Hyprland focused monitor/windows/cursor JSON.

use std::env;
use std::fs;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::process::{Command, Stdio};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn runtime_dir() -> String {
    env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| {
        let uid = Command::new("id")
            .arg("-u")
            .output()
            .ok()
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|| "1000".to_string());
        format!("/run/user/{}", uid)
    })
}

pub fn run_ptt_rpc(args: &[String]) {
    let Some(cmd) = args.first() else {
        eprintln!("Usage: anid-sysd ptt-rpc <cmd> [extra_json_obj]");
        std::process::exit(1);
    };
    let sock_path = format!("{}/anid-assistant.sock", runtime_dir());
    let payload = if let Some(extra) = args.get(1) {
        extra.clone()
    } else {
        format!("{{\"cmd\":\"{}\"}}", cmd)
    };

    let mut stream = match UnixStream::connect(&sock_path) {
        Ok(s) => s,
        Err(e) => {
            println!("{{\"ok\":false,\"error\":\"connect failed: {}\"}}", e);
            return;
        }
    };
    let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let _ = stream.write_all(payload.as_bytes());
    let _ = stream.write_all(b"\n");
    let _ = stream.flush();

    let mut resp = String::new();
    let _ = stream.read_to_string(&mut resp);
    if resp.trim().is_empty() {
        println!("{{\"ok\":true}}");
    } else {
        print!("{}", resp);
    }
}

fn parse_ppm(data: &[u8]) -> Option<(usize, usize, &[u8])> {
    if data.len() < 12 || &data[0..2] != b"P6" {
        return None;
    }
    let mut i = 2;
    let mut nums = [0usize; 3];
    let mut found = 0;
    while i < data.len() && found < 3 {
        // Skip whitespace and comments
        while i < data.len() {
            if data[i] == b'#' {
                while i < data.len() && data[i] != b'\n' {
                    i += 1;
                }
            } else if data[i].is_ascii_whitespace() {
                i += 1;
            } else {
                break;
            }
        }
        let start = i;
        while i < data.len() && data[i].is_ascii_digit() {
            i += 1;
        }
        if i == start {
            return None;
        }
        nums[found] = std::str::from_utf8(&data[start..i]).ok()?.parse().ok()?;
        found += 1;
    }
    // Skip single whitespace byte after maxval
    if i < data.len() && data[i].is_ascii_whitespace() {
        i += 1;
    }
    let (w, h) = (nums[0], nums[1]);
    let expected = w.checked_mul(h)?.checked_mul(3)?;
    if data.len() < i + expected {
        return None;
    }
    Some((w, h, &data[i..i + expected]))
}

fn downscale_rgb_bilinear(src: &[u8], sw: usize, sh: usize, dw: usize, dh: usize) -> Vec<u8> {
    let mut dst = vec![0u8; dw * dh * 3];
    let x_ratio = sw as f32 / dw as f32;
    let y_ratio = sh as f32 / dh as f32;

    for y in 0..dh {
        let sy = (y as f32 + 0.5) * y_ratio - 0.5;
        let y0 = (sy.floor().max(0.0) as usize).min(sh - 1);
        let y1 = (y0 + 1).min(sh - 1);
        let fy = (sy - y0 as f32).clamp(0.0, 1.0);
        let inv_fy = 1.0 - fy;

        for x in 0..dw {
            let sx = (x as f32 + 0.5) * x_ratio - 0.5;
            let x0 = (sx.floor().max(0.0) as usize).min(sw - 1);
            let x1 = (x0 + 1).min(sw - 1);
            let fx = (sx - x0 as f32).clamp(0.0, 1.0);
            let inv_fx = 1.0 - fx;

            let i00 = (y0 * sw + x0) * 3;
            let i10 = (y0 * sw + x1) * 3;
            let i01 = (y1 * sw + x0) * 3;
            let i11 = (y1 * sw + x1) * 3;

            let w00 = inv_fx * inv_fy;
            let w10 = fx * inv_fy;
            let w01 = inv_fx * fy;
            let w11 = fx * fy;

            let di = (y * dw + x) * 3;
            for c in 0..3 {
                let v = src[i00 + c] as f32 * w00
                    + src[i10 + c] as f32 * w10
                    + src[i01 + c] as f32 * w01
                    + src[i11 + c] as f32 * w11;
                dst[di + c] = v.round().clamp(0.0, 255.0) as u8;
            }
        }
    }
    dst
}

#[inline]
fn blend_px(buf: &mut [u8], w: usize, h: usize, x: usize, y: usize, r: u8, g: u8, b: u8, a: f32) {
    if x >= w || y >= h {
        return;
    }
    let idx = (y * w + x) * 3;
    let inv = 1.0 - a;
    buf[idx] = (buf[idx] as f32 * inv + r as f32 * a) as u8;
    buf[idx + 1] = (buf[idx + 1] as f32 * inv + g as f32 * a) as u8;
    buf[idx + 2] = (buf[idx + 2] as f32 * inv + b as f32 * a) as u8;
}

fn draw_digit_3x5(buf: &mut [u8], w: usize, h: usize, ox: usize, oy: usize, ch: u8) {
    let rows: [u8; 5] = match ch {
        b'0' => [0b111, 0b101, 0b101, 0b101, 0b111],
        b'1' => [0b010, 0b110, 0b010, 0b010, 0b111],
        b'2' => [0b111, 0b001, 0b111, 0b100, 0b111],
        b'3' => [0b111, 0b001, 0b111, 0b001, 0b111],
        b'4' => [0b101, 0b101, 0b111, 0b001, 0b001],
        b'5' => [0b111, 0b100, 0b111, 0b001, 0b111],
        b'6' => [0b111, 0b100, 0b111, 0b101, 0b111],
        b'7' => [0b111, 0b001, 0b001, 0b010, 0b010],
        b'8' => [0b111, 0b101, 0b111, 0b101, 0b111],
        b'9' => [0b111, 0b101, 0b111, 0b001, 0b111],
        _ => [0; 5],
    };
    for (ry, bits) in rows.iter().enumerate() {
        for rx in 0..3 {
            if (bits >> (2 - rx)) & 1 == 1 {
                blend_px(buf, w, h, ox + rx, oy + ry, 1, 210, 251, 0.92);
            }
        }
    }
}

fn draw_label_pill(buf: &mut [u8], w: usize, h: usize, ox: usize, oy: usize, text: &str) {
    let pw = text.len() * 4 + 3;
    let ph = 7;
    for y in oy.saturating_sub(1)..(oy + ph).min(h) {
        for x in ox.saturating_sub(1)..(ox + pw).min(w) {
            blend_px(buf, w, h, x, y, 8, 12, 22, 0.72);
        }
    }
    for (idx, b) in text.bytes().enumerate() {
        draw_digit_3x5(buf, w, h, ox + 1 + idx * 4, oy + 1, b);
    }
}

/// Overlay numbered [0..1000] normalized coordinate ticks every 100 units
/// on edges + faint crosshair dots so VLMs ground screen positions accurately.
fn draw_normalized_grid_ticks(buf: &mut [u8], w: usize, h: usize) {
    for step in 1..10 {
        let gx = (w * step) / 10;
        let gy = (h * step) / 10;
        let lbl = format!("{}", step * 100);
        // Top & bottom edge ticks (10px Atrium cyan) + crisp numeric labels
        for dy in 0..10 {
            blend_px(buf, w, h, gx, dy, 1, 210, 251, 0.85);
            blend_px(buf, w, h, gx, h.saturating_sub(1 + dy), 1, 210, 251, 0.85);
        }
        draw_label_pill(buf, w, h, gx.saturating_sub(7), 11, &lbl);
        // Left & right edge ticks (10px Atrium cyan) + crisp numeric labels
        for dx in 0..10 {
            blend_px(buf, w, h, dx, gy, 1, 210, 251, 0.85);
            blend_px(buf, w, h, w.saturating_sub(1 + dx), gy, 1, 210, 251, 0.85);
        }
        draw_label_pill(buf, w, h, 11, gy.saturating_sub(3), &lbl);
    }
    // Faint 3px crosshair dots at every (100, 100) intersection
    for sy in 1..10 {
        let gy = (h * sy) / 10;
        for sx in 1..10 {
            let gx = (w * sx) / 10;
            for d in 0..=2 {
                blend_px(buf, w, h, gx + d, gy, 1, 210, 251, 0.28);
                blend_px(buf, w, h, gx.saturating_sub(d), gy, 1, 210, 251, 0.28);
                blend_px(buf, w, h, gx, gy + d, 1, 210, 251, 0.28);
                blend_px(buf, w, h, gx, gy.saturating_sub(d), 1, 210, 251, 0.28);
            }
        }
    }
}

fn detect_focused_monitor() -> Option<(String, i64, i64, i64, i64)> {
    let out = Command::new("hyprctl").args(["monitors", "-j"]).output().ok()?;
    if !out.status.success() {
        return None;
    }
    let raw = String::from_utf8(out.stdout).ok()?;
    let val = crate::json::parse_json(&raw)?;
    let arr = val.as_arr()?;
    for m in arr {
        if m.get_bool("focused") {
            let name = m.get_str("name").to_string();
            let x = m.get_i64("x");
            let y = m.get_i64("y");
            let scale = m.get_f64("scale").max(0.5);
            let lw = (m.get_i64("width") as f64 / scale).round() as i64;
            let lh = (m.get_i64("height") as f64 / scale).round() as i64;
            return Some((name, x, y, lw, lh));
        }
    }
    None
}

fn encode_jpeg_from_rgb(rgb: &[u8], w: usize, h: usize, quality: u8, out_path: &str) -> bool {
    let header = format!("P6\n{} {}\n255\n", w, h);
    // Try cjpeg first (fastest ~5ms), then ffmpeg, then magick
    for (bin, args) in [
        ("cjpeg", vec!["-quality".to_string(), quality.to_string(), "-outfile".to_string(), out_path.to_string()]),
        ("magick", vec!["ppm:-".to_string(), "-quality".to_string(), quality.to_string(), out_path.to_string()]),
        ("ffmpeg", vec![
            "-y".to_string(), "-loglevel".to_string(), "error".to_string(),
            "-f".to_string(), "image2pipe".to_string(), "-vcodec".to_string(), "ppm".to_string(),
            "-i".to_string(), "-".to_string(), "-q:v".to_string(), "5".to_string(),
            out_path.to_string(),
        ]),
    ] {
        if let Ok(mut child) = Command::new(bin)
            .args(&args)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
        {
            if let Some(mut stdin) = child.stdin.take() {
                let _ = stdin.write_all(header.as_bytes());
                let _ = stdin.write_all(rgb);
            }
            if matches!(child.wait(), Ok(s) if s.success()) {
                return true;
            }
        }
    }
    false
}

pub fn run_capture(args: &[String]) {
    let mut max_width: usize = 960;
    let mut quality: u8 = 72;
    let mut draw_grid = true;
    let mut monitor_arg: Option<String> = None;
    let ts = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let mut out_path = format!("{}/anid-clicky-{}.jpg", runtime_dir(), ts);

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--max-width" | "-w" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<usize>().ok()) {
                    max_width = v.clamp(320, 1920);
                    i += 1;
                }
            }
            "--quality" | "-q" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<u8>().ok()) {
                    quality = v.clamp(40, 95);
                    i += 1;
                }
            }
            "--no-grid" => draw_grid = false,
            "--output" | "-o" => {
                if let Some(p) = args.get(i + 1) {
                    monitor_arg = Some(p.clone());
                    i += 1;
                }
            }
            "--out" => {
                if let Some(p) = args.get(i + 1) {
                    out_path = p.clone();
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    let focused_info = detect_focused_monitor();
    if monitor_arg.is_none() {
        if let Some((ref name, _, _, _, _)) = focused_info {
            monitor_arg = Some(name.clone());
        }
    }

    // Grab focused monitor via grim -o <mon> -t ppm -
    let mut grim = Command::new("grim");
    if let Some(ref mon) = monitor_arg {
        grim.args(["-o", mon]);
    }
    grim.args(["-t", "ppm", "-"]);

    let out = match grim.output() {
        Ok(o) if o.status.success() => o.stdout,
        _ => {
            println!("{{\"ok\":false,\"error\":\"grim capture failed\"}}");
            return;
        }
    };

    let Some((sw, sh, rgb)) = parse_ppm(&out) else {
        println!("{{\"ok\":false,\"error\":\"invalid ppm\"}}");
        return;
    };

    let (dw, dh, mut scaled) = if sw > max_width {
        let dh = ((sh as f32 * max_width as f32) / sw as f32).round().max(1.0) as usize;
        (max_width, dh, downscale_rgb_bilinear(rgb, sw, sh, max_width, dh))
    } else {
        (sw, sh, rgb.to_vec())
    };

    if draw_grid {
        draw_normalized_grid_ticks(&mut scaled, dw, dh);
    }

    if !encode_jpeg_from_rgb(&scaled, dw, dh, quality, &out_path) {
        println!("{{\"ok\":false,\"error\":\"jpeg encode failed\"}}");
        return;
    }

    let bytes = fs::metadata(&out_path).map(|m| m.len()).unwrap_or(0);
    let cursor = Command::new("hyprctl")
        .args(["cursorpos", "-j"])
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().to_string())
        .filter(|s| s.starts_with('{'))
        .unwrap_or_else(|| "{}".to_string());

    let (mon_name, mon_x, mon_y, log_w, log_h) = focused_info.unwrap_or_else(|| {
        (monitor_arg.clone().unwrap_or_default(), 0, 0, sw as i64, sh as i64)
    });

    println!(
        "{{\"ok\":true,\"path\":\"{}\",\"bytes\":{},\"monitor\":\"{}\",\"mon_x\":{},\"mon_y\":{},\"logical_w\":{},\"logical_h\":{},\"src_w\":{},\"src_h\":{},\"width\":{},\"height\":{},\"coord_space\":\"0..1000\",\"cursor\":{}}}",
        out_path.replace('"', "\\\""),
        bytes,
        mon_name.replace('"', "\\\""),
        mon_x,
        mon_y,
        log_w,
        log_h,
        sw,
        sh,
        dw,
        dh,
        cursor
    );
}

fn read_cursor_xy() -> Option<(f64, f64)> {
    let out = Command::new("hyprctl").args(["cursorpos", "-j"]).output().ok()?;
    let raw = String::from_utf8(out.stdout).ok()?;
    let val = crate::json::parse_json(&raw)?;
    Some((val.get_f64("x"), val.get_f64("y")))
}

/// Smooth cubic ease-in-out cursor glide + optional click, interruptible if user moves mouse.
/// Usage: `anid-sysd pointer-move <x> <y> [--normalized] [--click|--double-click|--right-click] [--duration-ms 260]`
pub fn run_pointer_move(args: &[String]) {
    if args.len() < 2 {
        println!("{{\"ok\":false,\"error\":\"Usage: pointer-move <x> <y> [--normalized] [--click|--double-click|--right-click]\"}}");
        return;
    }
    let raw_x: f64 = args[0].parse().unwrap_or(0.0);
    let raw_y: f64 = args[1].parse().unwrap_or(0.0);
    let mut normalized = false;
    let mut click_kind = "";
    let mut duration_ms: u64 = 240;

    let mut i = 2;
    while i < args.len() {
        match args[i].as_str() {
            "--normalized" | "-n" => normalized = true,
            "--click" => click_kind = "left",
            "--double-click" => click_kind = "double",
            "--right-click" => click_kind = "right",
            "--duration-ms" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<u64>().ok()) {
                    duration_ms = v.clamp(60, 1200);
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    let (_mon, mon_x, mon_y, log_w, log_h) = detect_focused_monitor()
        .unwrap_or_else(|| ("default".to_string(), 0, 0, 1920, 1080));

    let tx = if normalized {
        mon_x as f64 + (raw_x.clamp(0.0, 1000.0) / 1000.0) * log_w as f64
    } else {
        mon_x as f64 + raw_x
    };
    let ty = if normalized {
        mon_y as f64 + (raw_y.clamp(0.0, 1000.0) / 1000.0) * log_h as f64
    } else {
        mon_y as f64 + raw_y
    };

    let (sx, sy) = read_cursor_xy().unwrap_or((mon_x as f64 + log_w as f64 * 0.5, mon_y as f64 + log_h as f64 * 0.5));
    let steps: u64 = ((duration_ms / 12).clamp(8, 36)) as u64;
    let step_delay = Duration::from_millis((duration_ms / steps).max(6));
    let mut last_set = (sx, sy);

    for k in 1..=steps {
        // Interrupt gracefully if the user physically moves the cursor away (>48px drift)
        if k > 2 && k % 4 == 0 {
            if let Some((cx, cy)) = read_cursor_xy() {
                let drift = ((cx - last_set.0).powi(2) + (cy - last_set.1).powi(2)).sqrt();
                if drift > 48.0 {
                    println!("{{\"ok\":false,\"interrupted\":true,\"reason\":\"User moved mouse\"}}");
                    return;
                }
            }
        }
        let t = k as f64 / steps as f64;
        // Cubic ease-in-out
        let ease = if t < 0.5 {
            4.0 * t * t * t
        } else {
            1.0 - (-2.0 * t + 2.0).powi(3) / 2.0
        };
        let ix = (sx + (tx - sx) * ease).round() as i64;
        let iy = (sy + (ty - sy) * ease).round() as i64;
        let _ = Command::new("hyprctl")
            .args(["dispatch", "movecursor", &ix.to_string(), &iy.to_string()])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        last_set = (ix as f64, iy as f64);
        std::thread::sleep(step_delay);
    }

    if !click_kind.is_empty() {
        let code = if click_kind == "right" { "0xC1" } else { "0xC0" };
        let _ = Command::new("ydotool")
            .args(["click", code])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        if click_kind == "double" {
            std::thread::sleep(Duration::from_millis(85));
            let _ = Command::new("ydotool")
                .args(["click", code])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    }

    println!(
        "{{\"ok\":true,\"x\":{},\"y\":{},\"clicked\":{}}}",
        tx.round() as i64,
        ty.round() as i64,
        crate::json::json_escape(click_kind)
    );
}
