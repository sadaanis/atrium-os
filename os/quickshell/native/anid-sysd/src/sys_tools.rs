// Atrium OS — Native Rust System Tools (`anid-sysd <fonts|system|machine|vpn|waybar|applications|mamd|routerd>`)
// Replaces Python helper scripts & background daemons with zero-overhead native Rust.

use crate::json::json_escape;
use std::collections::{BTreeSet, HashSet};
use std::env;
use std::fs;
use std::os::unix::fs::symlink;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

fn home_dir() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string()))
}

fn run_capture(bin: &str, args: &[&str]) -> Option<String> {
    let out = Command::new(bin).args(args).output().ok()?;
    if out.status.success() {
        Some(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        None
    }
}

// ── 1. FONTS (replaces fonts.py) ───────────────────────────────────────────

fn fc_families(pattern: &str) -> Vec<String> {
    let Some(out) = run_capture("fc-list", &[pattern, "family"]) else {
        return Vec::new();
    };
    let mut set = BTreeSet::new();
    for line in out.lines() {
        if let Some(first) = line.split(',').next() {
            let name = first.trim();
            if !name.is_empty() {
                set.insert(name.to_string());
            }
        }
    }
    let mut v: Vec<String> = set.into_iter().collect();
    v.sort_by_key(|s| s.to_ascii_lowercase());
    v
}

pub fn run_fonts() {
    let mono = fc_families(":spacing=100");
    let mono_set: HashSet<&str> = mono.iter().map(|s| s.as_str()).collect();
    let sans: Vec<String> = fc_families(":")
        .into_iter()
        .filter(|s| !mono_set.contains(s.as_str()))
        .collect();
    let j_arr = |v: &[String]| -> String {
        v.iter().map(|s| json_escape(s)).collect::<Vec<_>>().join(",")
    };
    println!("{{\"mono\":[{}],\"sans\":[{}]}}", j_arr(&mono), j_arr(&sans));
}

// ── 2. SYSTEM (replaces system.py) ─────────────────────────────────────────

fn wifi_state() -> Option<bool> {
    run_capture("nmcli", &["radio", "wifi"]).map(|s| s == "enabled")
}

fn bt_state() -> Option<bool> {
    if let Some(out) = run_capture("bluetoothctl", &["show"]) {
        if !out.contains("No default controller") {
            return Some(out.contains("Powered: yes"));
        }
    }
    if let Some(rf) = run_capture("rfkill", &["list", "bluetooth"]) {
        if rf.to_ascii_lowercase().contains("bluetooth") {
            return Some(false);
        }
    }
    None
}

fn power_profile() -> Option<String> {
    run_capture("powerprofilesctl", &["get"]).filter(|s| !s.is_empty())
}

fn print_system_status() {
    let opt_b = |b: Option<bool>| match b {
        Some(true) => "true",
        Some(false) => "false",
        None => "null",
    };
    let pp = match power_profile() {
        Some(s) => json_escape(&s),
        None => "null".to_string(),
    };
    println!(
        "{{\"wifi\":{},\"bluetooth\":{},\"powerProfile\":{}}}",
        opt_b(wifi_state()),
        opt_b(bt_state()),
        pp
    );
}

pub fn run_system(args: &[String]) {
    let action = args.first().map(|s| s.as_str()).unwrap_or("status");
    if action == "toggle" {
        if let Some(target) = args.get(1).map(|s| s.as_str()) {
            match target {
                "wifi" => {
                    if let Some(st) = wifi_state() {
                        let _ = run_capture("nmcli", &["radio", "wifi", if st { "off" } else { "on" }]);
                    }
                }
                "bluetooth" => {
                    if bt_state().unwrap_or(false) {
                        let _ = run_capture("bluetoothctl", &["power", "off"]);
                    } else {
                        let _ = run_capture("rfkill", &["unblock", "bluetooth"]);
                        thread::sleep(Duration::from_millis(150));
                        let _ = run_capture("bluetoothctl", &["power", "on"]);
                    }
                }
                "power-profile" => {
                    let cur = power_profile().unwrap_or_default();
                    let next = if cur == "performance" { "balanced" } else { "performance" };
                    let _ = run_capture("powerprofilesctl", &["set", next]);
                }
                _ => {}
            }
        }
    }
    print_system_status();
}

// ── 3. MACHINE (replaces machine.py) ───────────────────────────────────────

pub fn run_machine() {
    let mut os_name = "Atrium OS".to_string();
    if let Ok(raw) = fs::read_to_string("/etc/os-release") {
        for line in raw.lines() {
            if let Some(v) = line.strip_prefix("PRETTY_NAME=") {
                os_name = v.trim_matches('"').to_string();
                break;
            }
        }
    }
    let kernel = run_capture("uname", &["-r"]).unwrap_or_default();
    let host = fs::read_to_string("/etc/hostname")
        .map(|s| s.trim().to_string())
        .or_else(|_| run_capture("uname", &["-n"]).ok_or(()))
        .unwrap_or_default();
    let mut wm = "Hyprland".to_string();
    if let Some(hv) = run_capture("hyprctl", &["version", "-j"]) {
        if let Some(v) = crate::json::parse_json(&hv) {
            let ver = v.get_str("version");
            if !ver.is_empty() {
                wm = format!("Hyprland {}", ver);
            }
        }
    }
    let shell = env::var("SHELL")
        .ok()
        .and_then(|s| Path::new(&s).file_name().and_then(|n| n.to_str()).map(|x| x.to_string()))
        .unwrap_or_else(|| "bash".to_string());
    let pkgs = fs::read_dir("/var/lib/pacman/local")
        .map(|rd| rd.flatten().filter(|e| e.file_type().map(|t| t.is_dir()).unwrap_or(false)).count())
        .unwrap_or(0);

    println!(
        "{{\"os\":{},\"kernel\":{},\"host\":{},\"wm\":{},\"shell\":{},\"packages\":{}}}",
        json_escape(&os_name),
        json_escape(&kernel),
        json_escape(&host),
        json_escape(&wm),
        json_escape(&shell),
        pkgs
    );
}

// ── 4. VPN (replaces vpn.py) ───────────────────────────────────────────────

fn split_nm_terse(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut esc = false;
    for ch in line.chars() {
        if esc {
            cur.push(ch);
            esc = false;
        } else if ch == '\\' {
            esc = true;
        } else if ch == ':' {
            out.push(cur);
            cur = String::new();
        } else {
            cur.push(ch);
        }
    }
    out.push(cur);
    out
}

pub fn run_vpn(args: &[String]) {
    let cmd = args.first().map(|s| s.as_str()).unwrap_or("list");
    let arg = args.get(1).map(|s| s.as_str()).unwrap_or("");
    match cmd {
        "list" => {
            let mut items: Vec<(bool, String, String)> = Vec::new();
            if let Some(out) = run_capture("nmcli", &["-t", "-f", "NAME,TYPE,UUID,DEVICE,ACTIVE", "connection", "show"]) {
                for line in out.lines() {
                    let parts = split_nm_terse(line);
                    if parts.len() >= 3 {
                        let name = &parts[0];
                        let ctype = parts[1].to_ascii_lowercase();
                        let uuid = &parts[2];
                        let dev = parts.get(3).map(|s| s.as_str()).unwrap_or("");
                        let active = parts
                            .get(4)
                            .map(|s| s.eq_ignore_ascii_case("yes"))
                            .unwrap_or(!dev.is_empty() && dev != "--");
                        if ctype.contains("vpn") || ctype.contains("wireguard") || ctype.contains("tun") || ctype.contains("tap") || ctype.contains("wg") {
                            let kind = if ctype.contains("wireguard") { "wireguard" } else { "vpn" };
                            let clean_dev = if dev == "--" { "" } else { dev };
                            let j = format!(
                                "{{\"name\":{},\"type\":{},\"uuid\":{},\"active\":{},\"device\":{}}}",
                                json_escape(name),
                                json_escape(kind),
                                json_escape(uuid),
                                active,
                                json_escape(clean_dev)
                            );
                            items.push((!active, name.to_ascii_lowercase(), j));
                        }
                    }
                }
            }
            items.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
            let arr: Vec<String> = items.into_iter().map(|x| x.2).collect();
            println!("[{}]", arr.join(","));
        }
        "connect" | "disconnect" | "delete" => {
            let sub = match cmd {
                "connect" => "up",
                "disconnect" => "down",
                _ => "delete",
            };
            let res = Command::new("nmcli").args(["connection", sub, "id", arg]).output();
            match res {
                Ok(o) if o.status.success() => println!("{{\"ok\":true,\"error\":\"\"}}"),
                Ok(o) => println!("{{\"ok\":false,\"error\":{}}}", json_escape(String::from_utf8_lossy(&o.stderr).trim())),
                Err(e) => println!("{{\"ok\":false,\"error\":{}}}", json_escape(&e.to_string())),
            }
        }
        "import" => {
            let first = if arg.to_ascii_lowercase().ends_with(".conf") { "wireguard" } else { "openvpn" };
            let second = if first == "wireguard" { "openvpn" } else { "wireguard" };
            let mut ok = Command::new("nmcli").args(["connection", "import", "type", first, "file", arg]).output();
            if !matches!(ok, Ok(ref o) if o.status.success()) {
                ok = Command::new("nmcli").args(["connection", "import", "type", second, "file", arg]).output();
            }
            match ok {
                Ok(o) if o.status.success() => println!("{{\"ok\":true,\"error\":\"\"}}"),
                Ok(o) => println!("{{\"ok\":false,\"error\":{}}}", json_escape(String::from_utf8_lossy(&o.stderr).trim())),
                Err(e) => println!("{{\"ok\":false,\"error\":{}}}", json_escape(&e.to_string())),
            }
        }
        "editor" => {
            let _ = Command::new("nm-connection-editor")
                .args(["--create", "--type=vpn"])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .process_group(0)
                .spawn();
            println!("{{\"ok\":true}}");
        }
        _ => println!("{{\"ok\":false,\"error\":\"unknown vpn command\"}}"),
    }
}

// ── 5. WAYBAR (replaces waybar_manager.py) ─────────────────────────────────

const WAYBAR_STYLES_JSON: &str = r#"[{"id":"pill","name":"Floating Island","note":"Rounded floating capsule with status badges"},{"id":"classic","name":"Edge-to-Edge","note":"Full-width classic desktop top bar"},{"id":"glass","name":"Cyber Glass","note":"Frosted glass bar with vibrant accents"},{"id":"split","name":"Modular Split","note":"Disconnected floating island blocks"},{"id":"omarchy","name":"Hyprland Classic","note":"Crisp theme-synced Hyprland status bar"}]"#;

fn waybar_dir() -> PathBuf {
    let base = env::var("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home_dir().join(".config"));
    base.join("waybar")
}

fn waybar_running() -> bool {
    Command::new("pgrep")
        .args(["-x", "waybar"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn waybar_current_style() -> String {
    fs::read_to_string(waybar_dir().join(".current_style"))
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "pill".to_string())
}

fn waybar_set_style(style_name: &str) {
    let wdir = waybar_dir();
    let tdir = wdir.join("themes");
    let mut style = if style_name.is_empty() { "pill" } else { style_name };
    let mut folder = tdir.join(style);
    if !folder.is_dir() {
        style = "pill";
        folder = tdir.join(style);
    }
    let _ = fs::create_dir_all(&wdir);
    let pairs = [
        (folder.join("config.jsonc"), wdir.join("config.jsonc")),
        (folder.join("style.css"), wdir.join("style.css")),
    ];
    for (src, dst) in &pairs {
        let _ = fs::remove_file(dst);
        if symlink(src, dst).is_err() {
            let _ = fs::copy(src, dst);
        }
    }
    let col_src = folder.join("colors.css");
    let col_dst = wdir.join("colors.css");
    let _ = fs::remove_file(&col_dst);
    if col_src.is_file() {
        if symlink(&col_src, &col_dst).is_err() {
            let _ = fs::copy(&col_src, &col_dst);
        }
    }
    let _ = fs::write(wdir.join(".current_style"), style);
}

fn waybar_stop() {
    let _ = Command::new("pkill").args(["-x", "waybar"]).status();
    thread::sleep(Duration::from_millis(180));
}

fn waybar_start(style_opt: Option<&str>) {
    let wdir = waybar_dir();
    if let Some(s) = style_opt {
        waybar_set_style(s);
    } else if !wdir.join("config.jsonc").exists() {
        let cur = waybar_current_style();
        waybar_set_style(&cur);
    }
    waybar_stop();
    let cfg = fs::canonicalize(wdir.join("config.jsonc")).unwrap_or_else(|_| wdir.join("config.jsonc"));
    let css = fs::canonicalize(wdir.join("style.css")).unwrap_or_else(|_| wdir.join("style.css"));
    let _ = Command::new("waybar")
        .args(["-c", &cfg.to_string_lossy(), "-s", &css.to_string_lossy()])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn();
}

pub fn run_waybar(args: &[String]) {
    let action = args.first().map(|s| s.as_str()).unwrap_or("status");
    let style = args.get(1).map(|s| s.as_str());
    match action {
        "start" | "restart" => {
            waybar_start(style);
            println!("{{\"ok\":true,\"running\":true,\"style\":{}}}", json_escape(&waybar_current_style()));
        }
        "stop" => {
            waybar_stop();
            println!("{{\"ok\":true,\"running\":false}}");
        }
        "set-style" => {
            if let Some(s) = style {
                waybar_set_style(s);
                if waybar_running() {
                    waybar_start(Some(s));
                }
            }
            println!(
                "{{\"ok\":true,\"style\":{},\"running\":{}}}",
                json_escape(&waybar_current_style()),
                waybar_running()
            );
        }
        "list-styles" => println!("{}", WAYBAR_STYLES_JSON),
        _ => println!(
            "{{\"running\":{},\"style\":{},\"styles\":{}}}",
            waybar_running(),
            json_escape(&waybar_current_style()),
            WAYBAR_STYLES_JSON
        ),
    }
}

// ── 6. APPLICATIONS (replaces applications.py — instant <3ms XDG index) ────

const HIDDEN_DESKTOPS: &[&str] = &[
    "anid-store.desktop", "anid-studio.desktop", "anid-camera.desktop",
    "anidos-system-manager.desktop", "anidos-files-settings.desktop", "jamesdsp.desktop",
    "me.timschneeberger.jdsp4linux.desktop", "cachyos-hello.desktop", "cachyos-pi.desktop",
    "org.cachyos.KernelManager.desktop", "org.cachyos.scx-manager.desktop", "btrfs-assistant.desktop",
    "limine-snapper-restore.desktop", "qt6ct.desktop", "assistant.desktop", "designer.desktop",
    "linguist.desktop", "qdbusviewer.desktop", "qv4l2.desktop", "qvidcap.desktop",
    "systemsettings.desktop", "kdesystemsettings.desktop", "org.kde.kcalc.desktop",
    "org.kde.kate.desktop", "org.kde.kwrite.desktop", "org.kde.spectacle.desktop",
    "org.kde.partitionmanager.desktop", "org.kde.kinfocenter.desktop", "org.kde.kmenuedit.desktop",
    "org.kde.bluedevilsendfile.desktop", "org.kde.bluedevilwizard.desktop",
    "org.kde.polkit-kde-authentication-agent-1.desktop", "org.kde.kded6.desktop",
    "org.kde.kiod6.desktop", "org.kde.keditfiletype.desktop", "org.kde.knewstuff-dialog6.desktop",
    "org.kde.knighttimed.desktop", "org.kde.ksecretd.desktop", "org.kde.kwalletd.desktop",
    "org.kde.plasma.settings.open.desktop", "org.kde.plasma.emojier.desktop", "org.kde.dolphin.desktop",
    "org.kde.konsole.desktop", "ktelnetservice6.desktop", "kxkb2locale1.desktop",
    "breezestyleconfig.desktop", "lstopo.desktop", "xgps.desktop", "xgpsspeed.desktop",
    "orca.desktop", "signon-ui.desktop", "user-dirs-update-gtk.desktop",
    "avahi-discover.desktop", "bssh.desktop", "bvnc.desktop",
];

pub fn run_applications() {
    let data_home = env::var("XDG_DATA_HOME")
        .unwrap_or_else(|_| format!("{}/.local/share", home_dir().to_string_lossy()));
    let data_dirs = env::var("XDG_DATA_DIRS").unwrap_or_else(|_| "/usr/local/share:/usr/share".to_string());
    let mut dirs: Vec<PathBuf> = vec![PathBuf::from(&data_home).join("applications")];
    for d in data_dirs.split(':') {
        if !d.is_empty() {
            dirs.push(PathBuf::from(d).join("applications"));
        }
    }

    let mut seen: HashSet<String> = HIDDEN_DESKTOPS.iter().map(|s| s.to_string()).collect();
    let mut apps: Vec<(String, String)> = Vec::new();

    for dir in dirs {
        let Ok(rd) = fs::read_dir(&dir) else { continue };
        for ent in rd.flatten() {
            let fname = ent.file_name().to_string_lossy().to_string();
            if !fname.ends_with(".desktop") || seen.contains(&fname) {
                continue;
            }
            seen.insert(fname.clone());
            if fname.starts_with("kcm_") {
                continue;
            }
            let Ok(raw) = fs::read_to_string(ent.path()) else { continue };
            let mut in_de = false;
            let mut dtype = String::new();
            let mut name = String::new();
            let mut comment = String::new();
            let mut generic = String::new();
            let mut keywords = String::new();
            let mut icon = String::new();
            let mut exec_s = String::new();
            let mut wmclass = String::new();
            let mut cats = String::new();
            let mut nodisplay = false;
            let mut hidden = false;

            for line in raw.lines() {
                let t = line.trim();
                if t.starts_with('[') {
                    in_de = t == "[Desktop Entry]";
                    continue;
                }
                if !in_de || t.is_empty() || t.starts_with('#') {
                    continue;
                }
                if let Some((k, v)) = t.split_once('=') {
                    let val = v.trim();
                    match k.trim() {
                        "Type" => dtype = val.to_string(),
                        "Name" => name = val.to_string(),
                        "Comment" => comment = val.to_string(),
                        "GenericName" => generic = val.to_string(),
                        "Keywords" => keywords = val.to_string(),
                        "Icon" => icon = val.to_string(),
                        "Exec" => exec_s = val.to_string(),
                        "StartupWMClass" => wmclass = val.to_string(),
                        "Categories" => cats = val.to_string(),
                        "NoDisplay" => nodisplay = val.eq_ignore_ascii_case("true"),
                        "Hidden" => hidden = val.eq_ignore_ascii_case("true"),
                        _ => {}
                    }
                }
            }
            if dtype != "Application" || nodisplay || hidden || name.is_empty() {
                continue;
            }
            let subtitle = if !comment.is_empty() {
                comment
            } else if !generic.is_empty() {
                generic.clone()
            } else {
                "Application".to_string()
            };
            let kw_all = format!("{} {} {}", name, keywords, generic).to_ascii_lowercase();
            let cat_arr: Vec<String> = cats
                .split(';')
                .filter(|c| !c.is_empty())
                .map(|c| json_escape(c))
                .collect();
            let j = format!(
                "{{\"kind\":\"app\",\"id\":{},\"name\":{},\"subtitle\":{},\"keywords\":{},\"icon\":{},\"exec\":{},\"wmclass\":{},\"categories\":[{}]}}",
                json_escape(&fname),
                json_escape(&name),
                json_escape(&subtitle),
                json_escape(&kw_all),
                json_escape(&icon),
                json_escape(&exec_s),
                json_escape(&wmclass),
                cat_arr.join(",")
            );
            apps.push((name.to_ascii_lowercase(), j));
        }
    }
    apps.sort_by(|a, b| a.0.cmp(&b.0));
    let out: Vec<String> = apps.into_iter().map(|x| x.1).collect();
    println!("[{}]", out.join(","));
}

// ── 7. MAMD (replaces anid-mamd — zero-overhead Rust Waydroid RAM reclaimer) ─

pub fn run_mamd() {
    let uid = env::var("UID").unwrap_or_else(|_| "1000".to_string());
    let lock = PathBuf::from(format!("/run/user/{}/anid/mam-installing.lock", uid));
    let mut waydroid_idle_secs = 0u32;
    let mut waydroid_seen_secs = 0u32;
    let mut darling_idle_secs = 0u32;
    loop {
        thread::sleep(Duration::from_secs(15));
        if lock.exists() {
            waydroid_idle_secs = 0;
            continue;
        }
        let clients = run_capture("hyprctl", &["clients", "-j"]).unwrap_or_default().to_ascii_lowercase();

        // 1. Waydroid idle RAM reclaimer (180s idle + 90s cold-boot grace so launches never race)
        let wd_running = run_capture("waydroid", &["status"])
            .map(|s| s.contains("RUNNING"))
            .unwrap_or(false);
        if !wd_running {
            waydroid_idle_secs = 0;
            waydroid_seen_secs = 0;
        } else {
            waydroid_seen_secs = waydroid_seen_secs.saturating_add(15);
            if clients.contains("waydroid") {
                waydroid_idle_secs = 0;
            } else {
                waydroid_idle_secs = waydroid_idle_secs.saturating_add(15);
                if waydroid_seen_secs >= 90 && waydroid_idle_secs >= 180 {
                    let _ = Command::new("waydroid").args(["session", "stop"]).status();
                    waydroid_idle_secs = 0;
                    waydroid_seen_secs = 0;
                }
            }
        }

        // 2. Darling idle RAM reclaimer (~360 MB RSS from darlingserver + mldr daemons)
        let ds_running = Command::new("pgrep")
            .args(["-x", "darlingserver"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if !ds_running {
            darling_idle_secs = 0;
        } else {
            let dam_active = Command::new("pgrep")
                .args(["-f", "anid-dam"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success())
                .unwrap_or(false)
                || clients.contains("darling");
            if dam_active {
                darling_idle_secs = 0;
            } else {
                darling_idle_secs = darling_idle_secs.saturating_add(15);
                if darling_idle_secs >= 120 {
                    let _ = Command::new("pkill").args(["-TERM", "-x", "darlingserver"]).status();
                    let _ = Command::new("pkill").args(["-TERM", "-f", "/opt/vibedarling/libexec/darling"]).status();
                    darling_idle_secs = 0;
                }
            }
        }
    }
}
