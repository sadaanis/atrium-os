// Atrium OS — Sub-50ms Deterministic Fast-Path OS Router (`anid-sysd fast-route "<prompt>"`)
// Instantly executes common OS intents (open apps, customize OS, presets, volume, brightness, Spotify, Store)
// without waiting for an LLM round-trip.

use crate::json::json_escape;
use std::process::{Command, Stdio};

fn run_ok(bin: &str, args: &[&str]) -> bool {
    Command::new(bin)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn spawn_detached(bin: &str, args: &[&str]) -> bool {
    use std::os::unix::process::CommandExt;
    Command::new(bin)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .is_ok()
}

fn handled(reply: &str) {
    println!("{{\"handled\":true,\"reply\":{}}}", json_escape(reply));
}

fn unhandled() {
    println!("{{\"handled\":false}}");
}

fn extract_percent(s: &str) -> Option<i32> {
    for tok in s.split_whitespace() {
        let clean = tok.trim_end_matches('%').trim_matches(|c: char| !c.is_ascii_digit());
        if !clean.is_empty() {
            if let Ok(n) = clean.parse::<i32>() {
                if (0..=150).contains(&n) {
                    return Some(n);
                }
            }
        }
    }
    None
}

pub fn run(args: &[String]) {
    let raw = args.join(" ").trim().to_string();
    if raw.is_empty() {
        unhandled();
        return;
    }
    // Skip complex multi-step / coding / question prompts so the LLM handles them
    let lower = raw.to_ascii_lowercase();
    let trimmed = lower.trim_matches(|c: char| matches!(c, '.' | '!' | '?' | ' ' | '\t' | '\n'));
    if trimmed.len() > 96
        || trimmed.contains(" and ")
        || trimmed.contains(" then ")
        || trimmed.contains(" why ")
        || trimmed.contains(" how ")
        || trimmed.starts_with("explain ")
        || trimmed.starts_with("write ")
        || trimmed.starts_with("code ")
        || trimmed.starts_with("create ")
        || trimmed.starts_with("build ")
    {
        unhandled();
        return;
    }

    // 1. Theme dark / light
    if matches!(
        trimmed,
        "dark mode"
            | "switch to dark mode"
            | "enable dark mode"
            | "set dark mode"
            | "turn on dark mode"
            | "make it dark"
    ) {
        run_ok("qs", &["ipc", "call", "theme", "set", "dark"]);
        handled("Switched Atrium OS to Dark Mode.");
        return;
    }
    if matches!(
        trimmed,
        "light mode"
            | "switch to light mode"
            | "enable light mode"
            | "set light mode"
            | "turn on light mode"
            | "make it light"
    ) {
        run_ok("qs", &["ipc", "call", "theme", "set", "light"]);
        handled("Switched Atrium OS to Light Mode.");
        return;
    }

    // 2. Desktop presets (Atrium / macOS / Windows / Hyprland Classic)
    if trimmed.contains("preset") || trimmed.starts_with("switch to ") || trimmed.ends_with(" mode") {
        let preset = if trimmed.contains("macos") || trimmed.contains("mac os") || trimmed == "mac mode" {
            Some(("macos", "macOS"))
        } else if trimmed.contains("windows") {
            Some(("windows", "Windows"))
        } else if trimmed.contains("hyprland classic") || trimmed.contains("omarchy") || trimmed.contains("classic mode") {
            Some(("hyprland-classic", "Hyprland Classic"))
        } else if trimmed.contains("atrium") || trimmed.contains("anid") {
            Some(("anidos", "Atrium Signature"))
        } else {
            None
        };
        if let Some((pid, label)) = preset {
            run_ok("qs", &["ipc", "call", "settings", "set", "desktopPreset", pid]);
            handled(&format!("Switched layout preset to {}.", label));
            return;
        }
    }

    // 3. Bar layout switching
    if trimmed.contains("windows taskbar") || trimmed == "use taskbar" || trimmed == "switch to taskbar" {
        run_ok("qs", &["ipc", "call", "settings", "set", "barLayout", "taskbar"]);
        run_ok("qs", &["ipc", "call", "settings", "set", "waybarEnabled", "false"]);
        run_ok("qs", &["ipc", "call", "settings", "set", "barHidden", "false"]);
        handled("Switched to Windows Taskbar.");
        return;
    }
    if trimmed == "use waybar" || trimmed == "switch to waybar" || trimmed == "enable waybar" {
        run_ok("qs", &["ipc", "call", "settings", "set", "waybarEnabled", "true"]);
        handled("Enabled Waybar.");
        return;
    }
    if trimmed.contains("atrium bar") || trimmed.contains("anid bar") || trimmed == "use island" {
        run_ok("qs", &["ipc", "call", "settings", "set", "waybarEnabled", "false"]);
        run_ok("qs", &["ipc", "call", "settings", "set", "barLayout", "island"]);
        run_ok("qs", &["ipc", "call", "settings", "set", "barHidden", "false"]);
        handled("Switched to Atrium Bar.");
        return;
    }

    // 4. Opacity, Accent, Cursor Color, Wallpaper, Game Mode & Night Light
    if trimmed.contains("less transparent") || trimmed.contains("more opaque") {
        run_ok("qs", &["ipc", "call", "settings", "set", "surfaceOpacity", "0.92"]);
        handled("Made Atrium surfaces more opaque (92%).");
        return;
    }
    if trimmed.contains("more transparent") || trimmed.contains("less opaque") {
        run_ok("qs", &["ipc", "call", "settings", "set", "surfaceOpacity", "0.74"]);
        handled("Made Atrium surfaces more transparent (74%).");
        return;
    }
    if trimmed.contains("opacity") || trimmed.contains("transparency") {
        if let Some(pct) = extract_percent(trimmed) {
            let val = ((pct as f64) / 100.0).clamp(0.4, 1.0);
            let s = format!("{:.2}", val);
            run_ok("qs", &["ipc", "call", "settings", "set", "surfaceOpacity", &s]);
            handled(&format!("Set Atrium surface opacity to {}%.", pct));
            return;
        }
    }
    if trimmed.contains("cursor") && (trimmed.contains("color") || trimmed.contains("colour") || trimmed.contains("make") || trimmed.contains("set")) {
        let colors = [
            ("cyan", "#01d2fb"),
            ("blue", "#0b80ea"),
            ("purple", "#6228df"),
            ("violet", "#7c3aed"),
            ("green", "#22c55e"),
            ("orange", "#f97316"),
            ("red", "#ef4444"),
            ("pink", "#ec4899"),
            ("white", "#ffffff"),
            ("black", "#111827"),
        ];
        for (name, hex) in colors {
            if trimmed.contains(name) {
                run_ok("qs", &["ipc", "call", "settings", "set", "cursorColor", hex]);
                handled(&format!("Updated cursor color to {}.", name));
                return;
            }
        }
    }
    if trimmed.contains("wallpaper") && (trimmed.contains("change") || trimmed.contains("next") || trimmed.contains("random") || trimmed.contains("new")) {
        run_ok("qs", &["ipc", "call", "wallpaper", "random"]);
        handled("Changed desktop wallpaper.");
        return;
    }
    if trimmed.contains("game mode") {
        let state = if trimmed.contains("disable") || trimmed.contains("off") || trimmed.contains("stop") {
            "off"
        } else if trimmed.contains("toggle") {
            "toggle"
        } else {
            "on"
        };
        run_ok("qs", &["ipc", "call", "game", "set", state]);
        handled(&format!("Set Game Mode {}.", state));
        return;
    }
    if trimmed.contains("night light") || trimmed.contains("nightlight") {
        let state = if trimmed.contains("disable") || trimmed.contains("off") || trimmed.contains("stop") {
            "off"
        } else if trimmed.contains("toggle") {
            "toggle"
        } else {
            "on"
        };
        run_ok("qs", &["ipc", "call", "nightlight", "set", state]);
        handled(&format!("Set Night Light {}.", state));
        return;
    }
    if trimmed.contains("accent") {
        let colors = [
            ("cyan", "#01d2fb"),
            ("blue", "#0b80ea"),
            ("purple", "#6228df"),
            ("violet", "#7c3aed"),
            ("green", "#22c55e"),
            ("emerald", "#10b981"),
            ("orange", "#f97316"),
            ("red", "#ef4444"),
            ("pink", "#ec4899"),
            ("auto", ""),
            ("default", ""),
        ];
        for (name, hex) in colors {
            if trimmed.contains(name) {
                run_ok("qs", &["ipc", "call", "settings", "set", "customAccent", hex]);
                handled(&format!("Updated accent color to {}.", name));
                return;
            }
        }
    }

    // 5. Volume & Brightness
    if trimmed.starts_with("mute") || trimmed == "unmute" || trimmed == "toggle mute" {
        run_ok("wpctl", &["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
        handled("Toggled audio mute.");
        return;
    }
    if trimmed.contains("volume") {
        if let Some(pct) = extract_percent(trimmed) {
            let clamped = pct.clamp(0, 100);
            run_ok("wpctl", &["set-volume", "@DEFAULT_AUDIO_SINK@", &format!("{}%", clamped)]);
            handled(&format!("Set volume to {}%.", clamped));
            return;
        } else if trimmed.contains("up") || trimmed.contains("increase") || trimmed.contains("louder") {
            run_ok("wpctl", &["set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "8%+"]);
            handled("Turned volume up.");
            return;
        } else if trimmed.contains("down") || trimmed.contains("decrease") || trimmed.contains("lower") || trimmed.contains("quieter") {
            run_ok("wpctl", &["set-volume", "@DEFAULT_AUDIO_SINK@", "8%-"]);
            handled("Turned volume down.");
            return;
        }
    }
    if trimmed.contains("brightness") {
        if let Some(pct) = extract_percent(trimmed) {
            let clamped = pct.clamp(5, 100);
            run_ok("brightnessctl", &["set", &format!("{}%", clamped)]);
            handled(&format!("Set screen brightness to {}%.", clamped));
            return;
        } else if trimmed.contains("up") || trimmed.contains("increase") || trimmed.contains("brighter") {
            run_ok("brightnessctl", &["set", "+10%"]);
            handled("Increased brightness.");
            return;
        } else if trimmed.contains("down") || trimmed.contains("decrease") || trimmed.contains("dim") {
            run_ok("brightnessctl", &["set", "10%-"]);
            handled("Decreased brightness.");
            return;
        }
    }

    // 6. Spotify direct instant actions (including cold-start auto-launch!)
    if trimmed.starts_with("play ") && (trimmed.contains("spotify") || trimmed.contains("song") || trimmed.contains("music") || trimmed.contains("track")) {
        let mut q = raw[5..].trim().to_string();
        for suffix in [" on spotify", " in spotify", " with spotify", " via spotify"] {
            if let Some(idx) = q.to_ascii_lowercase().rfind(suffix) {
                q = q[..idx].trim().to_string();
            }
        }
        if !q.is_empty() {
            let payload = format!("{{\"query\":{}}}", json_escape(&q));
            let out = Command::new(std::env::current_exe().unwrap_or_else(|_| "anid-sysd".into()))
                .args(["spicetify-call", "spotify_play_search", &payload])
                .output();
            if let Ok(o) = out {
                let s = String::from_utf8_lossy(&o.stdout);
                if s.contains("\"ok\":true") || s.contains("\"played\"") || s.contains("\"uri\"") {
                    handled(&format!("Playing \"{}\" on Spotify.", q));
                    return;
                }
            }
        }
    }
    if matches!(trimmed, "pause music" | "pause spotify" | "stop music" | "stop spotify") {
        run_ok("playerctl", &["pause"]);
        handled("Paused playback.");
        return;
    }
    if matches!(trimmed, "resume music" | "resume spotify" | "play spotify") {
        run_ok("playerctl", &["play"]);
        handled("Resumed playback.");
        return;
    }
    if matches!(trimmed, "next song" | "next track" | "skip song" | "skip track") {
        run_ok("playerctl", &["next"]);
        handled("Skipped to the next track.");
        return;
    }
    if matches!(trimmed, "previous song" | "previous track" | "last song") {
        run_ok("playerctl", &["previous"]);
        handled("Went back to the previous track.");
        return;
    }

    // 7. Close App (`close <app>` / `quit <app>`)
    if let Some(rest) = trimmed.strip_prefix("close ").or_else(|| trimmed.strip_prefix("quit ")) {
        let target = rest.trim().trim_start_matches("the ").trim_end_matches(" app").trim();
        if !target.is_empty() && target != "everything" {
            let built_close = match target {
                "settings" => Some("settings"),
                "store" | "atrium store" | "shelly" => Some("shelly"),
                "photos" | "gallery" => Some("photos"),
                "camera" => Some("camera"),
                "notes" => Some("notes"),
                "tasks" => Some("tasks"),
                "calendar" => Some("calendar"),
                "calculator" | "calc" => Some("calculator"),
                "weather" => Some("weather"),
                "clock" => Some("clock"),
                "task manager" | "taskmanager" => Some("taskmanager"),
                "app manager" | "appmanager" => Some("appmanager"),
                _ => None,
            };
            if let Some(bc) = built_close {
                if bc == "settings" {
                    run_ok("qs", &["ipc", "call", "settings", "close"]);
                } else {
                    run_ok("qs", &["ipc", "call", "app", "close", bc]);
                }
                handled(&format!("Closed {}.", target));
                return;
            }
            if target == "window" || target == "this" || target == "this window" {
                run_ok("hyprctl", &["dispatch", "killactive", ""]);
                handled("Closed active window.");
                return;
            }
            let matcher = format!("class:(?i).*{}.*", target.replace(' ', ".*"));
            if run_ok("hyprctl", &["dispatch", "closewindow", &matcher]) {
                handled(&format!("Closed {}.", target));
                return;
            }
        }
    }

    // 8. Instant App Launcher (`open <app>` / `launch <app>`) including Settings sections & .desktop lookup
    let app_target = if let Some(rest) = trimmed.strip_prefix("open ") {
        Some(rest.trim())
    } else if let Some(rest) = trimmed.strip_prefix("launch ") {
        Some(rest.trim())
    } else if let Some(rest) = trimmed.strip_prefix("start ") {
        Some(rest.trim())
    } else {
        None
    };

    if let Some(app) = app_target {
        let app_clean = app.trim_start_matches("the ").trim_end_matches(" app").trim();
        // Settings section deep-link (e.g. "open settings audio" or "open bluetooth settings")
        if app_clean.contains("settings") && app_clean != "settings" {
            let sec_raw = app_clean.replace("settings", "").trim().to_string();
            let sec = match sec_raw.as_str() {
                "audio" | "sound" | "dsp" | "eq" => Some("audio"),
                "bluetooth" | "bt" => Some("bluetooth"),
                "wifi" | "wi-fi" | "network" | "internet" => Some("network"),
                "appearance" | "theme" | "wallpaper" => Some("appearance"),
                "bar" | "taskbar" | "dock" | "island" => Some("bar"),
                "display" | "monitor" | "screen" => Some("display"),
                "input" | "mouse" | "keyboard" | "cursor" | "touchpad" => Some("input"),
                "power" | "battery" => Some("power"),
                "windows" | "glass" | "blur" => Some("windows"),
                "privacy" | "security" => Some("privacy"),
                "ai" | "assistant" => Some("ai"),
                _ => None,
            };
            if let Some(s) = sec {
                run_ok("qs", &["ipc", "call", "settings", "section", s]);
                handled(&format!("Opened Settings → {}.", s));
                return;
            }
        }
        // Built-in Atrium OS apps (instant <20ms IPC)
        let builtin = match app_clean {
            "settings" | "preferences" | "control panel" => Some(("settings", "Settings")),
            "store" | "app store" | "atrium store" | "shelly" | "packages" => Some(("shelly", "Atrium Store")),
            "photos" | "gallery" | "pictures" => Some(("photos", "Photos")),
            "camera" | "webcam" => Some(("camera", "Camera")),
            "notes" => Some(("notes", "Notes")),
            "tasks" | "todo" | "to-do" => Some(("tasks", "Tasks")),
            "calendar" => Some(("calendar", "Calendar")),
            "calculator" | "calc" => Some(("calculator", "Calculator")),
            "weather" => Some(("weather", "Weather")),
            "clock" | "timer" | "alarm" => Some(("clock", "Clock")),
            "task manager" | "taskmanager" | "system monitor" => Some(("taskmanager", "Task Manager")),
            "app manager" | "appmanager" | "wam" => Some(("appmanager", "App Manager")),
            _ => None,
        };
        if let Some((ipc_name, label)) = builtin {
            if ipc_name == "settings" {
                run_ok("qs", &["ipc", "call", "settings", "open"]);
            } else {
                run_ok("qs", &["ipc", "call", "app", "open", ipc_name]);
            }
            handled(&format!("Opened {}.", label));
            return;
        }
        // Common desktop apps
        let desktop_exec = match app_clean {
            "files" | "file manager" | "nautilus" => Some(("nautilus", "Files")),
            "terminal" | "kitty" | "console" => Some(("kitty", "Terminal")),
            "browser" | "chrome" | "google chrome" => Some(("google-chrome-stable", "Chrome")),
            "firefox" => Some(("firefox", "Firefox")),
            "brave" => Some(("brave", "Brave")),
            "floorp" => Some(("floorp", "Floorp")),
            "chromium" => Some(("chromium", "Chromium")),
            "spotify" => Some(("spotify", "Spotify")),
            "discord" => Some(("discord", "Discord")),
            "steam" => Some(("steam", "Steam")),
            "vscode" | "code" | "vs code" => Some(("code", "VS Code")),
            "obs" | "obs studio" => Some(("obs", "OBS Studio")),
            "gimp" => Some(("gimp", "GIMP")),
            "vlc" => Some(("vlc", "VLC")),
            _ => None,
        };
        if let Some((bin, label)) = desktop_exec {
            if bin == "spotify" {
                let exe = std::env::current_exe().unwrap_or_else(|_| "anid-sysd".into());
                let _ = Command::new(exe).args(["spicetify-call", "spotify_launch", "{}"]).output();
                handled("Opened Spotify.");
                return;
            }
            if run_ok("which", &[bin]) {
                if !run_ok("hyprctl", &["dispatch", "exec", bin]) {
                    spawn_detached(bin, &[]);
                }
                handled(&format!("Opened {}.", label));
                return;
            }
        }
        // Scan installed .desktop entries (~3ms) so ANY GUI/Flatpak/AUR app launches cleanly
        let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
        let dirs = [
            std::path::PathBuf::from(format!("{}/.local/share/applications", home)),
            std::path::PathBuf::from("/usr/share/applications"),
            std::path::PathBuf::from(format!("{}/.local/share/flatpak/exports/share/applications", home)),
            std::path::PathBuf::from("/var/lib/flatpak/exports/share/applications"),
        ];
        for dir in &dirs {
            if let Ok(rd) = std::fs::read_dir(dir) {
                for entry in rd.flatten() {
                    let p = entry.path();
                    if p.extension().and_then(|s| s.to_str()) != Some("desktop") {
                        continue;
                    }
                    let stem = p.file_stem().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
                    let matched_stem = stem == app_clean || stem.ends_with(&format!(".{}", app_clean));
                    let mut matched_name = String::new();
                    if !matched_stem {
                        if let Ok(txt) = std::fs::read_to_string(&p) {
                            for ln in txt.lines().take(35) {
                                if let Some(nm) = ln.strip_prefix("Name=") {
                                    if nm.trim().eq_ignore_ascii_case(app_clean) {
                                        matched_name = nm.trim().to_string();
                                        break;
                                    }
                                }
                            }
                        }
                    }
                    if matched_stem || !matched_name.is_empty() {
                        if spawn_detached("/usr/bin/gio", &["launch", &p.to_string_lossy()]) {
                            let label = if matched_name.is_empty() { app_clean } else { &matched_name };
                            handled(&format!("Opened {}.", label));
                            return;
                        }
                    }
                }
            }
        }
        // Generic single-word binary on PATH
        if !app_clean.contains(' ') && app_clean.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
            if run_ok("which", &[app_clean]) {
                run_ok("hyprctl", &["dispatch", "exec", app_clean]);
                handled(&format!("Launched {}.", app_clean));
                return;
            }
        }
    }

    unhandled();
}
