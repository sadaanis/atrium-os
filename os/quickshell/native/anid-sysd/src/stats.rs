use crate::crypto::json_escape;
use std::fs;
use std::io::{self, Write};
use std::path::Path;
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant};

const SAMPLE_WINDOW_MS: u64 = 250;
const SLOW_EVERY: u64 = 10;

#[derive(Clone)]
struct DiskEntry {
    target: String,
    total: u64,
    used: u64,
}

#[derive(Clone)]
struct TempEntry {
    celsius: f64,
    label: String,
}

#[derive(Clone)]
struct SlowReadings {
    disks: Vec<DiskEntry>,
    temperature: Option<TempEntry>,
}

fn read_str<P: AsRef<Path>>(path: P) -> String {
    fs::read_to_string(path).unwrap_or_default()
}

fn cpu_times() -> Vec<(u64, u64)> {
    let mut entries = Vec::with_capacity(32);
    for line in read_str("/proc/stat").lines() {
        if !line.starts_with("cpu") {
            break;
        }
        let mut parts = line.split_whitespace();
        let _ = parts.next();
        let vals: Vec<u64> = parts.filter_map(|p| p.parse::<u64>().ok()).collect();
        if vals.len() < 4 {
            continue;
        }
        let idle = vals[3] + vals.get(4).copied().unwrap_or(0);
        let total: u64 = vals.iter().sum();
        entries.push((total.saturating_sub(idle), total));
    }
    entries
}

fn network_bytes() -> (u64, u64) {
    let mut rx = 0u64;
    let mut tx = 0u64;
    for line in read_str("/proc/net/dev").lines().skip(2) {
        if let Some((name, rest)) = line.split_once(':') {
            if name.trim() == "lo" {
                continue;
            }
            let fields: Vec<&str> = rest.split_whitespace().collect();
            if fields.len() >= 9 {
                rx += fields[0].parse::<u64>().unwrap_or(0);
                tx += fields[8].parse::<u64>().unwrap_or(0);
            }
        }
    }
    (rx, tx)
}

fn memory_json() -> String {
    let mut mem_total = 0u64;
    let mut mem_avail = 0u64;
    let mut swap_total = 0u64;
    let mut swap_free = 0u64;

    for line in read_str("/proc/meminfo").lines() {
        if let Some((k, rest)) = line.split_once(':') {
            let val = rest
                .split_whitespace()
                .next()
                .and_then(|v| v.parse::<u64>().ok())
                .unwrap_or(0)
                * 1024;
            match k.trim() {
                "MemTotal" => mem_total = val,
                "MemAvailable" => mem_avail = val,
                "SwapTotal" => swap_total = val,
                "SwapFree" => swap_free = val,
                _ => {}
            }
        }
    }
    let used = mem_total.saturating_sub(mem_avail);
    let swap_used = swap_total.saturating_sub(swap_free);
    format!(
        "{{\"total\":{},\"used\":{},\"swapTotal\":{},\"swapUsed\":{}}}",
        mem_total, used, swap_total, swap_used
    )
}

fn disks() -> Vec<DiskEntry> {
    let out = Command::new("df")
        .args(["-B1", "--output=target,size,used,fstype"])
        .output();
    let Ok(out) = out else {
        return Vec::new();
    };
    let stdout = String::from_utf8_lossy(&out.stdout);
    let skip = ["tmpfs", "devtmpfs", "squashfs", "overlay", "efivarfs", "ramfs"];
    let mut entries = Vec::new();
    for line in stdout.lines().skip(1) {
        let fields: Vec<&str> = line.split_whitespace().collect();
        if fields.len() < 4 {
            continue;
        }
        let (target, size_s, used_s, fstype) = (fields[0], fields[1], fields[2], fields[3]);
        if skip.contains(&fstype) {
            continue;
        }
        let Ok(total) = size_s.parse::<u64>() else {
            continue;
        };
        let Ok(used) = used_s.parse::<u64>() else {
            continue;
        };
        if total == 0 {
            continue;
        }
        entries.push(DiskEntry {
            target: target.to_string(),
            total,
            used,
        });
    }
    entries.sort_by(|a, b| b.total.cmp(&a.total));
    entries.truncate(4);
    entries
}

fn temperature() -> Option<TempEntry> {
    let mut best: Option<TempEntry> = None;
    let Ok(hwmons) = fs::read_dir("/sys/class/hwmon") else {
        return None;
    };
    for hw in hwmons.flatten() {
        let hw_path = hw.path();
        let Ok(files) = fs::read_dir(&hw_path) else {
            continue;
        };
        let hw_name = read_str(hw_path.join("name")).trim().to_string();
        for f in files.flatten() {
            let fname = f.file_name();
            let fname_s = fname.to_string_lossy();
            if !fname_s.starts_with("temp") || !fname_s.ends_with("_input") {
                continue;
            }
            let raw = read_str(f.path()).trim().parse::<i64>().ok();
            let Some(milli) = raw else {
                continue;
            };
            let c = (milli as f64) / 1000.0;
            if !(5.0..125.0).contains(&c) {
                continue;
            }
            let label_file = fname_s.replace("_input", "_label");
            let mut label = read_str(hw_path.join(label_file)).trim().to_string();
            if label.is_empty() {
                label = hw_name.clone();
            }
            let rounded = (c * 10.0).round() / 10.0;
            if best.as_ref().map_or(true, |b| rounded > b.celsius) {
                best = Some(TempEntry {
                    celsius: rounded,
                    label,
                });
            }
        }
    }
    best
}

fn slow_readings() -> SlowReadings {
    SlowReadings {
        disks: disks(),
        temperature: temperature(),
    }
}

fn cpu_model() -> String {
    for line in read_str("/proc/cpuinfo").lines() {
        if line.starts_with("model name") {
            if let Some((_, v)) = line.split_once(':') {
                return v.trim().to_string();
            }
        }
    }
    String::new()
}

fn format_report(
    span_s: f64,
    first_cpu: &[(u64, u64)],
    second_cpu: &[(u64, u64)],
    first_net: (u64, u64),
    second_net: (u64, u64),
    slow: &SlowReadings,
    model_cached: &str,
) -> String {
    let mut usages = Vec::with_capacity(second_cpu.len());
    for ((b_a, t_a), (b_b, t_b)) in first_cpu.iter().zip(second_cpu.iter()) {
        let jiffies = t_b.saturating_sub(*t_a);
        let pct = if jiffies > 0 {
            (((b_b.saturating_sub(*b_a)) as f64 / (jiffies as f64)) * 1000.0).round() / 10.0
        } else {
            0.0
        };
        usages.push(pct);
    }
    let total_cpu = usages.first().copied().unwrap_or(0.0);
    let cores_str = usages
        .iter()
        .skip(1)
        .map(|v| format!("{:.1}", v))
        .collect::<Vec<_>>()
        .join(",");

    let load_raw = read_str("/proc/loadavg");
    let loads: Vec<f64> = load_raw
        .split_whitespace()
        .take(3)
        .filter_map(|s| s.parse::<f64>().ok())
        .collect();
    let (l0, l1, l2) = if loads.len() == 3 {
        (loads[0], loads[1], loads[2])
    } else {
        (0.0, 0.0, 0.0)
    };

    let uptime_s = read_str("/proc/uptime")
        .split_whitespace()
        .next()
        .and_then(|s| s.parse::<f64>().ok())
        .unwrap_or(0.0) as u64;

    let span = span_s.max(1e-6);
    let down = ((second_net.0.saturating_sub(first_net.0)) as f64 / span) as u64;
    let up = ((second_net.1.saturating_sub(first_net.1)) as f64 / span) as u64;

    let disks_json = slow
        .disks
        .iter()
        .map(|d| {
            format!(
                "{{\"target\":{},\"total\":{},\"used\":{}}}",
                json_escape(&d.target),
                d.total,
                d.used
            )
        })
        .collect::<Vec<_>>()
        .join(",");

    let temp_json = match &slow.temperature {
        Some(t) => format!(
            "{{\"celsius\":{:.1},\"label\":{}}}",
            t.celsius,
            json_escape(&t.label)
        ),
        None => "null".to_string(),
    };

    format!(
        "{{\"cpu\":{{\"total\":{:.1},\"cores\":[{}],\"model\":{},\"load\":[{},{},{}]}},\"memory\":{},\"disks\":[{}],\"network\":{{\"down\":{},\"up\":{}}},\"temperature\":{},\"uptime\":{}}}",
        total_cpu,
        cores_str,
        json_escape(model_cached),
        l0,
        l1,
        l2,
        memory_json(),
        disks_json,
        down,
        up,
        temp_json,
        uptime_s
    )
}

/// Checks if any real audio stream (music, browser, game, or TTS) is actively playing.
/// Excludes idle PipeWire loopback/echo-cancel and AnidWakeword idle stream.
fn is_real_audio_playing() -> bool {
    // 1. Check if Anid TTS is speaking via runtime state file
    if let Ok(rt) = std::env::var("XDG_RUNTIME_DIR") {
        let st = read_str(Path::new(&rt).join("anid-state.json"));
        if st.contains("\"phase\": \"speaking\"") || st.contains("\"phase\":\"speaking\"") {
            return true;
        }
    }
    // 2. Check MPRIS players via playerctl
    if let Ok(out) = Command::new("playerctl").args(["-a", "status"]).output() {
        let s = String::from_utf8_lossy(&out.stdout);
        if s.lines().any(|l| l.trim().eq_ignore_ascii_case("Playing")) {
            return true;
        }
    }
    // 3. Check pactl sink-inputs for any uncorked non-system/non-idle stream
    if let Ok(out) = Command::new("pactl").args(["list", "sink-inputs"]).output() {
        let s = String::from_utf8_lossy(&out.stdout);
        let mut corked = false;
        let mut node_name = String::new();
        let mut app_name = String::new();
        for line in s.lines() {
            let t = line.trim();
            if t.starts_with("Sink Input #") {
                if !node_name.is_empty() && !corked {
                    let low_n = node_name.to_lowercase();
                    let low_a = app_name.to_lowercase();
                    // Spotify keeps its stream uncorked when paused; playerctl above already caught Spotify Playing
                    let is_idle_bg = low_n.contains("echo-cancel")
                        || low_n.contains("jamesdsp")
                        || low_a.contains("anidwakeword")
                        || low_n.contains("spotify")
                        || low_a.contains("spotify");
                    if !is_idle_bg {
                        return true;
                    }
                }
                corked = false;
                node_name.clear();
                app_name.clear();
            } else if t.starts_with("Corked:") {
                corked = t.contains("yes");
            } else if t.starts_with("node.name =") {
                node_name = t.to_string();
            } else if t.starts_with("application.name =") {
                app_name = t.to_string();
            }
        }
        if !node_name.is_empty() && !corked {
            let low_n = node_name.to_lowercase();
            let low_a = app_name.to_lowercase();
            let is_idle_bg = low_n.contains("echo-cancel")
                || low_n.contains("jamesdsp")
                || low_a.contains("anidwakeword")
                || low_n.contains("spotify")
                || low_a.contains("spotify");
            if !is_idle_bg {
                return true;
            }
        }
    }
    false
}

fn spicetify_service_active() -> bool {
    Command::new("systemctl")
        .args(["--user", "is-active", "--quiet", "anidos-spicetify-bridge.service"])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

pub fn run(args: &[String]) {
    let model_cached = cpu_model();
    if args.first().map(|s| s.as_str()) == Some("watch") {
        // Avoid spawning a duplicate Spicetify bridge when the systemd user unit owns it
        if !spicetify_service_active() {
            crate::spicetify::spawn_background_bridge();
        }

        let interval_s = args
            .get(1)
            .and_then(|s| s.parse::<f64>().ok())
            .unwrap_or(3.0)
            .max(0.5);
        let interval = Duration::from_secs_f64(interval_s);

        let mut before_t = Instant::now();
        let mut before_cpu = cpu_times();
        let mut before_net = network_bytes();
        let mut slow = slow_readings();
        let mut tick = 0u64;

        let stdout = io::stdout();
        loop {
            thread::sleep(interval);
            let after_t = Instant::now();
            let span = after_t.duration_since(before_t).as_secs_f64();
            let after_cpu = cpu_times();
            let after_net = network_bytes();
            tick += 1;
            if tick % SLOW_EVERY == 0 {
                slow = slow_readings();
            }

            let line = format_report(
                span,
                &before_cpu,
                &after_cpu,
                before_net,
                after_net,
                &slow,
                &model_cached,
            );
            let mut handle = stdout.lock();
            if writeln!(handle, "{}", line).is_err() || handle.flush().is_err() {
                break;
            }
            before_t = after_t;
            before_cpu = after_cpu;
            before_net = after_net;
        }
    } else {
        let before_t = Instant::now();
        let before_cpu = cpu_times();
        let before_net = network_bytes();
        let slow = slow_readings();
        thread::sleep(Duration::from_millis(SAMPLE_WINDOW_MS));
        let after_t = Instant::now();
        let span = after_t.duration_since(before_t).as_secs_f64();
        let after_cpu = cpu_times();
        let after_net = network_bytes();
        println!(
            "{}",
            format_report(
                span,
                &before_cpu,
                &after_cpu,
                before_net,
                after_net,
                &slow,
                &model_cached
            )
        );
    }
}
