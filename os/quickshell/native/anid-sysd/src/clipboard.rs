use crate::crypto::{json_escape, sha256_hex};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::io::AsRawFd;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

extern "C" {
    fn flock(fd: i32, operation: i32) -> i32;
    fn kill(pid: i32, sig: i32) -> i32;
}

const LOCK_EX: i32 = 2;
const KEEP_DEFAULT: usize = 200;
const PREVIEW_LEN: usize = 240;
const LIMIT_BYTES: usize = 16 * 1024 * 1024;
const SECRET_MIME: &str = "x-kde-passwordManagerHint";

#[derive(Clone)]
struct ClipEntry {
    key: String,
    hash: String,
    kind: String,
    mime: String,
    file: String,
    preview: String,
    bytes: usize,
    copied: u64,
}

fn state_dir() -> PathBuf {
    if let Ok(d) = env::var("XDG_STATE_HOME") {
        if !d.is_empty() {
            return PathBuf::from(d).join("quickshell");
        }
    }
    let home = env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string());
    Path::new(&home).join(".local/state/quickshell")
}

fn store_path() -> PathBuf {
    state_dir().join("clipboard.json")
}

fn payload_dir() -> PathBuf {
    state_dir().join("clipboard")
}

fn lock_store() -> Option<fs::File> {
    let dir = state_dir();
    let _ = fs::create_dir_all(&dir);
    let _ = fs::create_dir_all(payload_dir());
    let file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(dir.join("clipboard.lock"))
        .ok()?;
    unsafe {
        flock(file.as_raw_fd(), LOCK_EX);
    }
    Some(file)
}

fn extract_str(obj: &str, key: &str) -> String {
    let pat = format!("\"{}\"", key);
    let Some(idx) = obj.find(&pat) else {
        return String::new();
    };
    let rest = &obj[idx + pat.len()..];
    let Some(colon) = rest.find(':') else {
        return String::new();
    };
    let after = rest[colon + 1..].trim_start();
    if !after.starts_with('"') {
        return String::new();
    }
    let mut out = String::new();
    let mut chars = after[1..].chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            if let Some(esc) = chars.next() {
                match esc {
                    'n' => out.push('\n'),
                    'r' => out.push('\r'),
                    't' => out.push('\t'),
                    _ => out.push(esc),
                }
            }
        } else if c == '"' {
            break;
        } else {
            out.push(c);
        }
    }
    out
}

fn extract_u64(obj: &str, key: &str) -> u64 {
    let pat = format!("\"{}\"", key);
    let Some(idx) = obj.find(&pat) else {
        return 0;
    };
    let rest = &obj[idx + pat.len()..];
    let Some(colon) = rest.find(':') else {
        return 0;
    };
    let after = rest[colon + 1..].trim_start();
    let digits: String = after.chars().take_while(|c| c.is_ascii_digit()).collect();
    digits.parse::<u64>().unwrap_or(0)
}

fn load_entries() -> Vec<ClipEntry> {
    let Ok(raw) = fs::read_to_string(store_path()) else {
        return Vec::new();
    };
    let Some(arr_start) = raw.find('[') else {
        return Vec::new();
    };
    let rest = &raw[arr_start + 1..];
    let mut out = Vec::new();
    let mut depth = 0i32;
    let mut in_str = false;
    let mut esc = false;
    let mut obj_start = None;

    for (i, ch) in rest.char_indices() {
        if in_str {
            if esc {
                esc = false;
            } else if ch == '\\' {
                esc = true;
            } else if ch == '"' {
                in_str = false;
            }
        } else {
            match ch {
                '"' => in_str = true,
                '{' => {
                    if depth == 0 {
                        obj_start = Some(i);
                    }
                    depth += 1;
                }
                '}' => {
                    depth -= 1;
                    if depth == 0 {
                        if let Some(s) = obj_start {
                            let slice = &rest[s..=i];
                            let key = extract_str(slice, "key");
                            let file = extract_str(slice, "file");
                            if !key.is_empty() && !file.is_empty() {
                                out.push(ClipEntry {
                                    key,
                                    hash: extract_str(slice, "hash"),
                                    kind: extract_str(slice, "kind"),
                                    mime: extract_str(slice, "mime"),
                                    file,
                                    preview: extract_str(slice, "preview"),
                                    bytes: extract_u64(slice, "bytes") as usize,
                                    copied: extract_u64(slice, "copied"),
                                });
                            }
                        }
                        obj_start = None;
                    }
                }
                _ => {}
            }
        }
    }
    out
}

fn save_entries(entries: &[ClipEntry]) {
    let path = store_path();
    let staging = path.with_extension(format!("json.{}.part", std::process::id()));
    let items: Vec<String> = entries
        .iter()
        .map(|e| {
            format!(
                "{{\"key\":{},\"hash\":{},\"kind\":{},\"mime\":{},\"file\":{},\"preview\":{},\"bytes\":{},\"copied\":{}}}",
                json_escape(&e.key),
                json_escape(&e.hash),
                json_escape(&e.kind),
                json_escape(&e.mime),
                json_escape(&e.file),
                json_escape(&e.preview),
                e.bytes,
                e.copied
            )
        })
        .collect();
    let body = format!("{{\"entries\":[{}]}}", items.join(","));
    if let Ok(mut f) = fs::File::create(&staging) {
        let _ = f.write_all(body.as_bytes());
        let _ = f.sync_all();
        let _ = fs::rename(&staging, &path);
    }
}

fn offered_types() -> Vec<String> {
    let Ok(out) = Command::new("wl-paste").arg("--list-types").output() else {
        return Vec::new();
    };
    String::from_utf8_lossy(&out.stdout)
        .lines()
        .map(|l| l.trim().to_string())
        .filter(|l| !l.is_empty())
        .collect()
}

fn suffix_for_mime(mime: &str, kind: &str) -> &'static str {
    match mime {
        "image/png" => ".png",
        "image/jpeg" => ".jpg",
        "image/webp" => ".webp",
        "image/gif" => ".gif",
        "image/bmp" => ".bmp",
        "image/tiff" => ".tiff",
        _ => {
            if kind == "text" {
                ".txt"
            } else {
                ".bin"
            }
        }
    }
}

fn pick_image_type(offered: &[String]) -> String {
    let preferred = [
        "image/png",
        "image/jpeg",
        "image/webp",
        "image/gif",
        "image/bmp",
        "image/tiff",
    ];
    for p in preferred {
        if offered.iter().any(|o| o == p) {
            return p.to_string();
        }
    }
    offered
        .iter()
        .find(|o| o.starts_with("image/"))
        .cloned()
        .unwrap_or_default()
}

fn preview_of(body: &[u8]) -> String {
    let Ok(text) = std::str::from_utf8(body) else {
        return String::new();
    };
    let collapsed = text.split_whitespace().collect::<Vec<_>>().join(" ");
    collapsed.chars().take(PREVIEW_LEN).collect()
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn discard_payload(file: &str, remaining: &[ClipEntry]) {
    if remaining.iter().any(|e| e.file == file) {
        return;
    }
    let _ = fs::remove_file(file);
}

fn store(keep: usize, keep_images: bool) {
    let state = env::var("CLIPBOARD_STATE").unwrap_or_else(|_| "data".to_string());
    if state != "data" {
        return;
    }
    let offered = offered_types();
    if offered.iter().any(|t| t.contains(SECRET_MIME)) {
        return;
    }
    let mut stdin_bytes = Vec::new();
    let _ = io::stdin().read_to_end(&mut stdin_bytes);

    let img_mime = pick_image_type(&offered);
    let (body, mime, kind) = if img_mime.is_empty() {
        (
            stdin_bytes,
            "text/plain;charset=utf-8".to_string(),
            "text".to_string(),
        )
    } else {
        if !keep_images {
            return;
        }
        let Ok(out) = Command::new("wl-paste")
            .args(["--no-newline", "--type", &img_mime])
            .output()
        else {
            return;
        };
        if !out.status.success() || out.stdout.is_empty() {
            return;
        }
        (out.stdout, img_mime, "image".to_string())
    };

    if body.is_empty() || body.len() > LIMIT_BYTES {
        return;
    }
    if kind == "text" && body.iter().all(|b| b.is_ascii_whitespace()) {
        return;
    }

    let digest = sha256_hex(&body);
    let _lock = lock_store();
    let mut entries = load_entries();

    if let Some(pos) = entries.iter().position(|e| e.hash == digest) {
        let mut item = entries.remove(pos);
        item.copied = now_ms();
        entries.insert(0, item);
        save_entries(&entries);
        return;
    }

    let key = format!("clip-{}", &digest[..12]);
    let suffix = suffix_for_mime(&mime, &kind);
    let path = payload_dir().join(format!("{}{}", key, suffix));
    if fs::write(&path, &body).is_err() {
        return;
    }

    let preview = if kind == "text" {
        preview_of(&body)
    } else {
        String::new()
    };
    entries.insert(
        0,
        ClipEntry {
            key,
            hash: digest,
            kind,
            mime,
            file: path.to_string_lossy().to_string(),
            preview,
            bytes: body.len(),
            copied: now_ms(),
        },
    );

    let max_keep = keep.max(1);
    while entries.len() > max_keep {
        if let Some(evicted) = entries.pop() {
            discard_payload(&evicted.file, &entries);
        }
    }
    save_entries(&entries);
}

fn restore(key: &str) {
    let entry = {
        let _lock = lock_store();
        load_entries().into_iter().find(|e| e.key == key)
    };
    let Some(e) = entry else {
        println!("{{\"restored\":false}}");
        return;
    };
    let Ok(file) = fs::File::open(&e.file) else {
        println!("{{\"restored\":false}}");
        return;
    };
    let st = Command::new("wl-copy")
        .args(["--type", &e.mime])
        .stdin(Stdio::from(file))
        .status();
    if st.map(|s| s.success()).unwrap_or(false) {
        println!("{{\"restored\":true,\"key\":{}}}", json_escape(key));
    } else {
        println!("{{\"restored\":false}}");
    }
}

fn forget(key: &str) {
    let _lock = lock_store();
    let mut entries = load_entries();
    let Some(pos) = entries.iter().position(|e| e.key == key) else {
        println!("{{\"forgotten\":false}}");
        return;
    };
    let removed = entries.remove(pos);
    discard_payload(&removed.file, &entries);
    save_entries(&entries);
    println!("{{\"forgotten\":true,\"key\":{}}}", json_escape(key));
}

fn wipe() {
    {
        let _lock = lock_store();
        let entries = load_entries();
        for e in &entries {
            let _ = fs::remove_file(&e.file);
        }
        save_entries(&[]);
    }
    let _ = Command::new("wl-copy").arg("--clear").status();
    println!("{{\"wiped\":true}}");
}

fn displace_watcher() {
    let rt = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let pidfile = Path::new(&rt).join("impasto-clipboard.pid");
    if let Ok(s) = fs::read_to_string(&pidfile) {
        if let Ok(prev) = s.trim().parse::<i32>() {
            if prev > 0 && prev != (std::process::id() as i32) {
                if let Ok(cmd) = fs::read(format!("/proc/{}/cmdline", prev)) {
                    let cs = String::from_utf8_lossy(&cmd);
                    if cs.contains("clipboard") || cs.contains("wl-paste") {
                        unsafe {
                            kill(prev, 15);
                        }
                    }
                }
            }
        }
    }
    let _ = fs::write(&pidfile, format!("{}\n", std::process::id()));
}

pub fn run(args: &[String]) {
    let action = args.first().map(|s| s.as_str()).unwrap_or("watch");
    let rest = if args.len() > 1 { &args[1..] } else { &[] };

    let mut keep = KEEP_DEFAULT;
    if let Some(pos) = rest.iter().position(|a| a == "--keep") {
        if let Some(val) = rest.get(pos + 1).and_then(|v| v.parse::<usize>().ok()) {
            keep = val.max(1);
        }
    }
    let keep_images = !rest.iter().any(|a| a == "--no-images");

    match action {
        "watch" => {
            displace_watcher();
            let exe = env::current_exe().unwrap_or_else(|_| PathBuf::from("/home/sadman/.local/bin/anid-sysd"));
            let mut cmd_args = vec![
                "--watch".to_string(),
                exe.to_string_lossy().to_string(),
                "clipboard".to_string(),
                "store".to_string(),
            ];
            cmd_args.extend_from_slice(rest);
            let _ = Command::new("wl-paste").args(&cmd_args).exec();
        }
        "store" => store(keep, keep_images),
        "restore" if !rest.is_empty() => restore(&rest[0]),
        "forget" if !rest.is_empty() => forget(&rest[0]),
        "wipe" => wipe(),
        _ => {
            println!("{{\"error\":{}}}", json_escape(&format!("No such action: {}", action)));
        }
    }
}
