// Atrium OS — Wave 2 Native Rust Shell & Widget Helpers (`anid-sysd`)
// Replaces 7 Python scripts with <5ms native Rust multi-call implementations:
//   servers.py, screentime_guard.py, monitors.py, codex_usage.py,
//   github.py, markets.py, weather.py

use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use crate::crypto::{hex_decode, hex_encode, pbkdf2_hmac_sha256};
use crate::json::{json_escape, parse_json, JsonVal};

extern "C" {
    fn getuid() -> u32;
    fn getpgid(pid: i32) -> i32;
    fn getsid(pid: i32) -> i32;
    fn kill(pid: i32, sig: i32) -> i32;
    fn killpg(pgrp: i32, sig: i32) -> i32;
    fn sysconf(name: i32) -> i64;
}

const SIGINT: i32 = 2;
const SIGTERM: i32 = 15;
const SC_CLK_TCK: i32 = 2;

fn home_dir() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into()))
}

fn state_dir() -> PathBuf {
    let base = env::var("XDG_STATE_HOME")
        .ok()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/state"));
    let p = base.join("quickshell");
    let _ = fs::create_dir_all(&p);
    p
}

fn url_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len() * 2);
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

fn curl_text(url: &str, timeout_secs: u32, fail_on_http: bool) -> Result<String, String> {
    let mut cmd = Command::new("curl");
    cmd.args(["-sS", "-L", "--max-time", &timeout_secs.to_string()]);
    if fail_on_http {
        cmd.arg("--fail");
    }
    cmd.arg(url);
    let out = cmd.output().map_err(|e| e.to_string())?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(if err.is_empty() {
            format!("no answer from {}", url)
        } else {
            err
        });
    }
    Ok(String::from_utf8_lossy(&out.stdout).to_string())
}

fn local_date_iso(day_offset: i64) -> String {
    let arg = if day_offset == 0 {
        "+%Y-%m-%d".to_string()
    } else {
        format!("{} days", day_offset)
    };
    let out = if day_offset == 0 {
        Command::new("date").arg(&arg).output()
    } else {
        Command::new("date").args(["-d", &arg, "+%Y-%m-%d"]).output()
    };
    out.ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_else(|| "1970-01-01".to_string())
}

// ── 1. SERVERS (`servers.py`) ───────────────────────────────────────────────

const PROJECT_MARKERS: &[&str] = &[
    "package.json",
    "deno.json",
    "deno.jsonc",
    "Cargo.toml",
    "go.mod",
    "pyproject.toml",
    "requirements.txt",
    "manage.py",
    "Gemfile",
    "composer.json",
    "mix.exs",
    "pom.xml",
    "build.gradle",
    "build.gradle.kts",
    ".git",
];

const INTERPRETERS: &[&str] = &["node", "nodejs", "bun", "deno", "python", "ruby", "php"];

fn kind_for_name(name: &str) -> Option<&'static str> {
    for &(prefix, kind) in &[
        ("node", "node"),
        ("nodejs", "node"),
        ("bun", "node"),
        ("deno", "deno"),
        ("python", "python"),
        ("ruby", "ruby"),
        ("php", "php"),
        ("java", "java"),
    ] {
        if name.starts_with(prefix) {
            return Some(kind);
        }
    }
    None
}

fn kind_for_marker(marker: &str) -> &'static str {
    match marker {
        "Cargo.toml" => "rust",
        "go.mod" => "go",
        "package.json" => "node",
        "pyproject.toml" | "manage.py" | "requirements.txt" => "python",
        "Gemfile" => "ruby",
        "composer.json" => "php",
        "pom.xml" | "build.gradle" | "build.gradle.kts" => "java",
        _ => "other",
    }
}

fn listening_sockets() -> Option<Vec<(i32, u16, String)>> {
    let out = Command::new("ss").args(["-Hltnp"]).output().ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let mut found = Vec::new();
    for line in text.lines() {
        let fields: Vec<&str> = line.split_whitespace().collect();
        if fields.len() < 6 || !line.contains("pid=") {
            continue;
        }
        let Some((host_raw, port_raw)) = fields[3].rsplit_once(':') else { continue };
        let Ok(port) = port_raw.parse::<u16>() else { continue };
        let host = host_raw
            .trim_start_matches('[')
            .trim_end_matches(']')
            .split('%')
            .next()
            .unwrap_or("")
            .to_string();
        let mut pids: Vec<i32> = line
            .split("pid=")
            .skip(1)
            .filter_map(|p| p.split(',').next()?.parse::<i32>().ok())
            .collect();
        pids.sort_unstable();
        if let Some(&pid) = pids.first() {
            found.push((pid, port, host));
        }
    }
    Some(found)
}

fn is_loopback(host: &str) -> bool {
    host.starts_with("127.")
        || host.starts_with("::ffff:127.")
        || host == "::1"
        || host == "localhost"
}

fn find_project(cwd: &str, home_real: &str) -> Option<(String, &'static str)> {
    let prefix = format!("{}/", home_real.trim_end_matches('/'));
    let mut path = PathBuf::from(cwd);
    loop {
        let s = path.to_string_lossy().to_string();
        if !s.starts_with(&prefix) {
            return None;
        }
        for &m in PROJECT_MARKERS {
            if path.join(m).exists() {
                return Some((s, m));
            }
        }
        if !path.pop() {
            return None;
        }
    }
}

fn is_plain_word(word: &str) -> bool {
    !word.is_empty() && word.chars().all(|c| c.is_alphabetic() && c.is_lowercase())
}

fn tool_name(script: &str) -> String {
    let parts: Vec<&str> = script.split('/').filter(|p| !p.is_empty() && *p != ".").collect();
    if let Some(idx) = parts.iter().rposition(|&p| p == "node_modules") {
        let rest = &parts[idx + 1..];
        if rest.first() == Some(&".bin") && rest.len() > 1 {
            return rest[1].to_string();
        }
        if let Some(first) = rest.first() {
            if first.starts_with('@') && rest.len() > 1 {
                return format!("{}/{}", first, rest[1]);
            }
            return (*first).to_string();
        }
    }
    Path::new(script)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or(script)
        .to_string()
}

fn runner_label(name: &str, args: &[String]) -> String {
    if INTERPRETERS.iter().any(|&i| name.starts_with(i)) {
        for (idx, arg) in args.iter().enumerate() {
            if arg == "-m" && idx + 1 < args.len() {
                let extra = args
                    .get(idx + 2)
                    .filter(|w| is_plain_word(w))
                    .map(|w| format!(" {}", w))
                    .unwrap_or_default();
                return format!("{}{}", args[idx + 1], extra);
            }
            if matches!(arg.as_str(), "run" | "serve" | "task") && name.starts_with("deno") {
                continue;
            }
            if !arg.starts_with('-') {
                let extra = args
                    .get(idx + 1)
                    .filter(|w| is_plain_word(w))
                    .map(|w| format!(" {}", w))
                    .unwrap_or_default();
                return format!("{}{}", tool_name(arg), extra);
            }
        }
        return name.to_string();
    }
    let extra = args
        .first()
        .filter(|w| is_plain_word(w))
        .map(|w| format!(" {}", w))
        .unwrap_or_default();
    format!("{}{}", name, extra)
}

fn proc_boot_time() -> u64 {
    let Ok(txt) = fs::read_to_string("/proc/stat") else { return 0 };
    for line in txt.lines() {
        if let Some(rest) = line.strip_prefix("btime ") {
            if let Ok(v) = rest.trim().parse::<u64>() {
                return v;
            }
        }
    }
    0
}

fn proc_started(pid: i32, btime: u64, clk_tck: u64) -> u64 {
    let Ok(txt) = fs::read_to_string(format!("/proc/{}/stat", pid)) else { return 0 };
    let Some((_, after)) = txt.rsplit_once(')') else { return 0 };
    let fields: Vec<&str> = after.split_whitespace().collect();
    let ticks = fields.get(19).and_then(|s| s.parse::<u64>().ok()).unwrap_or(0);
    btime + ticks / clk_tck.max(1)
}

#[derive(Clone)]
struct ServerRow {
    pid: i32,
    project: String,
    path: String,
    runner: String,
    kind: String,
    started: u64,
    port: u16,
    network: bool,
}

fn list_servers() -> Option<Vec<ServerRow>> {
    let listening = listening_sockets()?;
    let home_real = fs::canonicalize(home_dir())
        .unwrap_or_else(|_| home_dir())
        .to_string_lossy()
        .to_string();
    let uid = unsafe { getuid() };
    let btime = proc_boot_time();
    let clk = unsafe { sysconf(SC_CLK_TCK) }.max(1) as u64;

    let mut known: HashMap<i32, Option<ServerRow>> = HashMap::new();
    let mut rows: HashMap<(i32, u16), ServerRow> = HashMap::new();

    for (pid, port, host) in listening {
        let info = known.entry(pid).or_insert_with(|| {
            let meta = fs::metadata(format!("/proc/{}", pid)).ok()?;
            if meta.uid() != uid {
                return None;
            }
            let cwd_raw = fs::read_link(format!("/proc/{}/cwd", pid)).ok()?;
            let cwd = fs::canonicalize(&cwd_raw).unwrap_or(cwd_raw).to_string_lossy().to_string();
            let cmd_bytes = fs::read(format!("/proc/{}/cmdline", pid)).ok()?;
            let argv: Vec<String> = cmd_bytes
                .split(|&b| b == 0)
                .filter(|s| !s.is_empty())
                .map(|s| String::from_utf8_lossy(s).to_string())
                .collect();
            let exe = fs::read_link(format!("/proc/{}/exe", pid)).ok()?;
            let (root, marker) = find_project(&cwd, &home_real)?;
            if argv.is_empty() {
                return None;
            }
            let exe_name = exe
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or("")
                .trim_end_matches(" (deleted)")
                .to_string();
            let kind = kind_for_name(&exe_name)
                .unwrap_or_else(|| kind_for_marker(marker))
                .to_string();
            let project = Path::new(&root)
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or(&root)
                .to_string();
            let rel_path = format!("~{}", root.strip_prefix(&home_real).unwrap_or(&root));
            Some(ServerRow {
                pid,
                project,
                path: rel_path,
                runner: runner_label(&exe_name, &argv[1..]),
                kind,
                started: proc_started(pid, btime, clk),
                port: 0,
                network: false,
            })
        });
        let Some(base) = info.as_ref() else { continue };
        let entry = rows.entry((pid, port)).or_insert_with(|| {
            let mut r = base.clone();
            r.port = port;
            r
        });
        if !is_loopback(&host) {
            entry.network = true;
        }
    }

    let mut out: Vec<ServerRow> = rows.into_values().collect();
    out.sort_by_key(|r| r.port);
    Some(out)
}

fn pid_alive(pid: i32) -> bool {
    let rc = unsafe { kill(pid, 0) };
    if rc == 0 {
        return true;
    }
    let err = std::io::Error::last_os_error().raw_os_error().unwrap_or(0);
    err == 1 // EPERM means alive
}

fn wait_exit(pid: i32, secs: u64) -> bool {
    let deadline = Instant::now() + Duration::from_secs(secs);
    while Instant::now() < deadline {
        if !pid_alive(pid) {
            return true;
        }
        thread::sleep(Duration::from_millis(100));
    }
    !pid_alive(pid)
}

pub fn run_servers(args: &[String]) {
    let verb = args.first().map(|s| s.as_str()).unwrap_or("list");
    if verb == "list" {
        match list_servers() {
            None => println!("{{\"servers\":null}}"),
            Some(list) => {
                let items: Vec<String> = list
                    .iter()
                    .map(|r| {
                        format!(
                            "{{\"pid\":{},\"project\":{},\"path\":{},\"runner\":{},\"kind\":{},\"started\":{},\"port\":{},\"network\":{}}}",
                            r.pid,
                            json_escape(&r.project),
                            json_escape(&r.path),
                            json_escape(&r.runner),
                            json_escape(&r.kind),
                            r.started,
                            r.port,
                            r.network
                        )
                    })
                    .collect();
                println!("{{\"servers\":[{}]}}", items.join(","));
            }
        }
    } else if verb == "stop" && args.len() == 3 {
        let Ok(pid) = args[1].parse::<i32>() else { std::process::exit(2) };
        let Ok(port) = args[2].parse::<u16>() else { std::process::exit(2) };
        let listed = list_servers().unwrap_or_default();
        if !listed.iter().any(|r| r.pid == pid && r.port == port) {
            println!(
                "{{\"error\":{}}}",
                json_escape(&format!("nothing of yours is listening on {} any more", port))
            );
            return;
        }
        let group = unsafe { getpgid(pid) };
        let sid = unsafe { getsid(pid) };
        let my_group = unsafe { getpgid(0) };
        let rc = if group > 0 && group != sid && group != my_group {
            unsafe { killpg(group, SIGINT) }
        } else {
            unsafe { kill(pid, SIGINT) }
        };
        if rc != 0 {
            let err = std::io::Error::last_os_error();
            if err.raw_os_error() == Some(3) {
                println!("{{\"stopped\":true}}");
            } else {
                println!("{{\"error\":{}}}", json_escape(&err.to_string()));
            }
            return;
        }
        if !wait_exit(pid, 3) {
            unsafe {
                kill(pid, SIGTERM);
            }
        }
        println!("{{\"stopped\":{}}}", wait_exit(pid, 2));
    } else {
        eprintln!("Usage: servers.py list | stop PID PORT");
        std::process::exit(2);
    }
}

// ── 2. SCREENTIME GUARD (`screentime_guard.py`) ─────────────────────────────

#[derive(Clone)]
struct GuardRule {
    name: String,
    wm_class: String,
    icon: String,
    disabled: bool,
    daily_limit_minutes: i64,
    bypass_until: f64,
}

struct GuardConfig {
    enabled: bool,
    pin_hash: String,
    salt: String,
    rules: BTreeMap<String, GuardRule>,
}

fn guard_path() -> PathBuf {
    state_dir().join("screentime-guard.json")
}

fn hash_pin(pin: &str, salt_hex: &str) -> Option<String> {
    let salt = hex_decode(salt_hex)?;
    let digest = pbkdf2_hmac_sha256(pin.as_bytes(), &salt, 120_000);
    Some(hex_encode(&digest))
}

fn const_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (&x, &y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

fn verify_pin(cfg: &GuardConfig, pin: &str) -> bool {
    if cfg.pin_hash.is_empty() || cfg.salt.is_empty() || pin.is_empty() {
        return false;
    }
    let Some(calc) = hash_pin(pin, &cfg.salt) else { return false };
    const_time_eq(calc.as_bytes(), cfg.pin_hash.as_bytes())
}

fn load_guard_config() -> GuardConfig {
    let mut cfg = GuardConfig {
        enabled: false,
        pin_hash: String::new(),
        salt: String::new(),
        rules: BTreeMap::new(),
    };
    let Ok(txt) = fs::read_to_string(guard_path()) else { return cfg };
    let Some(val) = parse_json(&txt) else { return cfg };
    cfg.enabled = val.get("enabled").and_then(|v| v.as_bool()).unwrap_or(false);
    cfg.pin_hash = val.get("pinHash").and_then(|v| v.as_str()).unwrap_or("").to_string();
    cfg.salt = val.get("salt").and_then(|v| v.as_str()).unwrap_or("").to_string();
    if let Some(JsonVal::Obj(map)) = val.get("rules") {
        for (k, v) in map {
            let wm_default = k.replace(".desktop", "");
            cfg.rules.insert(
                k.clone(),
                GuardRule {
                    name: v.get("name").and_then(|x| x.as_str()).unwrap_or(k).to_string(),
                    wm_class: v
                        .get("wmClass")
                        .and_then(|x| x.as_str())
                        .filter(|s| !s.is_empty())
                        .unwrap_or(&wm_default)
                        .to_lowercase(),
                    icon: v.get("icon").and_then(|x| x.as_str()).unwrap_or("").to_string(),
                    disabled: v.get("disabled").and_then(|x| x.as_bool()).unwrap_or(false),
                    daily_limit_minutes: v
                        .get("dailyLimitMinutes")
                        .and_then(|x| x.as_f64())
                        .unwrap_or(0.0) as i64,
                    bypass_until: v.get("bypassUntil").and_then(|x| x.as_f64()).unwrap_or(0.0),
                },
            );
        }
    }
    cfg
}

fn save_guard_config(cfg: &GuardConfig) {
    let p = guard_path();
    let tmp = PathBuf::from(format!("{}.tmp", p.display()));
    let rules_json: Vec<String> = cfg
        .rules
        .iter()
        .map(|(k, r)| {
            format!(
                "{}:{{\"name\":{},\"wmClass\":{},\"icon\":{},\"disabled\":{},\"dailyLimitMinutes\":{},\"bypassUntil\":{}}}",
                json_escape(k),
                json_escape(&r.name),
                json_escape(&r.wm_class),
                json_escape(&r.icon),
                r.disabled,
                r.daily_limit_minutes,
                r.bypass_until
            )
        })
        .collect();
    let body = format!(
        "{{\n  \"enabled\": {},\n  \"pinHash\": {},\n  \"salt\": {},\n  \"rules\": {{{}}}\n}}\n",
        cfg.enabled,
        json_escape(&cfg.pin_hash),
        json_escape(&cfg.salt),
        rules_json.join(",")
    );
    if fs::write(&tmp, body).is_ok() {
        let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600));
        let _ = fs::rename(&tmp, &p);
    }
}

fn today_usage_by_class() -> HashMap<String, i64> {
    let mut usage = HashMap::new();
    let today = local_date_iso(0);
    let tsv = state_dir().join("screentime").join(format!("{}.tsv", today));
    let Ok(txt) = fs::read_to_string(tsv) else { return usage };
    for line in txt.lines() {
        let parts: Vec<&str> = line.split('\t').collect();
        if parts.len() >= 4 && parts[0] == "s" {
            let Ok(start) = parts[1].parse::<f64>() else { continue };
            let Ok(end) = parts[2].parse::<f64>() else { continue };
            let dur = ((end - start) as i64).max(0);
            let cls = parts[3].trim().to_lowercase();
            if !cls.is_empty() {
                *usage.entry(cls).or_insert(0) += dur;
            }
        }
    }
    usage
}

fn guard_public_status(cfg: &GuardConfig) -> String {
    let usage = today_usage_by_class();
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0);
    let mut rules_out = Vec::new();
    for (k, r) in &cfg.rules {
        let wm = if r.wm_class.is_empty() {
            k.replace(".desktop", "").to_lowercase()
        } else {
            r.wm_class.to_lowercase()
        };
        let used = *usage.get(&wm).unwrap_or(&0);
        let limit_sec = if r.daily_limit_minutes > 0 {
            r.daily_limit_minutes * 60
        } else {
            0
        };
        let bypassed = r.bypass_until > now;
        let blocked =
            cfg.enabled && !bypassed && (r.disabled || (limit_sec > 0 && used >= limit_sec));
        let remaining = if limit_sec > 0 {
            (limit_sec - used).max(0)
        } else {
            -1
        };
        let bypass_val = if bypassed { r.bypass_until } else { 0.0 };
        rules_out.push(format!(
            "{}:{{\"id\":{},\"name\":{},\"wmClass\":{},\"icon\":{},\"disabled\":{},\"dailyLimitMinutes\":{},\"usedSeconds\":{},\"remainingSeconds\":{},\"bypassUntil\":{},\"blocked\":{}}}",
            json_escape(k),
            json_escape(k),
            json_escape(if r.name.is_empty() { k } else { &r.name }),
            json_escape(&wm),
            json_escape(&r.icon),
            r.disabled,
            r.daily_limit_minutes,
            used,
            remaining,
            bypass_val,
            blocked
        ));
    }
    format!(
        "{{\"ok\":true,\"enabled\":{},\"hasPasscode\":{},\"rules\":{{{}}}}}",
        cfg.enabled,
        !cfg.pin_hash.is_empty(),
        rules_out.join(",")
    )
}

fn get_flag<'a>(args: &'a [String], name: &str) -> Option<&'a str> {
    for i in 0..args.len() {
        if args[i] == name {
            return args.get(i + 1).map(|s| s.as_str());
        }
        let pref = format!("{}=", name);
        if let Some(v) = args[i].strip_prefix(&pref) {
            return Some(v);
        }
    }
    None
}

fn random_hex_16() -> String {
    let mut buf = [0u8; 16];
    if let Ok(mut f) = File::open("/dev/urandom") {
        let _ = f.read_exact(&mut buf);
    }
    hex_encode(&buf)
}

pub fn run_screentime_guard(args: &[String]) {
    let Some(cmd) = args.first().map(|s| s.as_str()) else {
        eprintln!("Usage: screentime_guard.py <status|verify|set-passcode|reset-admin|set-enabled|set-rule|remove-rule|bypass>");
        std::process::exit(2);
    };
    let rest = &args[1..];
    let mut cfg = load_guard_config();

    match cmd {
        "status" => {
            println!("{}", guard_public_status(&cfg));
        }
        "verify" => {
            let pin = get_flag(rest, "--pin").unwrap_or("");
            let ok = verify_pin(&cfg, pin);
            let err = if ok { "" } else { "Incorrect Screen Time passcode" };
            println!("{{\"ok\":{},\"error\":{}}}", ok, json_escape(err));
            if !ok {
                std::process::exit(1);
            }
        }
        "set-passcode" => {
            let new_pin = get_flag(rest, "--new-pin").unwrap_or("");
            let old_pin = get_flag(rest, "--old-pin").unwrap_or("");
            if !cfg.pin_hash.is_empty() && !verify_pin(&cfg, old_pin) {
                println!("{{\"ok\":false,\"error\":\"Current Screen Time passcode is incorrect\"}}");
                std::process::exit(1);
            }
            if new_pin.chars().count() < 4 {
                println!("{{\"ok\":false,\"error\":\"Passcode must be at least 4 characters\"}}");
                std::process::exit(1);
            }
            let salt = random_hex_16();
            cfg.pin_hash = hash_pin(new_pin, &salt).unwrap_or_default();
            cfg.salt = salt;
            save_guard_config(&cfg);
            println!("{}", guard_public_status(&cfg));
        }
        "reset-admin" => {
            cfg.pin_hash.clear();
            cfg.salt.clear();
            cfg.enabled = false;
            save_guard_config(&cfg);
            println!("{}", guard_public_status(&cfg));
        }
        "set-enabled" | "set-rule" | "remove-rule" | "bypass" => {
            let pin = get_flag(rest, "--pin").unwrap_or("");
            if !cfg.pin_hash.is_empty() && !verify_pin(&cfg, pin) {
                println!("{{\"ok\":false,\"error\":\"Incorrect Screen Time passcode\"}}");
                std::process::exit(1);
            }
            match cmd {
                "set-enabled" => {
                    let en = get_flag(rest, "--enabled").unwrap_or("");
                    cfg.enabled = matches!(en, "1" | "true" | "yes");
                    save_guard_config(&cfg);
                }
                "set-rule" => {
                    let id = get_flag(rest, "--id").unwrap_or("").to_string();
                    let name = get_flag(rest, "--name").unwrap_or("");
                    let wm = get_flag(rest, "--wmclass").unwrap_or("");
                    let disabled = matches!(get_flag(rest, "--disabled").unwrap_or(""), "1" | "true" | "yes");
                    let limit = get_flag(rest, "--limit")
                        .and_then(|s| s.parse::<i64>().ok())
                        .unwrap_or(0)
                        .max(0);
                    let icon = get_flag(rest, "--icon").unwrap_or("");
                    let existing = cfg.rules.get(&id).cloned();
                    let rule = GuardRule {
                        name: if !name.is_empty() {
                            name.to_string()
                        } else {
                            existing
                                .as_ref()
                                .map(|e| e.name.clone())
                                .filter(|s| !s.is_empty())
                                .unwrap_or_else(|| id.clone())
                        },
                        wm_class: if !wm.is_empty() {
                            wm.to_lowercase()
                        } else {
                            existing
                                .as_ref()
                                .map(|e| e.wm_class.clone())
                                .filter(|s| !s.is_empty())
                                .unwrap_or_else(|| id.replace(".desktop", "").to_lowercase())
                        },
                        icon: if !icon.is_empty() {
                            icon.to_string()
                        } else {
                            existing.as_ref().map(|e| e.icon.clone()).unwrap_or_default()
                        },
                        disabled,
                        daily_limit_minutes: limit,
                        bypass_until: existing.map(|e| e.bypass_until).unwrap_or(0.0),
                    };
                    cfg.rules.insert(id, rule);
                    save_guard_config(&cfg);
                }
                "remove-rule" => {
                    if let Some(id) = get_flag(rest, "--id") {
                        cfg.rules.remove(id);
                        save_guard_config(&cfg);
                    }
                }
                "bypass" => {
                    let id = get_flag(rest, "--id").unwrap_or("");
                    let mins = get_flag(rest, "--minutes")
                        .and_then(|s| s.parse::<i64>().ok())
                        .unwrap_or(0);
                    if let Some(rule) = cfg.rules.get_mut(id) {
                        let now = SystemTime::now()
                            .duration_since(UNIX_EPOCH)
                            .map(|d| d.as_secs_f64())
                            .unwrap_or(0.0);
                        if mins < 0 {
                            let tomorrow = Command::new("date")
                                .args(["-d", "tomorrow 00:00:00", "+%s"])
                                .output()
                                .ok()
                                .and_then(|o| {
                                    String::from_utf8_lossy(&o.stdout).trim().parse::<f64>().ok()
                                })
                                .unwrap_or(now + 86400.0);
                            rule.bypass_until = tomorrow;
                        } else {
                            rule.bypass_until = now + (mins as f64) * 60.0;
                        }
                        save_guard_config(&cfg);
                    }
                }
                _ => {}
            }
            println!("{}", guard_public_status(&cfg));
        }
        _ => {
            eprintln!("Unknown command: {}", cmd);
            std::process::exit(2);
        }
    }
}

// ── 3. MONITORS (`monitors.py`) ─────────────────────────────────────────────

fn valid_output_str(s: &str) -> bool {
    let body = s.strip_prefix("desc:").unwrap_or(s);
    !body.is_empty()
        && body.len() <= 256
        && body.bytes().all(|b| {
            b.is_ascii_alphanumeric()
                || matches!(
                    b,
                    b' ' | b'.' | b'_' | b',' | b':' | b'+' | b'(' | b')' | b'[' | b']' | b'/' | b'#' | b'-'
                )
        })
}

fn valid_mode_str(s: &str) -> bool {
    if matches!(s, "preferred" | "highres" | "highrr" | "maxwidth") {
        return true;
    }
    let (res, hz) = match s.split_once('@') {
        Some((r, h)) => (r, Some(h)),
        None => (s, None),
    };
    let Some((w, h)) = res.split_once('x') else { return false };
    if w.is_empty() || w.len() > 5 || !w.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    if h.is_empty() || h.len() > 5 || !h.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    if let Some(rate) = hz {
        let mut parts = rate.split('.');
        let int_p = parts.next().unwrap_or("");
        let frac_p = parts.next();
        if parts.next().is_some()
            || int_p.is_empty()
            || int_p.len() > 4
            || !int_p.bytes().all(|b| b.is_ascii_digit())
        {
            return false;
        }
        if let Some(fp) = frac_p {
            if fp.is_empty() || fp.len() > 3 || !fp.bytes().all(|b| b.is_ascii_digit()) {
                return false;
            }
        }
    }
    true
}

fn valid_position_str(s: &str) -> bool {
    if matches!(s, "auto" | "auto-left" | "auto-right" | "auto-up" | "auto-down") {
        return true;
    }
    let Some((x, y)) = s.split_once('x') else { return false };
    let check_num = |n: &str| {
        let d = n.strip_prefix('-').unwrap_or(n);
        !d.is_empty() && d.len() <= 5 && d.bytes().all(|b| b.is_ascii_digit())
    };
    check_num(x) && check_num(y)
}

fn monitor_literal_for(field: &str, val: &JsonVal) -> Option<String> {
    match field {
        "disabled" => match val {
            JsonVal::Bool(b) => Some(if *b { "true" } else { "false" }.to_string()),
            _ => None,
        },
        "transform" => match val {
            JsonVal::Num(n) if *n >= 0.0 && *n <= 7.0 && n.fract() == 0.0 => {
                Some((*n as i64).to_string())
            }
            _ => None,
        },
        "vrr" => match val {
            JsonVal::Num(n) if *n >= 0.0 && *n <= 3.0 && n.fract() == 0.0 => {
                Some((*n as i64).to_string())
            }
            _ => None,
        },
        "bitdepth" => match val {
            JsonVal::Num(n) if (*n == 8.0 || *n == 10.0) => Some((*n as i64).to_string()),
            _ => None,
        },
        "scale" => match val {
            JsonVal::Num(n) if *n >= 0.1 && *n <= 10.0 => {
                let s = format!("{}", n);
                Some(s)
            }
            JsonVal::Str(s) if s == "auto" => Some("\"auto\"".to_string()),
            _ => None,
        },
        "output" | "mirror" => {
            let s = match val {
                JsonVal::Str(s) => s.clone(),
                _ => return None,
            };
            if valid_output_str(&s) {
                Some(format!("\"{}\"", s))
            } else {
                None
            }
        }
        "mode" => {
            let s = val.as_str()?;
            if valid_mode_str(s) {
                Some(format!("\"{}\"", s))
            } else {
                None
            }
        }
        "position" => {
            let s = val.as_str()?;
            if valid_position_str(s) {
                Some(format!("\"{}\"", s))
            } else {
                None
            }
        }
        _ => None,
    }
}

fn monitor_rule_chunk(rule: &JsonVal) -> Option<String> {
    let JsonVal::Obj(map) = rule else { return None };
    if !map.contains_key("output") {
        return None;
    }
    const ORDER: &[&str] = &[
        "output",
        "disabled",
        "mode",
        "position",
        "scale",
        "transform",
        "mirror",
        "vrr",
        "bitdepth",
    ];
    for k in map.keys() {
        if !ORDER.contains(&k.as_str()) {
            return None;
        }
    }
    let mut pairs = Vec::new();
    for &field in ORDER {
        if let Some(v) = map.get(field) {
            let lit = monitor_literal_for(field, v)?;
            pairs.push(format!("{} = {}", field, lit));
        }
    }
    Some(format!("hl.monitor({{ {} }})", pairs.join(", ")))
}

fn round_decimals(v: f64, places: i32) -> f64 {
    let mult = 10f64.powi(places);
    (v * mult).round() / mult
}

fn read_monitors_json() -> String {
    let Ok(out) = Command::new("hyprctl").args(["monitors", "all", "-j"]).output() else {
        return "[]".into();
    };
    if !out.status.success() {
        return "[]".into();
    }
    let Some(JsonVal::Arr(items)) = parse_json(&String::from_utf8_lossy(&out.stdout)) else {
        return "[]".into();
    };
    let mut id_names: HashMap<String, String> = HashMap::new();
    for m in &items {
        let id = m.get("id").and_then(|v| v.as_f64()).map(|n| (n as i64).to_string()).unwrap_or_default();
        let name = m.get("name").and_then(|v| v.as_str()).unwrap_or("none").to_string();
        id_names.insert(id, name);
    }

    let mut out_items = Vec::new();
    for m in &items {
        if !matches!(m, JsonVal::Obj(_)) {
            continue;
        }
        let mut seen_modes: HashMap<String, (i64, i64, f64)> = HashMap::new();
        if let Some(avail) = m.get("availableModes").and_then(|v| v.as_arr()) {
            for entry in avail {
                let s = entry.as_str().unwrap_or("").trim();
                let Some((res, hz_raw)) = s.split_once('@') else { continue };
                let Some(hz_s) = hz_raw.strip_suffix("Hz") else { continue };
                let Some((ws, hs)) = res.split_once('x') else { continue };
                let (Ok(w), Ok(h), Ok(r)) = (ws.parse::<i64>(), hs.parse::<i64>(), hz_s.parse::<f64>()) else {
                    continue;
                };
                let refresh = round_decimals(r, 2);
                let mode_name = format!("{}x{}@{:.2}", w, h, refresh);
                seen_modes.entry(mode_name).or_insert((w, h, refresh));
            }
        }
        let mut modes: Vec<(String, i64, i64, f64)> = seen_modes
            .into_iter()
            .map(|(k, (w, h, r))| (k, w, h, r))
            .collect();
        modes.sort_by(|a, b| {
            (b.1 * b.2)
                .cmp(&(a.1 * a.2))
                .then_with(|| b.3.partial_cmp(&a.3).unwrap_or(std::cmp::Ordering::Equal))
        });

        let mut grouped: HashMap<(i64, i64), Vec<f64>> = HashMap::new();
        for &(_, w, h, r) in &modes {
            grouped.entry((w, h)).or_default().push(r);
        }
        let mut res_groups: Vec<((i64, i64), Vec<f64>)> = grouped.into_iter().collect();
        res_groups.sort_by(|a, b| (b.0 .0 * b.0 .1).cmp(&(a.0 .0 * a.0 .1)));
        let resolutions_json: Vec<String> = res_groups
            .into_iter()
            .map(|((w, h), mut rates)| {
                rates.sort_by(|a, b| b.partial_cmp(a).unwrap_or(std::cmp::Ordering::Equal));
                let rs: Vec<String> = rates.iter().map(|r| format!("{}", r)).collect();
                format!("{{\"width\":{},\"height\":{},\"refreshes\":[{}]}}", w, h, rs.join(","))
            })
            .collect();
        let modes_json: Vec<String> = modes
            .iter()
            .map(|(name, w, h, r)| {
                format!(
                    "{{\"mode\":{},\"width\":{},\"height\":{},\"refresh\":{}}}",
                    json_escape(name),
                    w,
                    h,
                    r
                )
            })
            .collect();

        let width = m.get("width").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let height = m.get("height").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let refresh = round_decimals(m.get("refreshRate").and_then(|v| v.as_f64()).unwrap_or(0.0), 2);
        let x = m.get("x").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let y = m.get("y").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let mode_cur = if width > 0 && height > 0 {
            format!("{}x{}@{:.2}", width, height, refresh)
        } else {
            "preferred".to_string()
        };
        let scale = round_decimals(m.get("scale").and_then(|v| v.as_f64()).unwrap_or(1.0), 3);
        let transform = m.get("transform").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let vrr = match m.get("vrr") {
            Some(JsonVal::Bool(true)) => 1,
            Some(JsonVal::Num(n)) if *n != 0.0 => 1,
            _ => 0,
        };
        let mirror_key = match m.get("mirrorOf") {
            Some(JsonVal::Str(s)) => s.clone(),
            Some(JsonVal::Num(n)) => (*n as i64).to_string(),
            _ => String::new(),
        };
        let mirror = id_names.get(&mirror_key).map(|s| s.as_str()).unwrap_or("none");
        let disabled = m.get("disabled").and_then(|v| v.as_bool()).unwrap_or(false);
        let dpms = m.get("dpmsStatus").and_then(|v| v.as_bool()).unwrap_or(true);
        let workspace = m
            .get("activeWorkspace")
            .and_then(|w| w.get("id"))
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0) as i64;
        let focused = m.get("focused").and_then(|v| v.as_bool()).unwrap_or(false);

        out_items.push(format!(
            "{{\"name\":{},\"description\":{},\"make\":{},\"model\":{},\"serial\":{},\"x\":{},\"y\":{},\"width\":{},\"height\":{},\"refresh\":{},\"mode\":{},\"position\":{},\"scale\":{},\"transform\":{},\"vrr\":{},\"mirror\":{},\"disabled\":{},\"dpms\":{},\"workspace\":{},\"focused\":{},\"modes\":[{}],\"resolutions\":[{}]}}",
            json_escape(m.get("name").and_then(|v| v.as_str()).unwrap_or("")),
            json_escape(m.get("description").and_then(|v| v.as_str()).unwrap_or("")),
            json_escape(m.get("make").and_then(|v| v.as_str()).unwrap_or("")),
            json_escape(m.get("model").and_then(|v| v.as_str()).unwrap_or("")),
            json_escape(m.get("serial").and_then(|v| v.as_str()).unwrap_or("")),
            x,
            y,
            width,
            height,
            refresh,
            json_escape(&mode_cur),
            json_escape(&format!("{}x{}", x, y)),
            scale,
            transform,
            vrr,
            json_escape(mirror),
            disabled,
            dpms,
            workspace,
            focused,
            modes_json.join(","),
            resolutions_json.join(",")
        ));
    }
    format!("[{}]", out_items.join(","))
}

pub fn run_monitors(args: &[String]) {
    let action = args.first().map(|s| s.as_str()).unwrap_or("get");
    if action == "get" {
        println!("{}", read_monitors_json());
    } else if action == "apply" {
        let Some(raw) = args.get(1) else {
            eprintln!("Usage: monitors.py apply <json array of rules>");
            std::process::exit(1);
        };
        let Some(JsonVal::Arr(rules)) = parse_json(raw) else {
            eprintln!("apply takes a JSON array of monitor rules");
            std::process::exit(1);
        };
        let lighting = rules
            .iter()
            .any(|r| r.get("disabled").and_then(|v| v.as_bool()) == Some(false));
        let darkening = rules
            .iter()
            .any(|r| r.get("disabled").and_then(|v| v.as_bool()) == Some(true));
        let first_off = !(lighting && darkening);

        let mut indexed: Vec<(usize, &JsonVal)> = rules.iter().enumerate().collect();
        indexed.sort_by_key(|(idx, r)| {
            let off = r.get("disabled").and_then(|v| v.as_bool()) == Some(true);
            let rank = if first_off {
                if off { 0 } else { 1 }
            } else if off {
                1
            } else {
                0
            };
            (rank, *idx)
        });

        let mut chunks = Vec::new();
        for (_, r) in indexed {
            let Some(chunk) = monitor_rule_chunk(r) else {
                eprintln!("Refusing invalid monitor rule");
                std::process::exit(1);
            };
            chunks.push(chunk);
        }
        if chunks.is_empty() {
            return;
        }
        let joined = chunks.join(" ");
        match Command::new("hyprctl").args(["eval", &joined]).output() {
            Ok(o) if o.status.success() && String::from_utf8_lossy(&o.stdout).trim() == "ok" => {}
            Ok(o) => {
                eprintln!("{}", String::from_utf8_lossy(&o.stdout).trim());
                std::process::exit(1);
            }
            Err(_) => {
                eprintln!("hyprctl is not here");
                std::process::exit(1);
            }
        }
    } else {
        eprintln!("Usage: monitors.py get | apply <json array of rules>");
        std::process::exit(1);
    }
}

// ── 4. CODEX USAGE (`codex_usage.py`) ───────────────────────────────────────

fn collect_rollouts(dir: &Path, out: &mut Vec<(u64, PathBuf)>) {
    let Ok(rd) = fs::read_dir(dir) else { return };
    for entry in rd.flatten() {
        let p = entry.path();
        if p.is_dir() {
            collect_rollouts(&p, out);
        } else if let Some(name) = p.file_name().and_then(|n| n.to_str()) {
            if name.starts_with("rollout-") && name.ends_with(".jsonl") {
                let mtime = entry
                    .metadata()
                    .ok()
                    .and_then(|m| m.modified().ok())
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_secs())
                    .unwrap_or(0);
                out.push((mtime, p));
            }
        }
    }
}

fn parse_iso_utc(ts: &str) -> Option<i64> {
    if ts.len() < 19 {
        return None;
    }
    let clean = format!("{}Z", &ts[..19]);
    let out = Command::new("date").args(["-u", "-d", &clean, "+%s"]).output().ok()?;
    if !out.status.success() {
        return None;
    }
    String::from_utf8_lossy(&out.stdout).trim().parse::<i64>().ok()
}

fn codex_window_name(minutes: i64) -> String {
    if minutes >= 40000 {
        "Month".into()
    } else if minutes >= 10080 {
        "Week".into()
    } else if minutes >= 1440 {
        format!("{} days", ((minutes as f64) / 1440.0).round() as i64)
    } else {
        format!("{} hours", ((minutes as f64) / 60.0).round() as i64)
    }
}

pub fn run_codex_usage() {
    let base = env::var("CODEX_HOME")
        .ok()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".codex"));
    let sessions = base.join("sessions");
    if !sessions.is_dir() {
        println!("{{\"available\":false}}");
        return;
    }
    let mut logs = Vec::new();
    collect_rollouts(&sessions, &mut logs);
    logs.sort_by(|a, b| b.0.cmp(&a.0));

    const TAIL: u64 = 256 * 1024;
    for (mtime, path) in logs.into_iter().take(8) {
        let Ok(mut f) = File::open(&path) else { continue };
        let size = f.metadata().map(|m| m.len()).unwrap_or(0);
        let skip = size.saturating_sub(TAIL);
        if f.seek(SeekFrom::Start(skip)).is_err() {
            continue;
        }
        let mut buf = Vec::new();
        if f.read_to_end(&mut buf).is_err() {
            continue;
        }
        let text = String::from_utf8_lossy(&buf);
        let mut lines: Vec<&str> = text.lines().collect();
        if size > TAIL && !lines.is_empty() {
            lines.remove(0);
        }
        for line in lines.into_iter().rev() {
            if !line.contains("\"rate_limits\"") {
                continue;
            }
            let Some(rec) = parse_json(line) else { continue };
            let Some(limits) = rec.get("payload").and_then(|p| p.get("rate_limits")) else { continue };
            if !matches!(limits, JsonVal::Obj(_)) {
                continue;
            }
            let observed = rec
                .get("timestamp")
                .and_then(|v| v.as_str())
                .and_then(parse_iso_utc)
                .unwrap_or(mtime as i64);
            let mut wins = Vec::new();
            for key in ["primary", "secondary"] {
                let Some(lim) = limits.get(key) else { continue };
                let Some(used) = lim.get("used_percent").and_then(|v| v.as_f64()) else { continue };
                if !(0.0..=100.0).contains(&used) {
                    continue;
                }
                let minutes = lim.get("window_minutes").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
                let resets = lim
                    .get("resets_at")
                    .and_then(|v| v.as_f64())
                    .map(|v| v as i64)
                    .unwrap_or_else(|| {
                        let secs = lim
                            .get("resets_in_seconds")
                            .and_then(|v| v.as_f64())
                            .map(|v| v as i64)
                            .unwrap_or(0);
                        if secs > 0 && observed > 0 {
                            observed + secs
                        } else {
                            0
                        }
                    });
                wins.push(format!(
                    "{{\"name\":{},\"minutes\":{},\"used\":{},\"resets\":{}}}",
                    json_escape(&codex_window_name(minutes)),
                    minutes,
                    used / 100.0,
                    resets
                ));
            }
            let plan_raw = limits.get("plan_type").and_then(|v| v.as_str()).unwrap_or("");
            let mut chars = plan_raw.chars();
            let plan = match chars.next() {
                Some(c) => format!("{}{}", c.to_uppercase(), chars.as_str()),
                None => String::new(),
            };
            println!(
                "{{\"available\":true,\"plan\":{},\"observed\":{},\"limits\":[{}]}}",
                json_escape(&plan),
                observed,
                wins.join(",")
            );
            return;
        }
    }
    println!("{{\"available\":false}}");
}

// ── 5. GITHUB (`github.py`) ─────────────────────────────────────────────────

fn parse_comma_int(s: &str) -> i64 {
    s.replace(',', "").trim().parse::<i64>().unwrap_or(0)
}

pub fn run_github(args: &[String]) {
    let user = args.join(" ").trim().trim_start_matches('@').to_string();
    if user.is_empty() {
        println!("{{\"available\":false,\"reason\":\"user\"}}");
        return;
    }
    let url = format!("https://github.com/users/{}/contributions", url_encode(&user));
    let html = match curl_text(&url, 12, false) {
        Ok(h) => h,
        Err(e) => {
            eprintln!("github failed: {}", e);
            println!("{{\"available\":false}}");
            return;
        }
    };

    // Parse tooltip counts: for="contribution-day-component-R-C" ...> (No|N) contribution
    let mut counts: HashMap<(usize, usize), i64> = HashMap::new();
    let mut pos = 0;
    let tip_needle = "for=\"contribution-day-component-";
    while let Some(idx) = html[pos..].find(tip_needle) {
        let start = pos + idx + tip_needle.len();
        pos = start;
        let Some(end_q) = html[start..].find('"') else { break };
        let rc_str = &html[start..start + end_q];
        let Some((r_s, c_s)) = rc_str.split_once('-') else { continue };
        let (Ok(r), Ok(c)) = (r_s.parse::<usize>(), c_s.parse::<usize>()) else { continue };
        let after_q = start + end_q;
        let Some(gt) = html[after_q..].find('>') else { continue };
        let body = html[after_q + gt + 1..].trim_start();
        if let Some(c_idx) = body.find(" contribution") {
            let amt = body[..c_idx].trim();
            let val = if amt == "No" { 0 } else { parse_comma_int(amt) };
            counts.insert((r, c), val);
        }
    }

    // Parse cells: data-date="YYYY-MM-DD" ... id="contribution-day-component-R-C" ... data-level="L"
    let mut cells: Vec<(String, usize, usize, i64)> = Vec::new();
    pos = 0;
    let day_needle = "data-date=\"";
    while let Some(idx) = html[pos..].find(day_needle) {
        let start = pos + idx + day_needle.len();
        pos = start;
        if start + 10 > html.len() {
            break;
        }
        let date = &html[start..start + 10];
        if !date.as_bytes().get(4).is_some_and(|&b| b == b'-') {
            continue;
        }
        let Some(tag_end) = html[start..].find('>') else { break };
        let tag = &html[start..start + tag_end];
        let Some(id_i) = tag.find("id=\"contribution-day-component-") else { continue };
        let id_rest = &tag[id_i + "id=\"contribution-day-component-".len()..];
        let Some(id_q) = id_rest.find('"') else { continue };
        let Some((r_s, c_s)) = id_rest[..id_q].split_once('-') else { continue };
        let (Ok(r), Ok(c)) = (r_s.parse::<usize>(), c_s.parse::<usize>()) else { continue };
        let Some(lv_i) = tag.find("data-level=\"") else { continue };
        let lv_rest = &tag[lv_i + "data-level=\"".len()..];
        let Some(lv_q) = lv_rest.find('"') else { continue };
        let Ok(lv) = lv_rest[..lv_q].parse::<i64>() else { continue };
        cells.push((date.to_string(), r, c, lv));
    }

    if cells.is_empty() {
        eprintln!("github: no such profile: {}", user);
        println!("{{\"available\":false,\"reason\":\"user\"}}");
        return;
    }

    let columns = cells.iter().map(|c| c.2).max().unwrap_or(0) + 1;
    let mut weeks: Vec<[Option<i64>; 7]> = vec![[None; 7]; columns];
    let mut days: Vec<(String, i64, i64)> = Vec::with_capacity(cells.len());
    for (date, r, c, lv) in cells {
        if c < columns && r < 7 {
            weeks[c][r] = Some(lv);
        }
        let cnt = *counts.get(&(r, c)).unwrap_or(&0);
        days.push((date, lv, cnt));
    }
    days.sort_by(|a, b| a.0.cmp(&b.0));

    let mut streak = 0i64;
    for (i, d) in days.iter().rev().enumerate() {
        if d.1 > 0 {
            streak += 1;
        } else if i == 0 {
            continue;
        } else {
            break;
        }
    }

    let total = html
        .find("js-contribution-activity-description")
        .and_then(|i| {
            let after = &html[i..];
            let gt = after.find('>')?;
            let rest = after[gt + 1..].trim_start();
            let digits: String = rest
                .chars()
                .take_while(|c| c.is_ascii_digit() || *c == ',')
                .collect();
            if digits.is_empty() {
                None
            } else {
                Some(parse_comma_int(&digits))
            }
        })
        .unwrap_or_else(|| days.iter().map(|d| d.2).sum());

    let today = days.last().map(|d| d.2).unwrap_or(0);
    let busiest = days.iter().map(|d| d.2).max().unwrap_or(0);
    let weeks_json: Vec<String> = weeks
        .iter()
        .map(|w| {
            let cols: Vec<String> = w
                .iter()
                .map(|cell| match cell {
                    Some(v) => v.to_string(),
                    None => "null".to_string(),
                })
                .collect();
            format!("[{}]", cols.join(","))
        })
        .collect();

    println!(
        "{{\"available\":true,\"user\":{},\"total\":{},\"streak\":{},\"today\":{},\"busiest\":{},\"weeks\":[{}],\"source\":{}}}",
        json_escape(&user),
        total,
        streak,
        today,
        busiest,
        weeks_json.join(","),
        json_escape(&format!("github.com/{}", user))
    );
}

// ── 6. MARKETS (`markets.py`) ───────────────────────────────────────────────

fn is_fiat(code: &str) -> bool {
    matches!(
        code,
        "AUD" | "BGN" | "BRL" | "CAD" | "CHF" | "CNY" | "CZK" | "DKK" | "EUR" | "GBP"
            | "HKD" | "HUF" | "IDR" | "ILS" | "INR" | "ISK" | "JPY" | "KRW" | "MXN" | "MYR"
            | "NOK" | "NZD" | "PHP" | "PLN" | "RON" | "SEK" | "SGD" | "THB" | "TRY" | "USD"
            | "ZAR"
    )
}

struct MarketReading {
    kind: &'static str,
    name: String,
    price: f64,
    change: f64,
    series: Vec<f64>,
    span: &'static str,
    period: &'static str,
}

pub fn run_markets(args: &[String]) {
    let mut pairs: Vec<(String, String)> = Vec::new();
    let mut seen: HashSet<(String, String)> = HashSet::new();
    for raw in args {
        let up = raw.trim().to_uppercase();
        if up.is_empty() {
            continue;
        }
        let (base, quote) = match up.split_once('/') {
            Some((b, q)) => (
                b.trim().to_string(),
                if q.trim().is_empty() { "USD".into() } else { q.trim().to_string() },
            ),
            None => (up, "USD".into()),
        };
        if !base.is_empty() && seen.insert((base.clone(), quote.clone())) {
            pairs.push((base, quote));
        }
    }
    if pairs.is_empty() {
        println!("{{\"available\":false,\"complete\":true,\"items\":[],\"unknown\":[]}}");
        return;
    }

    let mut readings: HashMap<(String, String), MarketReading> = HashMap::new();
    let mut unknown: Vec<String> = Vec::new();
    let mut failed = false;

    let mut coin_groups: HashMap<String, Vec<String>> = HashMap::new();
    for (b, q) in &pairs {
        if !is_fiat(b) {
            coin_groups.entry(q.clone()).or_default().push(b.clone());
        }
    }

    for (quote, bases) in coin_groups {
        let syms = bases.iter().map(|b| b.to_lowercase()).collect::<Vec<_>>().join(",");
        let url = format!(
            "https://api.coingecko.com/api/v3/coins/markets?vs_currency={}&symbols={}&sparkline=true&price_change_percentage=24h",
            url_encode(&quote.to_lowercase()),
            url_encode(&syms)
        );
        match curl_text(&url, 12, true).ok().and_then(|s| parse_json(&s)) {
            Some(JsonVal::Arr(arr)) => {
                let mut found: HashMap<String, MarketReading> = HashMap::new();
                for coin in arr {
                    let Some(price) = coin.get("current_price").and_then(|v| v.as_f64()) else { continue };
                    let sym = coin.get("symbol").and_then(|v| v.as_str()).unwrap_or("").to_uppercase();
                    if sym.is_empty() {
                        continue;
                    }
                    let name = coin
                        .get("name")
                        .and_then(|v| v.as_str())
                        .filter(|s| !s.is_empty())
                        .unwrap_or(&sym)
                        .to_string();
                    let change = coin
                        .get("price_change_percentage_24h")
                        .and_then(|v| v.as_f64())
                        .unwrap_or(0.0);
                    let raw_series: Vec<f64> = coin
                        .get("sparkline_in_7d")
                        .and_then(|s| s.get("price"))
                        .and_then(|p| p.as_arr())
                        .map(|a| a.iter().filter_map(|v| v.as_f64()).collect())
                        .unwrap_or_default();
                    let mut series: Vec<f64> = raw_series.iter().step_by(3).copied().collect();
                    if let Some(&last) = raw_series.last() {
                        series.push(last);
                    }
                    found.insert(
                        sym,
                        MarketReading {
                            kind: "coin",
                            name,
                            price,
                            change,
                            series,
                            span: "7 d",
                            period: "24 h",
                        },
                    );
                }
                for b in bases {
                    if let Some(r) = found.remove(&b) {
                        readings.insert((b, quote.clone()), r);
                    } else {
                        unknown.push(format!("{}/{}", b, quote));
                    }
                }
            }
            _ => {
                failed = true;
            }
        }
    }

    let start_date = local_date_iso(-45);
    for (b, q) in &pairs {
        if !is_fiat(b) {
            continue;
        }
        if !is_fiat(q) || q == b {
            unknown.push(format!("{}/{}", b, q));
            continue;
        }
        let url = format!(
            "https://api.frankfurter.dev/v1/{}..?from={}&to={}",
            start_date,
            url_encode(b),
            url_encode(q)
        );
        match curl_text(&url, 12, true).ok().and_then(|s| parse_json(&s)) {
            Some(val) => {
                let mut dated: Vec<(String, f64)> = Vec::new();
                if let Some(JsonVal::Obj(rates)) = val.get("rates") {
                    for (day, row) in rates {
                        if let Some(v) = row.get(q).and_then(|x| x.as_f64()) {
                            dated.push((day.clone(), v));
                        }
                    }
                }
                dated.sort_by(|a, b| a.0.cmp(&b.0));
                let series: Vec<f64> = dated.into_iter().map(|(_, v)| v).collect();
                if series.len() < 2 {
                    unknown.push(format!("{}/{}", b, q));
                } else {
                    let price = *series.last().unwrap();
                    let prev = series[series.len() - 2];
                    let change = if prev != 0.0 { (price / prev - 1.0) * 100.0 } else { 0.0 };
                    let tail = if series.len() > 30 {
                        series[series.len() - 30..].to_vec()
                    } else {
                        series
                    };
                    readings.insert(
                        (b.clone(), q.clone()),
                        MarketReading {
                            kind: "currency",
                            name: format!("{} → {}", b, q),
                            price,
                            change,
                            series: tail,
                            span: "30 d",
                            period: "1 d",
                        },
                    );
                }
            }
            None => failed = true,
        }
    }

    let mut items = Vec::new();
    for (b, q) in pairs {
        if let Some(r) = readings.remove(&(b.clone(), q.clone())) {
            let ser: Vec<String> = r.series.iter().map(|v| format!("{}", v)).collect();
            items.push(format!(
                "{{\"base\":{},\"quote\":{},\"kind\":{},\"name\":{},\"price\":{},\"change\":{},\"series\":[{}],\"span\":{},\"period\":{}}}",
                json_escape(&b),
                json_escape(&q),
                json_escape(r.kind),
                json_escape(&r.name),
                r.price,
                r.change,
                ser.join(","),
                json_escape(r.span),
                json_escape(r.period)
            ));
        }
    }
    let unk: Vec<String> = unknown.iter().map(|u| json_escape(u)).collect();
    println!(
        "{{\"available\":{},\"complete\":{},\"items\":[{}],\"unknown\":[{}]}}",
        !items.is_empty(),
        !failed,
        items.join(","),
        unk.join(",")
    );
}

// ── 7. WEATHER (`weather.py`) ───────────────────────────────────────────────

fn wmo_decode(code: i64, is_day: bool) -> (&'static str, &'static str, i64) {
    let (desc, dg, ng, shader) = match code {
        0 => ("Clear Sky", "󰖨", "󰖔", 0),
        1 => ("Mainly Clear", "󰖨", "󰖔", 0),
        2 => ("Partly Cloudy", "󰖕", "󰼱", 1),
        3 => ("Overcast", "󰖐", "󰖐", 2),
        45 => ("Foggy", "󰖑", "󰖑", 6),
        48 => ("Rime Fog", "󰖑", "󰖑", 6),
        51 => ("Light Drizzle", "󰼳", "󰼳", 3),
        53 => ("Drizzle", "󰼳", "󰼳", 3),
        55 => ("Dense Drizzle", "󰖖", "󰖖", 3),
        56 => ("Freezing Drizzle", "󰖖", "󰖖", 3),
        57 => ("Heavy Freezing Drizzle", "󰖖", "󰖖", 3),
        61 => ("Slight Rain", "󰼳", "󰼳", 3),
        63 => ("Moderate Rain", "󰖖", "󰖖", 3),
        65 => ("Heavy Rain", "󰖖", "󰖖", 3),
        66 => ("Freezing Rain", "󰖖", "󰖖", 3),
        67 => ("Heavy Freezing Rain", "󰖖", "󰖖", 3),
        71 => ("Slight Snow", "󰼶", "󰼶", 5),
        73 => ("Moderate Snow", "󰼶", "󰼶", 5),
        75 => ("Heavy Snow", "󰼶", "󰼶", 5),
        77 => ("Snow Grains", "󰼶", "󰼶", 5),
        80 => ("Rain Showers", "󰼳", "󰼳", 3),
        81 => ("Moderate Showers", "󰖖", "󰖖", 3),
        82 => ("Violent Showers", "󰖖", "󰖖", 3),
        85 => ("Snow Showers", "󰼶", "󰼶", 5),
        86 => ("Heavy Snow Showers", "󰼶", "󰼶", 5),
        95 => ("Thunderstorm", "󰙾", "󰙾", 4),
        96 => ("Thunderstorm & Hail", "󰙾", "󰙾", 4),
        99 => ("Severe Thunderstorm", "󰙾", "󰙾", 4),
        _ => ("Cloudy", "󰖐", "󰖐", 2),
    };
    (desc, if is_day { dg } else { ng }, shader)
}

fn deg_to_compass(deg: f64) -> &'static str {
    const DIRS: [&str; 16] = [
        "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW",
    ];
    let ix = ((deg / 22.5).round() as i64).rem_euclid(16) as usize;
    DIRS[ix]
}

fn calc_dew_point(temp_c: f64, rh: f64) -> i64 {
    let a = 17.27;
    let b = 237.7;
    let alpha = ((a * temp_c) / (b + temp_c)) + (rh.max(1.0) / 100.0).ln();
    ((b * alpha) / (a - alpha)).round() as i64
}

fn format_day_meta(iso_date: &str, idx: usize) -> (String, String) {
    let out = Command::new("date")
        .args(["-d", iso_date, "+%A|%d %b"])
        .output();
    if let Ok(o) = out {
        if o.status.success() {
            let txt = String::from_utf8_lossy(&o.stdout);
            if let Some((weekday, short)) = txt.trim().split_once('|') {
                let day_name = if idx == 0 {
                    "Today".to_string()
                } else if idx == 1 {
                    "Tomorrow".to_string()
                } else {
                    weekday.to_string()
                };
                return (day_name, short.to_string());
            }
        }
    }
    (iso_date.to_string(), iso_date.to_string())
}

pub fn run_weather(args: &[String]) {
    let place = args.join(" ").trim().to_string();
    let coords: Result<(f64, f64, String, String), bool> = if !place.is_empty() {
        let url = format!(
            "https://geocoding-api.open-meteo.com/v1/search?name={}&count=1&language=en&format=json",
            url_encode(&place)
        );
        match curl_text(&url, 10, false).ok().and_then(|s| parse_json(&s)) {
            Some(geo) => {
                if let Some(top) = geo.get("results").and_then(|r| r.as_arr()).and_then(|a| a.first()) {
                    let lat = top.get("latitude").and_then(|v| v.as_f64()).unwrap_or(0.0);
                    let lon = top.get("longitude").and_then(|v| v.as_f64()).unwrap_or(0.0);
                    let city = top.get("name").and_then(|v| v.as_str()).unwrap_or(&place).to_string();
                    let country = top
                        .get("country")
                        .or_else(|| top.get("admin1"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    Ok((lat, lon, city, country))
                } else {
                    Err(true) // PlaceNotFound
                }
            }
            None => Err(false),
        }
    } else {
        let mut found = None;
        for ip_url in ["https://ipwho.is/", "https://ipapi.co/json/", "http://ip-api.com/json/"] {
            if let Some(info) = curl_text(ip_url, 5, false).ok().and_then(|s| parse_json(&s)) {
                let lat = info.get("latitude").or_else(|| info.get("lat")).and_then(|v| v.as_f64());
                let lon = info.get("longitude").or_else(|| info.get("lon")).and_then(|v| v.as_f64());
                if let (Some(la), Some(lo)) = (lat, lon) {
                    let city = info
                        .get("city")
                        .or_else(|| info.get("region"))
                        .and_then(|v| v.as_str())
                        .filter(|s| !s.is_empty())
                        .unwrap_or("Local")
                        .to_string();
                    let country = info
                        .get("country")
                        .or_else(|| info.get("country_name"))
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    found = Some((la, lo, city, country));
                    break;
                }
            }
        }
        found.ok_or(false)
    };

    let (lat, lon, city_name, country_name) = match coords {
        Ok(c) => c,
        Err(true) => {
            println!("{{\"available\":false,\"reason\":\"place\"}}");
            return;
        }
        Err(false) => {
            println!("{{\"available\":false}}");
            return;
        }
    };

    let url = format!(
        "https://api.open-meteo.com/v1/forecast?latitude={:.4}&longitude={:.4}&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m&hourly=temperature_2m,precipitation_probability,weather_code,visibility,wind_speed_10m,uv_index&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,wind_speed_10m_max&timezone=auto&forecast_days=7",
        lat, lon
    );
    let Some(data) = curl_text(&url, 10, false).ok().and_then(|s| parse_json(&s)) else {
        println!("{{\"available\":false}}");
        return;
    };
    let (Some(cur), Some(daily), Some(hourly)) = (data.get("current"), data.get("daily"), data.get("hourly")) else {
        println!("{{\"available\":false}}");
        return;
    };

    let is_day = cur.get("is_day").and_then(|v| v.as_f64()).unwrap_or(1.0) == 1.0;
    let w_code = cur.get("weather_code").and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
    let (desc, glyph, shader_cond) = wmo_decode(w_code, is_day);

    let temp_c = cur.get("temperature_2m").and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
    let feels_c = cur.get("apparent_temperature").and_then(|v| v.as_f64()).unwrap_or(temp_c as f64).round() as i64;
    let hum = cur.get("relative_humidity_2m").and_then(|v| v.as_f64()).unwrap_or(50.0).round() as i64;
    let wind_kmh = cur.get("wind_speed_10m").and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
    let wind_deg = cur.get("wind_direction_10m").and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
    let wind_gusts = cur.get("wind_gusts_10m").and_then(|v| v.as_f64()).unwrap_or(wind_kmh as f64).round() as i64;
    let pressure = cur.get("surface_pressure").and_then(|v| v.as_f64()).unwrap_or(1013.0).round() as i64;

    let now_iso = cur.get("time").and_then(|v| v.as_str()).unwrap_or("");
    let now_date = now_iso.get(..10).unwrap_or("");

    let h_times = hourly.get("time").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let mut cur_h_idx = 0usize;
    for (i, t) in h_times.iter().enumerate() {
        if t.as_str().unwrap_or("") >= now_iso {
            cur_h_idx = i;
            break;
        }
    }

    let vis_list = hourly.get("visibility").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let uv_list = hourly.get("uv_index").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let vis_km = round_decimals(
        vis_list
            .get(cur_h_idx.min(vis_list.len().saturating_sub(1)))
            .and_then(|v| v.as_f64())
            .unwrap_or(10000.0)
            / 1000.0,
        1,
    );
    let uv_now = round_decimals(
        uv_list
            .get(cur_h_idx.min(uv_list.len().saturating_sub(1)))
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0),
        1,
    );

    let h_temps = hourly.get("temperature_2m").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let h_probs = hourly.get("precipitation_probability").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let h_codes = hourly.get("weather_code").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let h_winds = hourly.get("wind_speed_10m").and_then(|v| v.as_arr()).unwrap_or(&[]);

    let mut hourly_blocks = Vec::new();
    for i in cur_h_idx..(cur_h_idx + 28).min(h_times.len()) {
        let t_str = h_times[i].as_str().unwrap_or("");
        let d_part = t_str.get(..10).unwrap_or("");
        let hr = t_str.get(11..13).and_then(|s| s.parse::<i64>().ok()).unwrap_or((i % 24) as i64);
        let hc = h_codes.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let (hd, hg, hs) = wmo_decode(hc, (6..20).contains(&hr));
        let ht = h_temps.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
        let hr_rain = h_probs.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
        let hw = h_winds.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
        hourly_blocks.push(format!(
            "{{\"hour\":{},\"timeLabel\":\"{:02}:00\",\"temperature\":{},\"glyph\":{},\"description\":{},\"shaderCondition\":{},\"rain\":{},\"wind\":{},\"tomorrow\":{}}}",
            hr,
            hr,
            ht,
            json_escape(hg),
            json_escape(hd),
            hs,
            hr_rain,
            hw,
            d_part > now_date
        ));
    }

    let d_times = daily.get("time").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_max = daily.get("temperature_2m_max").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_min = daily.get("temperature_2m_min").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_codes = daily.get("weather_code").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_probs = daily.get("precipitation_probability_max").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_uv = daily.get("uv_index_max").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_wind = daily.get("wind_speed_10m_max").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_sunrise = daily.get("sunrise").and_then(|v| v.as_arr()).unwrap_or(&[]);
    let d_sunset = daily.get("sunset").and_then(|v| v.as_arr()).unwrap_or(&[]);

    let mut daily_list = Vec::new();
    let mut first_low = temp_c;
    let mut first_high = temp_c;
    for (i, dt_val) in d_times.iter().enumerate() {
        let dt_str = dt_val.as_str().unwrap_or("");
        let (day_name, short_date) = format_day_meta(dt_str, i);
        let dc = d_codes.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0) as i64;
        let (dd, dg, ds) = wmo_decode(dc, true);
        let hi = d_max.get(i).and_then(|v| v.as_f64()).unwrap_or(temp_c as f64).round() as i64;
        let lo = d_min.get(i).and_then(|v| v.as_f64()).unwrap_or(temp_c as f64).round() as i64;
        if i == 0 {
            first_low = lo;
            first_high = hi;
        }
        let rc = d_probs.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
        let uvm = round_decimals(d_uv.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0), 1);
        let wm = d_wind.get(i).and_then(|v| v.as_f64()).unwrap_or(0.0).round() as i64;
        daily_list.push(format!(
            "{{\"date\":{},\"dayName\":{},\"shortDate\":{},\"glyph\":{},\"description\":{},\"shaderCondition\":{},\"high\":{},\"low\":{},\"rainChance\":{},\"uvMax\":{},\"windMax\":{}}}",
            json_escape(dt_str),
            json_escape(&day_name),
            json_escape(&short_date),
            json_escape(dg),
            json_escape(dd),
            ds,
            hi,
            lo,
            rc,
            uvm,
            wm
        ));
    }

    let sunrise_str = d_sunrise
        .first()
        .and_then(|v| v.as_str())
        .and_then(|s| s.get(s.len().saturating_sub(5)..))
        .filter(|s| s.len() == 5)
        .unwrap_or("06:30");
    let sunset_str = d_sunset
        .first()
        .and_then(|v| v.as_str())
        .and_then(|s| s.get(s.len().saturating_sub(5)..))
        .filter(|s| s.len() == 5)
        .unwrap_or("18:00");

    println!(
        "{{\"available\":true,\"place\":{},\"region\":{},\"temperature\":{},\"feelsLike\":{},\"description\":{},\"glyph\":{},\"shaderCondition\":{},\"isNight\":{},\"humidity\":{},\"dewPoint\":{},\"wind\":{},\"windDir\":{},\"windDeg\":{},\"windGusts\":{},\"pressureHpa\":{},\"visibilityKm\":{},\"uvIndex\":{},\"sunrise\":{},\"sunset\":{},\"low\":{},\"high\":{},\"hourly\":[{}],\"daily\":[{}]}}",
        json_escape(&city_name),
        json_escape(&country_name),
        temp_c,
        feels_c,
        json_escape(desc),
        json_escape(glyph),
        shader_cond,
        !is_day,
        hum,
        calc_dew_point(temp_c as f64, hum as f64),
        wind_kmh,
        json_escape(deg_to_compass(wind_deg as f64)),
        wind_deg,
        wind_gusts,
        pressure,
        vis_km,
        uv_now,
        json_escape(sunrise_str),
        json_escape(sunset_str),
        first_low,
        first_high,
        hourly_blocks.join(","),
        daily_list.join(",")
    );
}
