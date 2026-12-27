use crate::crypto::json_escape;
use std::collections::HashSet;
use std::env;
use std::ffi::CString;
use std::fs;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, UNIX_EPOCH};

extern "C" {
    fn inotify_init1(flags: i32) -> i32;
    fn inotify_add_watch(fd: i32, pathname: *const i8, mask: u32) -> i32;
    fn read(fd: i32, buf: *mut u8, count: usize) -> isize;
    fn close(fd: i32) -> i32;
}

const IN_MODIFY: u32 = 0x0000_0002;
const IN_ATTRIB: u32 = 0x0000_0004;
const IN_CLOSE_WRITE: u32 = 0x0000_0008;
const IN_MOVED_FROM: u32 = 0x0000_0040;
const IN_MOVED_TO: u32 = 0x0000_0080;
const IN_CREATE: u32 = 0x0000_0100;
const IN_DELETE: u32 = 0x0000_0200;
const IN_DELETE_SELF: u32 = 0x0000_0400;
const IN_MOVE_SELF: u32 = 0x0000_0800;

pub fn resolve_desktop_dir() -> PathBuf {
    if let Ok(d) = env::var("XDG_DESKTOP_DIR") {
        let p = PathBuf::from(&d);
        if p.is_dir() {
            return p;
        }
    }
    let home = env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string());
    let user_dirs = Path::new(&home).join(".config/user-dirs.dirs");
    if let Ok(content) = fs::read_to_string(user_dirs) {
        for line in content.lines() {
            let t = line.trim();
            if let Some(rest) = t.strip_prefix("XDG_DESKTOP_DIR=") {
                let val = rest.trim().trim_matches('"').replace("$HOME", &home);
                let p = PathBuf::from(val);
                if p.is_dir() {
                    return p;
                }
            }
        }
    }
    Path::new(&home).join("Desktop")
}

struct DesktopItem {
    id: String,
    name: String,
    path: String,
    kind: String,
    icon: String,
    icon_path: String,
    exec: String,
    url: String,
    ext: String,
    size: u64,
    mtime: u64,
    is_dir: bool,
    is_desktop: bool,
    is_image: bool,
}

fn home_dir() -> String {
    env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string())
}

fn is_image_ext(ext: &str) -> bool {
    matches!(
        ext.trim_start_matches('.').to_ascii_lowercase().as_str(),
        "png" | "jpg" | "jpeg" | "webp" | "gif" | "bmp" | "svg"
    )
}

fn resolve_icon_path(icon: &str, kind: &str, file_path: &Path) -> String {
    if kind != "dir" && kind != "app" && kind != "link" {
        let ext = file_path
            .extension()
            .and_then(|e| e.to_str())
            .unwrap_or("");
        if is_image_ext(ext) && file_path.is_file() {
            return file_path.to_string_lossy().to_string();
        }
    }
    let icon = icon.trim();
    if icon.is_empty() {
        return String::new();
    }
    let icon_p = Path::new(icon);
    if icon_p.is_absolute() && icon_p.is_file() {
        return icon.to_string();
    }
    let home = home_dir();
    let exts = ["svg", "png", "xpm", "jpg"];
    let clean = match icon_p.extension().and_then(|e| e.to_str()) {
        Some(ext) if matches!(ext.to_ascii_lowercase().as_str(), "svg" | "png" | "xpm" | "jpg" | "jpeg" | "webp" | "ico") => {
            icon_p.file_stem().and_then(|s| s.to_str()).unwrap_or(icon)
        }
        _ => icon,
    };

    let roots = [
        format!("{}/.local/share/icons/impasto", home),
        format!("{}/.local/share/icons/hicolor", home),
        "/usr/share/icons/WhiteSur-dark".to_string(),
        "/usr/share/icons/WhiteSur".to_string(),
        "/usr/share/icons/Papirus-Dark".to_string(),
        "/usr/share/icons/Papirus".to_string(),
        "/usr/share/icons/hicolor".to_string(),
        "/usr/share/icons/Adwaita".to_string(),
    ];
    let sizes = [
        "128x128", "scalable", "256x256", "96x96", "64x64", "48x48", "32x32",
        "128", "64", "48", "32",
    ];
    let cats = if kind == "dir" {
        ["places", "apps", "mimetypes", "devices"]
    } else if kind == "app" || kind == "link" {
        ["apps", "places", "mimetypes", "devices"]
    } else {
        ["mimetypes", "apps", "places", "devices"]
    };

    for root in &roots {
        let rpath = Path::new(root);
        if !rpath.is_dir() {
            continue;
        }
        for cat in &cats {
            for sz in &sizes {
                // Standard hicolor layout: <theme>/<size>/<cat>/<name>.<ext>
                for ext in &exts {
                    let cand = rpath.join(sz).join(cat).join(format!("{}.{}", clean, ext));
                    if cand.is_file() {
                        return cand.to_string_lossy().to_string();
                    }
                    // WhiteSur layout: <theme>/<cat>/<size>/<name>.<ext>
                    let cand_alt = rpath.join(cat).join(sz).join(format!("{}.{}", clean, ext));
                    if cand_alt.is_file() {
                        return cand_alt.to_string_lossy().to_string();
                    }
                }
            }
        }
    }

    for extra_dir in [
        "/usr/share/pixmaps".to_string(),
        format!("{}/.local/share/pixmaps", home),
    ] {
        let dp = Path::new(&extra_dir);
        for ext in &exts {
            let cand = dp.join(format!("{}.{}", clean, ext));
            if cand.is_file() {
                return cand.to_string_lossy().to_string();
            }
        }
        let raw_cand = dp.join(icon);
        if raw_cand.is_file() {
            return raw_cand.to_string_lossy().to_string();
        }
    }
    String::new()
}

fn file_meta(path: &Path) -> (u64, u64) {
    match fs::metadata(path) {
        Ok(m) => {
            let sz = if m.is_dir() { 0 } else { m.len() };
            let mt = m
                .modified()
                .ok()
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_secs())
                .unwrap_or(0);
            (sz, mt)
        }
        Err(_) => (0, 0),
    }
}

fn parse_desktop_file(path: &Path) -> Option<DesktopItem> {
    let content = fs::read_to_string(path).ok()?;
    let mut in_entry = false;
    let mut no_display = false;
    let mut hidden = false;
    let mut entry_type = "Application".to_string();
    let mut name = String::new();
    let mut icon = String::new();
    let mut exec_cmd = String::new();
    let mut url = String::new();

    for raw in content.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            in_entry = line == "[Desktop Entry]";
            continue;
        }
        if !in_entry {
            continue;
        }
        if let Some((k, v)) = line.split_once('=') {
            let key = k.trim();
            let val = v.trim();
            match key {
                "NoDisplay" if val.eq_ignore_ascii_case("true") => no_display = true,
                "Hidden" if val.eq_ignore_ascii_case("true") => hidden = true,
                "Type" => entry_type = val.to_string(),
                "Name" if name.is_empty() => name = val.to_string(),
                "Icon" if icon.is_empty() => icon = val.to_string(),
                "Exec" if exec_cmd.is_empty() => exec_cmd = val.to_string(),
                "URL" if url.is_empty() => url = val.to_string(),
                _ => {}
            }
        }
    }
    if no_display || hidden {
        return None;
    }
    let fname = path.file_name()?.to_string_lossy().to_string();
    let stem = path.file_stem()?.to_string_lossy().to_string();
    let kind = if entry_type == "Link" { "link" } else { "app" }.to_string();
    if icon.is_empty() {
        icon = if entry_type == "Link" {
            "text-html".to_string()
        } else {
            "applications-other".to_string()
        };
    }
    let icon_path = resolve_icon_path(&icon, &kind, path);
    let (size, mtime) = file_meta(path);
    Some(DesktopItem {
        id: fname,
        name: if name.is_empty() { stem } else { name },
        path: path.to_string_lossy().to_string(),
        kind,
        icon,
        icon_path,
        exec: exec_cmd,
        url,
        ext: ".desktop".to_string(),
        size,
        mtime,
        is_dir: false,
        is_desktop: true,
        is_image: false,
    })
}

fn file_icon_for(path: &Path) -> &'static str {
    if path.is_dir() {
        return "folder";
    }
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    match ext.as_str() {
        "png" | "jpg" | "jpeg" | "webp" | "gif" | "svg" | "bmp" => "image-x-generic",
        "mp4" | "mkv" | "webm" | "mov" | "avi" => "video-x-generic",
        "mp3" | "wav" | "ogg" | "flac" | "m4a" | "opus" => "audio-x-generic",
        "pdf" => "application-pdf",
        "zip" | "tar" | "gz" | "xz" | "7z" | "rar" | "zst" => "package-x-generic",
        "exe" | "msi" | "msix" | "msixbundle" => "application-x-ms-dos-executable",
        "md" | "txt" | "log" | "json" | "toml" | "yaml" | "yml" => "text-plain",
        _ => "text-x-generic",
    }
}

fn list_desktop_json() -> String {
    let desktop = resolve_desktop_dir();
    let Ok(rd) = fs::read_dir(&desktop) else {
        return "[]".to_string();
    };
    let mut paths: Vec<PathBuf> = rd.flatten().map(|e| e.path()).collect();
    let mut desktop_stems = HashSet::new();
    for p in &paths {
        if p.extension()
            .and_then(|e| e.to_str())
            .map(|s| s.eq_ignore_ascii_case("desktop"))
            .unwrap_or(false)
        {
            if let Some(stem) = p.file_stem().and_then(|s| s.to_str()) {
                desktop_stems.insert(stem.to_lowercase());
            }
        }
    }

    paths.sort_by(|a, b| {
        let a_dir = a.is_dir();
        let b_dir = b.is_dir();
        let a_desk = a
            .extension()
            .and_then(|e| e.to_str())
            .map(|s| s.eq_ignore_ascii_case("desktop"))
            .unwrap_or(false);
        let b_desk = b
            .extension()
            .and_then(|e| e.to_str())
            .map(|s| s.eq_ignore_ascii_case("desktop"))
            .unwrap_or(false);
        let a_name = a
            .file_name()
            .map(|s| s.to_string_lossy().to_lowercase())
            .unwrap_or_default();
        let b_name = b
            .file_name()
            .map(|s| s.to_string_lossy().to_lowercase())
            .unwrap_or_default();
        (!a_dir, !a_desk, a_name).cmp(&(!b_dir, !b_desk, b_name))
    });

    let mut items = Vec::new();
    for p in paths {
        let Some(fname_os) = p.file_name() else { continue };
        let fname = fname_os.to_string_lossy().to_string();
        if fname.starts_with('.') {
            continue;
        }
        let ext = p
            .extension()
            .and_then(|e| e.to_str())
            .map(|s| format!(".{}", s.to_lowercase()))
            .unwrap_or_default();
        if ext == ".lnk" {
            if let Some(stem) = p.file_stem().and_then(|s| s.to_str()) {
                if desktop_stems.contains(&stem.to_lowercase()) {
                    continue;
                }
            }
        }
        if ext == ".desktop" {
            if let Some(parsed) = parse_desktop_file(&p) {
                items.push(parsed);
            }
        } else if p.is_dir() {
            let (size, mtime) = file_meta(&p);
            let icon_path = resolve_icon_path("folder", "dir", &p);
            items.push(DesktopItem {
                id: fname.clone(),
                name: fname,
                path: p.to_string_lossy().to_string(),
                kind: "dir".to_string(),
                icon: "folder".to_string(),
                icon_path,
                exec: String::new(),
                url: String::new(),
                ext: String::new(),
                size,
                mtime,
                is_dir: true,
                is_desktop: false,
                is_image: false,
            });
        } else {
            let (size, mtime) = file_meta(&p);
            let icon = file_icon_for(&p).to_string();
            let is_img = is_image_ext(&ext);
            let icon_path = resolve_icon_path(&icon, "file", &p);
            items.push(DesktopItem {
                id: fname.clone(),
                name: fname,
                path: p.to_string_lossy().to_string(),
                kind: "file".to_string(),
                icon,
                icon_path,
                exec: String::new(),
                url: String::new(),
                ext,
                size,
                mtime,
                is_dir: false,
                is_desktop: false,
                is_image: is_img,
            });
        }
    }

    let entries_json: Vec<String> = items
        .iter()
        .map(|it| {
            let _ = (it.is_dir, it.is_desktop);
            format!(
                "{{\"ext\":{},\"exec\":{},\"icon\":{},\"icon_path\":{},\"id\":{},\"is_image\":{},\"kind\":{},\"mtime\":{},\"name\":{},\"path\":{},\"size\":{},\"url\":{}}}",
                json_escape(&it.ext),
                json_escape(&it.exec),
                json_escape(&it.icon),
                json_escape(&it.icon_path),
                json_escape(&it.id),
                it.is_image,
                json_escape(&it.kind),
                it.mtime,
                json_escape(&it.name),
                json_escape(&it.path),
                it.size,
                json_escape(&it.url),
            )
        })
        .collect();
    format!("[{}]", entries_json.join(","))
}

fn spawn_detached(cmd: &str, args: &[String]) {
    let _ = Command::new(cmd)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

fn split_desktop_exec(exec_line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut in_quote: Option<char> = None;
    let mut escaped = false;
    for ch in exec_line.chars() {
        if escaped {
            cur.push(ch);
            escaped = false;
            continue;
        }
        if ch == '\\' && in_quote != Some('\'') {
            escaped = true;
            continue;
        }
        match in_quote {
            Some(q) if ch == q => in_quote = None,
            Some(_) => cur.push(ch),
            None if ch == '"' || ch == '\'' => in_quote = Some(ch),
            None if ch.is_whitespace() => {
                if !cur.is_empty() {
                    out.push(std::mem::take(&mut cur));
                }
            }
            None => cur.push(ch),
        }
    }
    if !cur.is_empty() {
        out.push(cur);
    }
    out.into_iter()
        .filter(|t| !matches!(t.as_str(), "%u" | "%U" | "%f" | "%F" | "%i" | "%c" | "%k"))
        .collect()
}

fn open_entry(path_str: &str) {
    let p = Path::new(path_str);
    if p.extension()
        .and_then(|e| e.to_str())
        .map(|s| s.eq_ignore_ascii_case("desktop"))
        .unwrap_or(false)
        && p.is_file()
    {
        if let Some(parsed) = parse_desktop_file(p) {
            if !parsed.url.is_empty() {
                spawn_detached("xdg-open", &[parsed.url]);
                return;
            }
            if let Ok(st) = Command::new("gio")
                .args(["launch", path_str])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
            {
                if st.success() {
                    return;
                }
            }
            if !parsed.exec.is_empty() {
                let toks = split_desktop_exec(&parsed.exec);
                if let Some((prog, rest)) = toks.split_first() {
                    spawn_detached(prog, rest);
                    return;
                }
            }
        }
    }
    spawn_detached("xdg-open", &[path_str.to_string()]);
}

fn unique_dest(dir: &Path, file_name: &str) -> PathBuf {
    let candidate = dir.join(file_name);
    if !candidate.exists() {
        return candidate;
    }
    let p = Path::new(file_name);
    let stem = p.file_stem().and_then(|s| s.to_str()).unwrap_or(file_name);
    let ext = p.extension().and_then(|s| s.to_str());
    for idx in 2..=999 {
        let name = match ext {
            Some(e) if !e.is_empty() => format!("{} ({}).{}", stem, idx, e),
            _ => format!("{} ({})", stem, idx),
        };
        let next = dir.join(name);
        if !next.exists() {
            return next;
        }
    }
    dir.join(file_name)
}

fn paste_clipboard_to_desktop() -> (bool, String, String) {
    let desktop = resolve_desktop_dir();
    let _ = fs::create_dir_all(&desktop);

    if let Ok(out) = Command::new("wl-paste")
        .args(["--no-newline", "--type", "text/uri-list"])
        .output()
    {
        if out.status.success() {
            let text = String::from_utf8_lossy(&out.stdout);
            let mut copied = Vec::new();
            for line in text.lines() {
                let line = line.trim();
                if line.is_empty() || line.starts_with('#') {
                    continue;
                }
                let raw_path = line.strip_prefix("file://").unwrap_or(line);
                let src = PathBuf::from(raw_path);
                if !src.exists() {
                    continue;
                }
                let Some(fname) = src.file_name().and_then(|n| n.to_str()) else {
                    continue;
                };
                let dst = unique_dest(&desktop, fname);
                if let Ok(st) = Command::new("cp").arg("-a").arg(&src).arg(&dst).status() {
                    if st.success() {
                        copied.push(dst.to_string_lossy().to_string());
                    }
                }
            }
            if !copied.is_empty() {
                return (true, copied[0].clone(), String::new());
            }
        }
    }

    if let Ok(out) = Command::new("wl-paste").output() {
        if out.status.success() && !out.stdout.is_empty() {
            let text = String::from_utf8_lossy(&out.stdout);
            let trimmed = text.trim();
            // If user copied a raw filesystem path in terminal/editor, copy that item cleanly.
            let as_path = Path::new(trimmed);
            if trimmed.starts_with('/') && !trimmed.contains('\n') && as_path.exists() {
                if let Some(fname) = as_path.file_name().and_then(|n| n.to_str()) {
                    let dst = unique_dest(&desktop, fname);
                    if let Ok(st) = Command::new("cp").arg("-a").arg(as_path).arg(&dst).status() {
                        if st.success() {
                            return (true, dst.to_string_lossy().to_string(), String::new());
                        }
                    }
                }
            }
            let dst = unique_dest(&desktop, "Pasted Note.txt");
            if fs::write(&dst, &out.stdout).is_ok() {
                return (true, dst.to_string_lossy().to_string(), String::new());
            }
        }
    }

    (false, String::new(), "Nothing pasteable in clipboard".to_string())
}

fn watch_loop() {
    let desktop = resolve_desktop_dir();
    let _ = fs::create_dir_all(&desktop);
    let mut last_json = list_desktop_json();
    println!("{}", last_json);
    let _ = io::stdout().flush();

    let fd = unsafe { inotify_init1(0) };
    if fd >= 0 {
        if let Ok(c_path) = CString::new(desktop.as_os_str().as_bytes()) {
            let mask = IN_CREATE
                | IN_DELETE
                | IN_MOVED_FROM
                | IN_MOVED_TO
                | IN_MODIFY
                | IN_ATTRIB
                | IN_CLOSE_WRITE
                | IN_DELETE_SELF
                | IN_MOVE_SELF;
            let wd = unsafe { inotify_add_watch(fd, c_path.as_ptr(), mask) };
            if wd >= 0 {
                let mut buf = [0u8; 4096];
                loop {
                    let n = unsafe { read(fd, buf.as_mut_ptr(), buf.len()) };
                    if n <= 0 {
                        break;
                    }
                    thread::sleep(Duration::from_millis(90));
                    let next_json = list_desktop_json();
                    if next_json != last_json {
                        println!("{}", next_json);
                        if io::stdout().flush().is_err() {
                            break;
                        }
                        last_json = next_json;
                    }
                }
            }
        }
        unsafe { close(fd) };
    }

    loop {
        thread::sleep(Duration::from_millis(2500));
        let next_json = list_desktop_json();
        if next_json != last_json {
            println!("{}", next_json);
            if io::stdout().flush().is_err() {
                break;
            }
            last_json = next_json;
        }
    }
}

pub fn run(args: &[String]) {
    let cmd = args.first().map(|s| s.as_str()).unwrap_or("list");
    match cmd {
        "list" => println!("{}", list_desktop_json()),
        "watch" => watch_loop(),
        "open" if args.len() > 1 => {
            open_entry(&args[1]);
            println!("{{\"ok\":true}}");
        }
        "open-folder" => {
            let d = resolve_desktop_dir();
            open_entry(&d.to_string_lossy());
            println!("{{\"ok\":true}}");
        }
        "trash" if args.len() > 1 => {
            let out = Command::new("gio").args(["trash", &args[1]]).output();
            match out {
                Ok(r) => println!(
                    "{{\"ok\":{},\"error\":{}}}",
                    r.status.success(),
                    json_escape(String::from_utf8_lossy(&r.stderr).trim())
                ),
                Err(e) => println!("{{\"ok\":false,\"error\":{}}}", json_escape(&e.to_string())),
            }
        }
        "new-folder" => {
            let base = resolve_desktop_dir();
            let _ = fs::create_dir_all(&base);
            let name = args.get(1).map(|s| s.as_str()).unwrap_or("New Folder");
            let target = unique_dest(&base, name);
            let ok = fs::create_dir_all(&target).is_ok();
            println!(
                "{{\"ok\":{},\"path\":{}}}",
                ok,
                json_escape(&target.to_string_lossy())
            );
        }
        "new-file" => {
            let base = resolve_desktop_dir();
            let _ = fs::create_dir_all(&base);
            let name = args.get(1).map(|s| s.as_str()).unwrap_or("Untitled.txt");
            let target = unique_dest(&base, name);
            let ok = fs::write(&target, b"").is_ok();
            println!(
                "{{\"ok\":{},\"path\":{}}}",
                ok,
                json_escape(&target.to_string_lossy())
            );
        }
        "rename" if args.len() > 2 => {
            let src = Path::new(&args[1]);
            let new_name = args[2].trim();
            if new_name.is_empty()
                || new_name == "."
                || new_name == ".."
                || new_name.contains('/')
                || new_name.contains('\0')
            {
                println!("{{\"ok\":false,\"error\":\"invalid filename\"}}");
                return;
            }
            if let Some(parent) = src.parent() {
                let dst = parent.join(new_name);
                if dst == src {
                    println!(
                        "{{\"ok\":true,\"path\":{}}}",
                        json_escape(&dst.to_string_lossy())
                    );
                    return;
                }
                if dst.exists() {
                    println!("{{\"ok\":false,\"error\":\"an item with that name already exists\"}}");
                    return;
                }
                match fs::rename(src, &dst) {
                    Ok(()) => println!(
                        "{{\"ok\":true,\"path\":{}}}",
                        json_escape(&dst.to_string_lossy())
                    ),
                    Err(e) => println!(
                        "{{\"ok\":false,\"error\":{}}}",
                        json_escape(&e.to_string())
                    ),
                }
            } else {
                println!("{{\"ok\":false,\"error\":\"invalid path\"}}");
            }
        }
        "paste" => {
            let (ok, path, error) = paste_clipboard_to_desktop();
            println!(
                "{{\"ok\":{},\"path\":{},\"error\":{}}}",
                ok,
                json_escape(&path),
                json_escape(&error)
            );
        }
        _ => {
            println!("{{\"error\":{}}}", json_escape(&format!("unknown command: {}", cmd)));
        }
    }
}
