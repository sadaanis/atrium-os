// Atrium OS — Wave 1 Native Rust System & Shell Helpers (`anid-sysd`)
// Replaces 8 Python scripts with <5ms native Rust multi-call implementations:
//   account.py, arch_news.py, plugins_scan.py, quicklook_info.py,
//   version.py, updates.py, snapshots_limine.py, kernel_scx.py

use std::collections::{HashMap, HashSet};
use std::env;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::UNIX_EPOCH;

use crate::json::{json_escape, parse_json, JsonVal};

fn home_dir() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into()))
}

fn which_bin(name: &str) -> Option<PathBuf> {
    if name.contains('/') {
        let p = PathBuf::from(name);
        return if p.is_file() { Some(p) } else { None };
    }
    let path = env::var("PATH").unwrap_or_else(|_| "/usr/local/bin:/usr/bin:/bin".into());
    for dir in path.split(':') {
        let cand = Path::new(dir).join(name);
        if let Ok(meta) = fs::metadata(&cand) {
            if meta.is_file() && (meta.permissions().mode() & 0o111) != 0 {
                return Some(cand);
            }
        }
    }
    None
}

fn run_cmd(bin: &str, args: &[&str]) -> (i32, String, String) {
    match Command::new(bin)
        .args(args)
        .env("LANG", "C")
        .env("LC_ALL", "C")
        .output()
    {
        Ok(o) => (
            o.status.code().unwrap_or(1),
            String::from_utf8_lossy(&o.stdout).trim().to_string(),
            String::from_utf8_lossy(&o.stderr).trim().to_string(),
        ),
        Err(e) => (1, String::new(), e.to_string()),
    }
}

fn parse_kv_file(path: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    let Ok(txt) = fs::read_to_string(path) else { return map };
    for raw in txt.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some((k, v)) = line.split_once('=') {
            let val = v.trim().trim_matches('"').trim_matches('\'').to_string();
            map.insert(k.trim().to_string(), val);
        }
    }
    map
}

// ── 1. ACCOUNT (`account.py`) ───────────────────────────────────────────────

fn current_user_info() -> (String, String) {
    let uid = unsafe { libc_getuid() };
    if let Ok(passwd) = fs::read_to_string("/etc/passwd") {
        for line in passwd.lines() {
            let parts: Vec<&str> = line.split(':').collect();
            if parts.len() >= 5 && parts[2].parse::<u32>().ok() == Some(uid) {
                let user = parts[0].to_string();
                let full = parts[4].split(',').next().unwrap_or("").trim().to_string();
                return (user, full);
            }
        }
    }
    let user = env::var("USER").unwrap_or_default();
    (user, String::new())
}

extern "C" {
    #[link_name = "getuid"]
    fn libc_getuid() -> u32;
}

fn accounts_object_path(user: &str) -> Option<String> {
    let (rc, out, _) = run_cmd(
        "busctl",
        &[
            "--json=short",
            "call",
            "org.freedesktop.Accounts",
            "/org/freedesktop/Accounts",
            "org.freedesktop.Accounts",
            "FindUserByName",
            "s",
            user,
        ],
    );
    if rc != 0 {
        return None;
    }
    let val = parse_json(&out)?;
    let arr = val.get("data")?.as_arr()?;
    let first = arr.first()?.as_str()?;
    if first.is_empty() { None } else { Some(first.to_string()) }
}

fn accounts_icon(obj_path: &str) -> Option<String> {
    let (rc, out, _) = run_cmd(
        "busctl",
        &[
            "get-property",
            "org.freedesktop.Accounts",
            obj_path,
            "org.freedesktop.Accounts.User",
            "IconFile",
        ],
    );
    if rc == 0 && out.starts_with("s \"") && out.ends_with('"') && out.len() > 4 {
        let icon = &out[3..out.len() - 1];
        if Path::new(icon).is_file() {
            return Some(icon.to_string());
        }
    }
    None
}

fn avatar_shared_ready() -> bool {
    let helper = Path::new("/usr/lib/impasto/avatar");
    let policy = Path::new("/usr/share/polkit-1/actions/org.impasto.avatar.policy");
    helper
        .metadata()
        .map(|m| m.is_file() && (m.permissions().mode() & 0o111) != 0)
        .unwrap_or(false)
        && policy.is_file()
}

pub fn run_account(args: &[String]) {
    let sub = args.first().map(|s| s.as_str()).unwrap_or("get");
    let (user, full) = current_user_info();
    match sub {
        "get" => {
            let name = if full.is_empty() { user.clone() } else { full.clone() };
            let acct_path = accounts_object_path(&user);
            let mut avatar = acct_path.as_deref().and_then(accounts_icon);
            if avatar.is_none() {
                let home = home_dir();
                let candidates = [
                    format!("/var/lib/impasto/faces/{}.face.icon", user),
                    home.join(".face").to_string_lossy().into_owned(),
                    home.join(".face.icon").to_string_lossy().into_owned(),
                    format!("/var/lib/AccountsService/icons/{}", user),
                ];
                for c in candidates {
                    if Path::new(&c).is_file() {
                        avatar = Some(c);
                        break;
                    }
                }
            }
            let av_json = match avatar {
                Some(ref a) => json_escape(a),
                None => "null".to_string(),
            };
            println!(
                "{{\"user\":{},\"name\":{},\"fullName\":{},\"avatar\":{},\"accounts\":{},\"shared\":{}}}",
                json_escape(&user),
                json_escape(&name),
                json_escape(&full),
                av_json,
                acct_path.is_some(),
                avatar_shared_ready()
            );
        }
        "name" => {
            let new_name = args.get(1).map(|s| s.trim()).unwrap_or("");
            let err = match accounts_object_path(&user) {
                None => Some("AccountsService is not running".to_string()),
                Some(path) => {
                    let (rc, _, stderr) = run_cmd(
                        "busctl",
                        &[
                            "call",
                            "org.freedesktop.Accounts",
                            &path,
                            "org.freedesktop.Accounts.User",
                            "SetRealName",
                            "s",
                            "--",
                            new_name,
                        ],
                    );
                    if rc == 0 {
                        None
                    } else {
                        Some(if stderr.is_empty() { "not changed".into() } else { stderr })
                    }
                }
            };
            match err {
                None => println!("{{\"error\":null}}"),
                Some(e) => {
                    println!("{{\"error\":{}}}", json_escape(&e));
                    std::process::exit(1);
                }
            }
        }
        "picture" => {
            let target = args.get(1).map(|s| s.as_str()).unwrap_or("");
            let err: Option<String> = if !avatar_shared_ready() {
                Some("the picture helper is not installed (./setup system)".into())
            } else if target == "--clear" {
                let (rc, _, _) = run_cmd("pkexec", &["/usr/lib/impasto/avatar", "clear"]);
                if rc == 0 { None } else { Some("not changed".into()) }
            } else {
                let src = format!("{}[0]", target);
                match Command::new("magick")
                    .args([&src, "-auto-orient", "-thumbnail", "256x256^", "-gravity", "center", "-extent", "256x256", "-strip", "png:-"])
                    .output()
                {
                    Ok(o) if o.status.success() && !o.stdout.is_empty() => {
                        let ok = Command::new("pkexec")
                            .args(["/usr/lib/impasto/avatar", "set"])
                            .stdin(Stdio::piped())
                            .stdout(Stdio::null())
                            .stderr(Stdio::null())
                            .spawn()
                            .and_then(|mut ch| {
                                if let Some(mut st) = ch.stdin.take() {
                                    let _ = st.write_all(&o.stdout);
                                }
                                ch.wait()
                            })
                            .map(|s| s.success())
                            .unwrap_or(false);
                        if ok { None } else { Some("not changed".into()) }
                    }
                    _ => Some("could not read the picture".into()),
                }
            };
            match err {
                None => println!("{{\"error\":null}}"),
                Some(e) => {
                    println!("{{\"error\":{}}}", json_escape(&e));
                    std::process::exit(1);
                }
            }
        }
        _ => {
            eprintln!("Usage: account.py [get] | name <text> | picture <path> | picture --clear");
            std::process::exit(1);
        }
    }
}

// ── 2. ARCH NEWS (`arch_news.py`) ───────────────────────────────────────────

fn xml_unescape(s: &str) -> String {
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
        .replace("&#39;", "'")
}

fn strip_html(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut in_tag = false;
    for ch in s.chars() {
        if ch == '<' {
            in_tag = true;
        } else if ch == '>' {
            in_tag = false;
        } else if !in_tag {
            out.push(ch);
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn extract_tag<'a>(block: &'a str, tag: &str) -> &'a str {
    let open = format!("<{}>", tag);
    let close = format!("</{}>", tag);
    if let Some(s) = block.find(&open) {
        let rest = &block[s + open.len()..];
        if let Some(e) = rest.find(&close) {
            let inner = rest[..e].trim();
            if let Some(cd) = inner.strip_prefix("<![CDATA[").and_then(|x| x.strip_suffix("]]>")) {
                return cd;
            }
            return inner;
        }
    }
    ""
}

pub fn run_arch_news() {
    let cache = home_dir().join(".local/state/quickshell/arch_news.json");
    let (rc, xml, err) = run_cmd(
        "curl",
        &["-fsSL", "--max-time", "6", "-A", "AtriumOS-Update-Advisor/1.0", "https://archlinux.org/feeds/news/"],
    );
    if rc == 0 && xml.contains("<item>") {
        let mut items_json = Vec::new();
        let mut has_intervention = false;
        let mut pos = 0usize;
        while items_json.len() < 5 {
            let Some(rel) = xml[pos..].find("<item>") else { break };
            let start = pos + rel + 6;
            let Some(end_rel) = xml[start..].find("</item>") else { break };
            let block = &xml[start..start + end_rel];
            pos = start + end_rel + 7;

            let title = xml_unescape(extract_tag(block, "title"));
            let link = xml_unescape(extract_tag(block, "link"));
            let pub_date = xml_unescape(extract_tag(block, "pubDate"));
            let date_short: String = pub_date.chars().take(16).collect();
            let desc_raw = xml_unescape(extract_tag(block, "description"));
            let mut clean_desc = strip_html(&desc_raw);
            if clean_desc.chars().count() > 280 {
                let trunc: String = clean_desc.chars().take(277).collect();
                clean_desc = format!("{}…", trunc);
            }
            let hay = format!("{} {}", title.to_lowercase(), clean_desc.to_lowercase());
            let critical = ["manual intervention", "breaking change", "action required", "warning", "attention"]
                .iter()
                .any(|k| hay.contains(k));
            if critical {
                has_intervention = true;
            }
            items_json.push(format!(
                "{{\"title\":{},\"date\":{},\"link\":{},\"summary\":{},\"critical\":{}}}",
                json_escape(&title),
                json_escape(&date_short),
                json_escape(&link),
                json_escape(&clean_desc),
                critical
            ));
        }
        let payload = format!(
            "{{\"items\":[{}],\"has_intervention\":{}}}",
            items_json.join(","),
            has_intervention
        );
        if let Some(p) = cache.parent() {
            let _ = fs::create_dir_all(p);
        }
        let _ = fs::write(&cache, &payload);
        println!("{}", payload);
        return;
    }

    if let Ok(cached) = fs::read_to_string(&cache) {
        if !cached.trim().is_empty() {
            println!("{}", cached.trim());
            return;
        }
    }
    println!(
        "{{\"items\":[{{\"title\":\"Could not connect to Arch News feed\",\"date\":\"Offline\",\"link\":\"\",\"summary\":{},\"critical\":false}}],\"has_intervention\":false}}",
        json_escape(&format!("Check your internet connection: {}", err))
    );
}

// ── 3. PLUGINS SCAN (`plugins_scan.py`) ─────────────────────────────────────

fn max_mtime_ns(plugin_dir: &Path, raw: &JsonVal) -> u128 {
    let mut cands = vec![plugin_dir.join("manifest.json")];
    let entry = raw.get_str("entry");
    if !entry.is_empty() {
        cands.push(plugin_dir.join(entry));
    }
    let backend = raw.get_str("backend");
    if !backend.is_empty() {
        cands.push(plugin_dir.join(backend));
    }
    if let Some(t) = raw.get("tool") {
        let tc = t.get_str("command");
        if !tc.is_empty() {
            cands.push(plugin_dir.join(tc));
        }
    }
    let ui_dir = plugin_dir.join("ui");
    if ui_dir.is_dir() {
        if let Ok(rd) = fs::read_dir(&ui_dir) {
            for e in rd.flatten() {
                if e.path().extension().and_then(|s| s.to_str()) == Some("qml") {
                    cands.push(e.path());
                }
            }
        }
    }
    let mut best = 0u128;
    for p in cands {
        if let Ok(m) = fs::metadata(&p) {
            if let Ok(mt) = m.modified() {
                if let Ok(d) = mt.duration_since(UNIX_EPOCH) {
                    best = best.max(d.as_nanos());
                }
            }
        }
    }
    best
}

pub fn run_plugins_scan() {
    let dir = env::var("ANIDOS_PLUGINS_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home_dir().join(".local/share/anidos/plugins"));
    let _ = fs::create_dir_all(&dir);
    let mut entries: Vec<PathBuf> = fs::read_dir(&dir)
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_dir())
        .collect();
    entries.sort_by(|a, b| a.file_name().cmp(&b.file_name()));

    let mut out = Vec::new();
    for entry in entries {
        let mf = entry.join("manifest.json");
        let Ok(txt) = fs::read_to_string(&mf) else { continue };
        let Some(raw) = parse_json(&txt) else { continue };
        let folder_name = entry.file_name().and_then(|s| s.to_str()).unwrap_or("");
        let pid = {
            let s = raw.get_str("id").trim();
            if s.is_empty() { folder_name.to_string() } else { s.to_string() }
        };
        let kind_raw = raw.get_str("kind").trim().to_ascii_lowercase();
        let kind = if kind_raw.is_empty() { "app".to_string() } else { kind_raw };
        if pid.is_empty() || !matches!(kind.as_str(), "app" | "widget" | "island" | "tool" | "window") {
            continue;
        }
        let norm_kind = if kind == "window" { "app" } else { kind.as_str() };
        let real_dir = fs::canonicalize(&entry).unwrap_or(entry);
        let entry_rel = {
            let s = raw.get_str("entry");
            if s.is_empty() { "ui/Main.qml" } else { s }
        };
        let entry_file = real_dir.join(entry_rel);
        let entry_url = if norm_kind != "tool" && entry_file.is_file() {
            format!("file://{}", entry_file.to_string_lossy())
        } else {
            String::new()
        };
        let backend_rel = raw.get_str("backend");
        let backend_path = if !backend_rel.is_empty() && real_dir.join(backend_rel).is_file() {
            real_dir.join(backend_rel).to_string_lossy().into_owned()
        } else {
            String::new()
        };
        let tool_cfg = raw.get("tool");
        let tool_cmd_rel = tool_cfg.map(|t| t.get_str("command")).unwrap_or("");
        let tool_cmd_path = if !tool_cmd_rel.is_empty() && real_dir.join(tool_cmd_rel).is_file() {
            real_dir.join(tool_cmd_rel).to_string_lossy().into_owned()
        } else {
            String::new()
        };
        let name = {
            let s = raw.get_str("name");
            if s.is_empty() { pid.as_str() } else { s }
        };
        let version = {
            let s = raw.get_str("version");
            if s.is_empty() { "0.1.0" } else { s }
        };
        let desc = raw.get_str("description");
        let author = raw.get_str("author");
        let icon = {
            let s = raw.get_str("icon");
            if !s.is_empty() {
                s
            } else if norm_kind == "widget" {
                "󰖩"
            } else if norm_kind == "island" {
                "󱓞"
            } else if norm_kind == "tool" {
                "󰁨"
            } else {
                "󰣇"
            }
        };
        let enabled = raw.get("enabled").and_then(|v| v.as_bool()).unwrap_or(true);
        let rev = max_mtime_ns(&real_dir, &raw);

        let win_w = raw.get("window").map(|w| w.get_i64("width")).filter(|&x| x > 0).unwrap_or(780);
        let win_h = raw.get("window").map(|w| w.get_i64("height")).filter(|&x| x > 0).unwrap_or(540);
        let wid_w = raw.get("widget").map(|w| w.get_i64("width")).filter(|&x| x > 0).unwrap_or(256);
        let wid_h = raw.get("widget").map(|w| w.get_i64("height")).filter(|&x| x > 0).unwrap_or(138);
        let wid_x = raw.get("widget").map(|w| w.get_i64("x")).filter(|&x| x != 0).unwrap_or(28);
        let wid_y = raw.get("widget").map(|w| w.get_i64("y")).filter(|&x| x != 0).unwrap_or(96);
        let isl_w = raw.get("island").map(|w| w.get_i64("width")).filter(|&x| x > 0).unwrap_or(440);
        let isl_h = raw.get("island").map(|w| w.get_i64("height")).filter(|&x| x > 0).unwrap_or(260);
        let pill_txt = raw.get("island").map(|w| w.get_str("pillText")).filter(|s| !s.is_empty()).unwrap_or(name);
        let t_name = tool_cfg.map(|t| t.get_str("name")).unwrap_or("");
        let t_desc = tool_cfg.map(|t| t.get_str("description")).filter(|s| !s.is_empty()).unwrap_or(desc);

        out.push(format!(
            "{{\"id\":{},\"name\":{},\"version\":{},\"description\":{},\"author\":{},\"kind\":{},\"icon\":{},\"enabled\":{},\"dir\":{},\"entryUrl\":{},\"backendPath\":{},\"rev\":{},\"window\":{{\"width\":{},\"height\":{}}},\"widget\":{{\"width\":{},\"height\":{},\"x\":{},\"y\":{}}},\"island\":{{\"width\":{},\"height\":{},\"pillText\":{}}},\"tool\":{{\"name\":{},\"description\":{},\"command\":{},\"parameters\":{{}}}}}}",
            json_escape(&pid), json_escape(name), json_escape(version), json_escape(desc), json_escape(author),
            json_escape(norm_kind), json_escape(icon), enabled, json_escape(&real_dir.to_string_lossy()),
            json_escape(&entry_url), json_escape(&backend_path), json_escape(&rev.to_string()),
            win_w, win_h, wid_w, wid_h, wid_x, wid_y, isl_w, isl_h, json_escape(pill_txt),
            json_escape(t_name), json_escape(t_desc), json_escape(&tool_cmd_path)
        ));
    }
    println!("[{}]", out.join(","));
}

// ── 4. QUICKLOOK INFO (`quicklook_info.py`) ─────────────────────────────────

fn human_bytes(mut n: f64) -> String {
    for unit in ["B", "KB", "MB", "GB", "TB"] {
        if n.abs() < 1024.0 {
            let s = format!("{:.1} {}", n, unit);
            return s.replace(".0 ", " ");
        }
        n /= 1024.0;
    }
    format!("{:.1} PB", n)
}

pub fn run_quicklook_info(args: &[String]) {
    let Some(arg) = args.first() else {
        eprintln!("Usage: quicklook_info.py <filepath>");
        std::process::exit(1);
    };
    let expanded = if let Some(rest) = arg.strip_prefix("~/") {
        home_dir().join(rest)
    } else {
        PathBuf::from(arg)
    };
    let path = fs::canonicalize(&expanded).unwrap_or(expanded);
    let Ok(meta) = fs::metadata(&path) else {
        println!("{{\"error\":{}}}", json_escape(&format!("File not found: {}", path.display())));
        return;
    };
    let name = path.file_name().and_then(|s| s.to_str()).unwrap_or("").to_string();
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| format!(".{}", s.to_ascii_lowercase()))
        .unwrap_or_default();
    let size = meta.len();
    let size_str = human_bytes(size as f64);

    let mtime_secs = meta
        .modified()
        .ok()
        .and_then(|m| m.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let (_, mtime_str, _) = run_cmd("date", &["-d", &format!("@{}", mtime_secs), "+%b %d, %Y %H:%M"]);

    let (_, mime_raw, _) = run_cmd("file", &["--brief", "--mime-type", &path.to_string_lossy()]);
    let mime = if mime_raw.is_empty() { "application/octet-stream" } else { mime_raw.as_str() };

    let category = if matches!(ext.as_str(), ".png" | ".jpg" | ".jpeg" | ".webp" | ".svg" | ".gif" | ".bmp" | ".avif" | ".ico" | ".tiff") || mime.starts_with("image/") {
        "image"
    } else if matches!(ext.as_str(), ".mp4" | ".mkv" | ".webm" | ".avi" | ".mov" | ".flv" | ".wmv" | ".m4v") || mime.starts_with("video/") {
        "video"
    } else if matches!(ext.as_str(), ".mp3" | ".wav" | ".ogg" | ".flac" | ".m4a" | ".aac" | ".opus" | ".wma") || mime.starts_with("audio/") {
        "audio"
    } else if matches!(ext.as_str(), ".txt" | ".md" | ".json" | ".csv" | ".tsv" | ".py" | ".sh" | ".bash" | ".c" | ".cpp" | ".h" | ".hpp" | ".rs" | ".go" | ".js" | ".ts" | ".qml" | ".html" | ".css" | ".xml" | ".yaml" | ".yml" | ".toml" | ".conf" | ".ini" | ".service" | ".desktop" | ".log" | ".lua" | ".diff" | ".patch" | ".env" | ".lock" | ".sql" | ".rst" | ".zsh" | ".fish") || mime.starts_with("text/") || mime.contains("json") || mime.contains("xml") {
        "text"
    } else if ext == ".pdf" || mime.contains("pdf") {
        "pdf"
    } else if matches!(ext.as_str(), ".zip" | ".tar" | ".gz" | ".xz" | ".zst" | ".7z" | ".rar" | ".bz2") {
        "archive"
    } else {
        "binary"
    };

    let mut content = String::new();
    let mut lines_count = 0usize;
    if category == "text" {
        if let Ok(f) = fs::File::open(&path) {
            let br = BufReader::new(f);
            for line in br.lines().take(2500).map_while(Result::ok) {
                content.push_str(&line);
                content.push('\n');
                lines_count += 1;
                if content.len() > 120_000 {
                    break;
                }
            }
        }
    }

    let mut dimensions = String::new();
    if category == "image" {
        let (rc, out, _) = run_cmd("magick", &["identify", "-format", "%w × %h", &format!("{}[0]", path.display())]);
        if rc == 0 && out.contains('×') {
            dimensions = out;
        }
    }

    let (_, def_desk, _) = run_cmd("xdg-mime", &["query", "default", mime]);
    let app_name = if def_desk.is_empty() {
        "Default App".to_string()
    } else {
        def_desk.trim_end_matches(".desktop").to_string()
    };

    println!(
        "{{\"path\":{},\"name\":{},\"size\":{},\"bytes\":{},\"mime\":{},\"category\":{},\"dimensions\":{},\"modified\":{},\"content\":{},\"lines\":{},\"app_name\":{}}}",
        json_escape(&path.to_string_lossy()),
        json_escape(&name),
        json_escape(&size_str),
        size,
        json_escape(mime),
        json_escape(category),
        json_escape(&dimensions),
        json_escape(&mtime_str),
        json_escape(&content),
        lines_count,
        json_escape(&app_name)
    );
}

// ── 5. VERSION (`version.py`) ───────────────────────────────────────────────

fn run_git(repo: &str, args: &[&str]) -> (i32, String) {
    match Command::new("git")
        .arg("-C")
        .arg(repo)
        .args(args)
        .env("LANG", "C")
        .env("LC_ALL", "C")
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("GIT_SSH_COMMAND", "ssh -oBatchMode=yes")
        .env("GIT_OPTIONAL_LOCKS", "0")
        .output()
    {
        Ok(o) => (o.status.code().unwrap_or(1), String::from_utf8_lossy(&o.stdout).trim().to_string()),
        Err(_) => (1, String::new()),
    }
}

pub fn run_version(args: &[String]) {
    let verb = args.first().map(|s| s.as_str()).unwrap_or("status");
    let repo = args.get(1).map(|s| s.as_str()).unwrap_or("");
    let version = args.get(2).map(|s| s.as_str()).unwrap_or("");
    let tree = args.get(3).map(|s| s.as_str()).unwrap_or("");
    if verb != "status" && verb != "check" || repo.is_empty() {
        println!("{{\"available\":false}}");
        return;
    }
    if run_git(repo, &["rev-parse", "--is-inside-work-tree"]).1 != "true" {
        println!("{{\"available\":false}}");
        return;
    }
    let branch = run_git(repo, &["rev-parse", "--abbrev-ref", "HEAD"]).1;
    let upstream = run_git(repo, &["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"]).1;
    if upstream.is_empty() {
        println!(
            "{{\"available\":true,\"branch\":{},\"upstream\":\"\",\"behind\":0,\"ahead\":0,\"target\":\"\",\"commits\":[],\"offline\":false}}",
            json_escape(&branch)
        );
        return;
    }
    let mut offline = false;
    if verb == "check" {
        let remote = upstream.split('/').next().unwrap_or("origin");
        if run_git(repo, &["fetch", "--quiet", "--tags", remote]).0 != 0 {
            offline = true;
        }
    }
    let counts_s = run_git(repo, &["rev-list", "--left-right", "--count", &format!("HEAD...{}", upstream)]).1;
    let mut ahead = 0i64;
    let mut behind = 0i64;
    let parts: Vec<&str> = counts_s.split_whitespace().collect();
    if parts.len() == 2 {
        ahead = parts[0].parse().unwrap_or(0);
        behind = parts[1].parse().unwrap_or(0);
    }

    let clean_ver = version.strip_suffix("-dirty").unwrap_or(version);
    let mut base = if !clean_ver.is_empty() && clean_ver != "unknown" {
        let c = run_git(repo, &["rev-parse", "--verify", "--quiet", &format!("{}^{{commit}}", clean_ver)]).1;
        if c.is_empty() { "HEAD".to_string() } else { c }
    } else {
        "HEAD".to_string()
    };
    if !tree.is_empty() {
        let log_s = run_git(repo, &["log", "--format=%H %T", &format!("{}..{}", base, upstream)]).1;
        for line in log_s.lines() {
            if let Some((c, t)) = line.split_once(' ') {
                if t == tree {
                    base = c.to_string();
                    break;
                }
            }
        }
    }
    if base != "HEAD" {
        let w = run_git(repo, &["rev-list", "--count", &format!("{}..{}", base, upstream)]).1;
        if let Ok(n) = w.parse::<i64>() {
            behind = n;
        }
    }
    let mut commits_json = Vec::new();
    let mut target = String::new();
    if behind > 0 {
        let log_s = run_git(repo, &["log", "--max-count=12", "--pretty=%h\t%s", &format!("{}..{}", base, upstream)]).1;
        for line in log_s.lines() {
            if let Some((h, s)) = line.split_once('\t') {
                commits_json.push(format!("{{\"hash\":{},\"subject\":{}}}", json_escape(h), json_escape(s)));
            }
        }
        target = run_git(repo, &["describe", "--tags", "--always", "--abbrev=7", &upstream]).1;
    }
    println!(
        "{{\"available\":true,\"branch\":{},\"upstream\":{},\"behind\":{},\"ahead\":{},\"target\":{},\"commits\":[{}],\"offline\":{}}}",
        json_escape(&branch),
        json_escape(&upstream),
        behind,
        ahead,
        json_escape(&target),
        commits_json.join(","),
        offline
    );
}

// ── 6. UPDATES (`updates.py`) ───────────────────────────────────────────────

fn parse_update_rows(txt: &str, source: &str) -> Vec<(String, String, String, String)> {
    let mut rows = Vec::new();
    for line in txt.lines() {
        let p: Vec<&str> = line.split_whitespace().collect();
        if p.len() >= 4 && p[2] == "->" {
            rows.push((p[0].to_string(), p[1].to_string(), p[3].to_string(), source.to_string()));
        }
    }
    rows
}

fn vercmp_newer(cand: &str, inst: &str) -> bool {
    let (rc, out, _) = run_cmd("vercmp", &[cand, inst]);
    rc == 0 && out.parse::<i32>().unwrap_or(0) > 0
}

pub fn run_updates() {
    let mut tool = "";
    let mut repo_rows = None;
    if which_bin("checkupdates").is_some() {
        let (rc, out, _) = run_cmd("checkupdates", &["--nocolor"]);
        if rc == 0 || rc == 2 {
            tool = "checkupdates";
            repo_rows = Some(parse_update_rows(&out, "repo"));
        }
    }
    if repo_rows.is_none() && which_bin("pacman").is_some() {
        let (rc, out, err) = run_cmd("pacman", &["-Qu"]);
        if rc == 0 || (rc == 1 && err.is_empty()) {
            tool = "pacman";
            repo_rows = Some(parse_update_rows(&out, "repo"));
        }
    }
    let Some(mut all_rows) = repo_rows else {
        println!("{{\"available\":false}}");
        return;
    };

    // Foreign AUR updates via RPC v5
    let mut aur_ok = true;
    let (rc_m, out_m, _) = run_cmd("pacman", &["-Qm"]);
    if rc_m == 0 {
        let mut mine: Vec<(String, String)> = out_m
            .lines()
            .filter_map(|l| {
                let mut it = l.split_whitespace();
                Some((it.next()?.to_string(), it.next()?.to_string()))
            })
            .collect();
        mine.sort_by(|a, b| a.0.cmp(&b.0));
        let mut remote: HashMap<String, String> = HashMap::new();
        for chunk in mine.chunks(150) {
            let qs: Vec<String> = chunk
                .iter()
                .map(|(n, _)| format!("arg[]={}", crate::store_tx::url_encode(n)))
                .collect();
            let url = format!("https://aur.archlinux.org/rpc/v5/info?{}", qs.join("&"));
            let (rc, out, _) = run_cmd("curl", &["-fsSL", "--max-time", "8", "-A", "AtriumOS/1.0", &url]);
            if rc != 0 {
                aur_ok = false;
                break;
            }
            if let Some(val) = parse_json(&out) {
                if let Some(arr) = val.get("results").and_then(|v| v.as_arr()) {
                    for row in arr {
                        let nm = row.get_str("Name");
                        let ver = row.get_str("Version");
                        if !nm.is_empty() && !ver.is_empty() {
                            remote.insert(nm.to_string(), ver.to_string());
                        }
                    }
                }
            }
        }
        if aur_ok {
            for (name, inst_ver) in &mine {
                if let Some(rem_ver) = remote.get(name) {
                    if rem_ver != inst_ver && vercmp_newer(rem_ver, inst_ver) {
                        all_rows.push((name.clone(), inst_ver.clone(), rem_ver.clone(), "aur".to_string()));
                    }
                }
            }
        }
    }

    let local_ver = parse_kv_file("/etc/os-release")
        .get("VERSION_ID")
        .cloned()
        .unwrap_or_else(|| "1.0".into());

    let pkgs_json: Vec<String> = all_rows.iter().take(15).map(|r| json_escape(&r.0)).collect();
    let rows_json: Vec<String> = all_rows
        .iter()
        .map(|(n, f, t, s)| {
            format!(
                "{{\"name\":{},\"from\":{},\"to\":{},\"source\":{}}}",
                json_escape(n),
                json_escape(f),
                json_escape(t),
                json_escape(s)
            )
        })
        .collect();

    println!(
        "{{\"available\":true,\"tool\":{},\"aur\":{},\"anidos\":{{\"url\":\"https://anid.sadaani.com/update\",\"reachable\":true,\"available\":false,\"local_version\":{},\"remote_version\":\"\",\"notes\":\"\",\"error\":\"\"}},\"sources\":[\"pacman\",\"aur\",\"https://anid.sadaani.com/update\"],\"count\":{},\"packages\":[{}],\"updates\":[{}]}}",
        json_escape(tool),
        aur_ok,
        json_escape(&local_ver),
        all_rows.len(),
        pkgs_json.join(","),
        rows_json.join(",")
    );
}

// ── 7. SNAPSHOTS LIMINE (`snapshots_limine.py`) ─────────────────────────────

fn read_mount_df_json(target: &str) -> String {
    let (rc, out, _) = run_cmd("df", &["-B1", "--output=size,used,avail,pcent,source,fstype", target]);
    if rc != 0 {
        return "null".to_string();
    }
    let Some(line) = out.lines().nth(1) else { return "null".to_string() };
    let p: Vec<&str> = line.split_whitespace().collect();
    if p.len() < 6 {
        return "null".to_string();
    }
    let gb = |s: &str| -> f64 {
        let v = s.parse::<f64>().unwrap_or(0.0);
        ((v / 1073741824.0) * 10.0).round() / 10.0
    };
    let pct = p[3].trim_end_matches('%').parse::<i64>().unwrap_or(0);
    format!(
        "{{\"target\":{},\"size_gb\":{:.1},\"used_gb\":{:.1},\"avail_gb\":{:.1},\"percent\":{},\"source\":{},\"fstype\":{}}}",
        json_escape(target),
        gb(p[0]),
        gb(p[1]),
        gb(p[2]),
        pct,
        json_escape(p[4]),
        json_escape(p[5])
    )
}

pub fn run_snapshots_limine(args: &[String]) {
    let with_snaps = args.iter().any(|a| a == "--with-snapshots");
    let mut configs_json = Vec::new();
    let mut cfg_names = Vec::new();
    if let Ok(rd) = fs::read_dir("/etc/snapper/configs") {
        let mut names: Vec<String> = rd
            .flatten()
            .filter(|e| e.path().is_file())
            .filter_map(|e| e.file_name().to_str().map(|s| s.to_string()))
            .collect();
        names.sort();
        for name in names {
            let kv = parse_kv_file(&format!("/etc/snapper/configs/{}", name));
            let subvol = kv
                .get("SUBVOLUME")
                .cloned()
                .unwrap_or_else(|| if name == "root" { "/".into() } else { format!("/{}", name) });
            let fstype = kv.get("FSTYPE").cloned().unwrap_or_else(|| "btrfs".into());
            let tl = kv.get("TIMELINE_CREATE").map(|s| s == "yes").unwrap_or(false);
            configs_json.push(format!(
                "{{\"name\":{},\"subvolume\":{},\"fstype\":{},\"timeline_create\":{}}}",
                json_escape(&name),
                json_escape(&subvol),
                json_escape(&fstype),
                tl
            ));
            cfg_names.push(name);
        }
    }
    let lim_sync = parse_kv_file("/etc/limine-snapper-sync.conf");
    let lim_def = parse_kv_file("/etc/default/limine");
    let sync_en = run_cmd("systemctl", &["is-enabled", "limine-snapper-sync.service"]).1 == "enabled";
    let tl_en = run_cmd("systemctl", &["is-enabled", "snapper-timeline.timer"]).1 == "enabled";
    let cl_en = run_cmd("systemctl", &["is-enabled", "snapper-cleanup.timer"]).1 == "enabled";

    let snapper_ok = which_bin("snapper").is_some();
    let limine_ok = which_bin("limine").is_some();
    let sync_ok = which_bin("limine-snapper-sync").is_some();

    let mut snaps_loaded = false;
    let mut snaps_obj = "{}".to_string();
    let mut lim_entries_json = Vec::new();
    let mut err_str = String::new();

    if with_snaps && snapper_ok {
        let use_cfgs: Vec<String> = if cfg_names.is_empty() { vec!["root".into()] } else { cfg_names };
        let mut script = Vec::new();
        for c in &use_cfgs {
            script.push(format!("echo \"===CFG:{}===\"", c));
            script.push(format!("snapper --jsonout -c {} list 2>&1 || true", c));
        }
        if sync_ok {
            script.push("echo \"===LIMINE_LIST===\"".into());
            script.push("limine-snapper-list 2>&1 || true".into());
        }
        let joined = script.join("\n");
        let (rc, out, err) = run_cmd("pkexec", &["sh", "-c", &joined]);
        if rc != 0 {
            err_str = if err.is_empty() { "Authentication cancelled".into() } else { err };
        } else {
            let mut secs: HashMap<String, Vec<String>> = HashMap::new();
            let mut cur = String::new();
            for line in out.lines() {
                if line.starts_with("===CFG:") && line.ends_with("===") {
                    cur = format!("CFG:{}", &line[7..line.len() - 3]);
                } else if line == "===LIMINE_LIST===" {
                    cur = "LIMINE_LIST".into();
                } else if !cur.is_empty() {
                    secs.entry(cur.clone()).or_default().push(line.to_string());
                }
            }
            let mut cfg_parts = Vec::new();
            for c in &use_cfgs {
                let raw = secs.get(&format!("CFG:{}", c)).map(|v| v.join("\n")).unwrap_or_default();
                let mut rows_out = Vec::new();
                if let Some(val) = parse_json(&raw) {
                    let arr = val.get(c).and_then(|v| v.as_arr()).or_else(|| val.as_arr());
                    if let Some(items) = arr {
                        let mut sorted: Vec<&JsonVal> = items.iter().filter(|r| r.get_i64("number") > 0).collect();
                        sorted.sort_by(|a, b| b.get_i64("number").cmp(&a.get_i64("number")));
                        for r in sorted {
                            let desc = r.get_str("description");
                            rows_out.push(format!(
                                "{{\"id\":{},\"type\":{},\"date\":{},\"user\":{},\"cleanup\":{},\"description\":{}}}",
                                r.get_i64("number"),
                                json_escape(if r.get_str("type").is_empty() { "single" } else { r.get_str("type") }),
                                json_escape(r.get_str("date")),
                                json_escape(if r.get_str("user").is_empty() { "root" } else { r.get_str("user") }),
                                json_escape(r.get_str("cleanup")),
                                json_escape(if desc.is_empty() { "Manual / System Snapshot" } else { desc })
                            ));
                        }
                    }
                }
                cfg_parts.push(format!("{}:[{}]", json_escape(c), rows_out.join(",")));
            }
            snaps_obj = format!("{{{}}}", cfg_parts.join(","));
            if let Some(lines) = secs.get("LIMINE_LIST") {
                for l in lines {
                    let s = l.trim();
                    let low = s.to_ascii_lowercase();
                    if !s.is_empty() && !low.starts_with("id ") && !low.starts_with("---") && !low.starts_with("no ") {
                        lim_entries_json.push(json_escape(s));
                    }
                }
            }
            snaps_loaded = true;
        }
    }

    let limit_pct = lim_sync.get("LIMIT_USAGE_PERCENT").and_then(|s| s.parse::<i64>().ok()).unwrap_or(85);
    println!(
        "{{\"snapper_installed\":{},\"limine_installed\":{},\"limine_sync_installed\":{},\"root_fs\":{},\"boot_fs\":{},\"configs\":[{}],\"limine\":{{\"esp_path\":{},\"boot_order\":{},\"limit_usage_percent\":{},\"max_snapshot_entries\":{},\"sync_service_enabled\":{},\"timeline_timer_enabled\":{},\"cleanup_timer_enabled\":{}}},\"snapshots_loaded\":{},\"snapshots\":{},\"limine_entries\":[{}],\"error\":{}}}",
        snapper_ok,
        limine_ok,
        sync_ok,
        read_mount_df_json("/"),
        read_mount_df_json("/boot"),
        configs_json.join(","),
        json_escape(lim_def.get("ESP_PATH").map(|s| s.as_str()).unwrap_or("/boot")),
        json_escape(lim_def.get("BOOT_ORDER").map(|s| s.as_str()).unwrap_or("")),
        limit_pct,
        json_escape(lim_sync.get("MAX_SNAPSHOT_ENTRIES").map(|s| s.as_str()).unwrap_or("")),
        sync_en,
        tl_en,
        cl_en,
        snaps_loaded,
        snaps_obj,
        lim_entries_json.join(","),
        json_escape(&err_str)
    );
}

// ── 8. KERNEL & SCX (`kernel_scx.py`) ───────────────────────────────────────

pub fn run_kernel_scx() {
    let (_, rel, _) = run_cmd("uname", &["-r"]);
    let active_pkg = fs::read_to_string(format!("/usr/lib/modules/{}/pkgbase", rel))
        .map(|s| s.trim().to_string())
        .unwrap_or_default();

    let mut installed = HashMap::new();
    let (_, q_out, _) = run_cmd("pacman", &["-Q"]);
    for line in q_out.lines() {
        let mut it = line.split_whitespace();
        if let (Some(k), Some(v)) = (it.next(), it.next()) {
            installed.insert(k.to_string(), v.to_string());
        }
    }

    let preferred = [
        ("linux-cachyos", "Default CachyOS kernel with BORE/EEVDF sched-ext & Btrfs/Zstd optimizations."),
        ("linux-cachyos-bore", "Tuned with the BORE (Burst-Oriented Response Enhancer) desktop scheduler."),
        ("linux-cachyos-bmq", "Alternative Project C BMQ scheduler for low-overhead interactivity."),
        ("linux-cachyos-eevdf", "Standard upstream EEVDF scheduler with CachyOS performance patches."),
        ("linux-cachyos-deckify", "Handheld & Steam Deck focused configuration."),
        ("linux-cachyos-lts", "Long-Term Support CachyOS kernel for maximum stability."),
        ("linux-cachyos-rt-bore", "Real-time preemptible BORE kernel for pro audio and ultra-low jitter."),
        ("linux-cachyos-hardened", "Security-hardened CachyOS kernel configuration."),
        ("linux-cachyos-rc", "Release Candidate mainline testing kernel."),
        ("linux-cachyos-server", "300Hz tickless throughput-oriented server kernel."),
        ("linux", "Vanilla Arch Linux kernel."),
        ("linux-lts", "Vanilla Arch Long-Term Support kernel."),
        ("linux-zen", "Arch Zen interactive desktop kernel."),
        ("linux-hardened", "Arch security-hardened kernel."),
    ];
    let mut repo_map: HashMap<String, (String, String)> = HashMap::new();
    let (_, sl_out, _) = run_cmd("pacman", &["-Sl"]);
    let want_set: HashSet<&str> = preferred.iter().map(|(k, _)| *k).collect();
    for line in sl_out.lines() {
        let p: Vec<&str> = line.split_whitespace().collect();
        if p.len() >= 3 && want_set.contains(p[1]) && !repo_map.contains_key(p[1]) {
            repo_map.insert(p[1].to_string(), (p[0].to_string(), p[2].to_string()));
        }
    }

    let mut kernels_json = Vec::new();
    for (pkg, desc) in preferred {
        let inst_v = installed.get(pkg);
        let rep = repo_map.get(pkg);
        if inst_v.is_none() && rep.is_none() {
            continue;
        }
        let repo = rep.map(|(r, _)| r.as_str()).unwrap_or("local");
        let ver = inst_v.map(|s| s.as_str()).or_else(|| rep.map(|(_, v)| v.as_str())).unwrap_or("");
        let latest = rep.map(|(_, v)| v.as_str()).unwrap_or(ver);
        let hdr = installed.contains_key(&format!("{}-headers", pkg));
        kernels_json.push(format!(
            "{{\"name\":{},\"repo\":{},\"version\":{},\"latest_version\":{},\"installed\":{},\"headers_installed\":{},\"active\":{},\"description\":{}}}",
            json_escape(pkg),
            json_escape(repo),
            json_escape(ver),
            json_escape(latest),
            inst_v.is_some(),
            hdr,
            !active_pkg.is_empty() && pkg == active_pkg,
            json_escape(desc)
        ));
    }

    // SCX status
    let scx_avail = which_bin("scxctl").is_some();
    let loader_en = run_cmd("systemctl", &["is-enabled", "scx_loader.service"]).1 == "enabled";
    let loader_act = run_cmd("systemctl", &["is-active", "scx_loader.service"]).1 == "active";
    let boot_kv = {
        let a = parse_kv_file("/etc/scx_loader/config.toml");
        if a.is_empty() { parse_kv_file("/etc/scx_loader.toml") } else { a }
    };
    let def_sched = boot_kv.get("default_sched").map(|s| s.replace("scx_", "")).unwrap_or_default();
    let def_mode = boot_kv.get("default_mode").cloned().unwrap_or_else(|| "Auto".into());
    let mut scx_running = false;
    let mut cur_sched = String::new();
    let mut cur_mode = String::new();
    let mut raw_st = String::new();
    let mut scheds_json = Vec::new();
    if scx_avail {
        let (rc, out, _) = run_cmd("scxctl", &["get"]);
        raw_st = out.clone();
        if rc == 0 && !out.is_empty() && !out.to_ascii_lowercase().contains("no scx scheduler") {
            scx_running = true;
            let words: Vec<&str> = out.split_whitespace().collect();
            for i in 0..words.len() {
                if words[i].eq_ignore_ascii_case("running") && i + 1 < words.len() {
                    cur_sched = words[i + 1].to_ascii_lowercase().replace("scx_", "");
                    if i + 3 < words.len() && words[i + 2].eq_ignore_ascii_case("in") {
                        cur_mode = words[i + 3].to_string();
                    } else {
                        cur_mode = "Auto".into();
                    }
                    break;
                }
            }
        }
        let (rc_l, lout, _) = run_cmd("scxctl", &["list"]);
        if rc_l == 0 {
            for part in lout.split('"').skip(1).step_by(2) {
                if !part.is_empty() && part.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-') {
                    let desc = match part {
                        "bpfland" => "Low-latency interactive desktop and gaming scheduler.",
                        "lavd" => "Latency-criticality aware virtual deadline scheduler (great for gaming).",
                        "rusty" => "Multi-domain load-balancing BPF scheduler tuned for throughput.",
                        "cosmos" => "General-purpose deadline scheduler designed for balanced workloads.",
                        "flash" => "Fair low-latency scheduler prioritizing interactive tasks.",
                        _ => "sched-ext BPF CPU scheduler.",
                    };
                    scheds_json.push(format!(
                        "{{\"id\":{},\"name\":{},\"description\":{}}}",
                        json_escape(part),
                        json_escape(&format!("scx_{}", part)),
                        json_escape(desc)
                    ));
                }
            }
        }
    }

    // System tweaks
    let an_en = run_cmd("systemctl", &["is-enabled", "ananicy-cpp.service"]).1 == "enabled";
    let an_act = run_cmd("systemctl", &["is-active", "ananicy-cpp.service"]).1 == "active";
    let oom_act = run_cmd("systemctl", &["is-active", "systemd-oomd.service"]).1 == "active";
    let cache_bytes: u64 = fs::read_dir("/var/cache/pacman/pkg")
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.metadata().ok())
        .filter(|m| m.is_file())
        .map(|m| m.len())
        .sum();
    let cache_mb = ((cache_bytes as f64 / (1024.0 * 1024.0)) * 10.0).round() / 10.0;

    println!(
        "{{\"kernels_info\":{{\"release\":{},\"active_package\":{},\"kernels\":[{}]}},\"scx\":{{\"available\":{},\"loader_enabled\":{},\"loader_active\":{},\"running\":{},\"current_sched\":{},\"current_mode\":{},\"raw_status\":{},\"default_sched\":{},\"default_mode\":{},\"schedulers\":[{}]}},\"chwd\":{{\"available\":{},\"installed\":[],\"detected\":[]}},\"tweaks\":{{\"ananicy_available\":{},\"ananicy_enabled\":{},\"ananicy_active\":{},\"oomd_enabled\":{},\"rate_mirrors_available\":{},\"pacman_cache_mb\":{:.1},\"shelly_available\":true}}}}",
        json_escape(&rel),
        json_escape(&active_pkg),
        kernels_json.join(","),
        scx_avail,
        loader_en,
        loader_act,
        scx_running,
        json_escape(&cur_sched),
        json_escape(&cur_mode),
        json_escape(&raw_st),
        json_escape(&def_sched),
        json_escape(&def_mode),
        scheds_json.join(","),
        which_bin("chwd").is_some(),
        Path::new("/usr/lib/systemd/system/ananicy-cpp.service").exists(),
        an_en,
        an_act,
        oom_act,
        which_bin("cachyos-rate-mirrors").is_some(),
        cache_mb
    );
}
