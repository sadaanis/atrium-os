// Atrium OS — Native Media Library, Metadata & Non-Destructive Editor (anid-sysd media)
// Replaces photos_indexer.py and adds full video, EXIF/ffprobe info, ImageMagick & FFmpeg editing.

use crate::json::{parse_json, JsonVal};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

fn j_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

const IMAGE_EXTS: &[&str] = &[
    "png", "jpg", "jpeg", "webp", "gif", "bmp", "avif", "heic", "heif", "tiff", "tif", "svg", "jxl",
];
const VIDEO_EXTS: &[&str] = &["mp4", "mkv", "webm", "mov", "avi", "m4v", "ts", "flv", "wmv"];

const SKIP_DIRS: &[&str] = &[
    ".git",
    ".cache",
    ".local",
    ".config",
    ".cargo",
    ".rustup",
    ".npm",
    ".mozilla",
    ".steam",
    "node_modules",
    "target",
    "__pycache__",
    ".venv",
    "venv",
    "Trash",
];

fn home_dir() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string()))
}

fn state_dir() -> PathBuf {
    let p = home_dir().join(".local/state/atrium-photos");
    let _ = fs::create_dir_all(&p);
    p
}

fn thumb_cache_dir() -> PathBuf {
    let p = home_dir().join(".cache/atrium-media-thumbs");
    let _ = fs::create_dir_all(&p);
    p
}

fn favs_path() -> PathBuf {
    let new_p = state_dir().join("favorites.json");
    if new_p.exists() {
        return new_p;
    }
    // Migrate legacy favorites if present
    let old_p = home_dir().join(".local/state/anidos-photos/favorites.json");
    if old_p.exists() {
        let _ = fs::copy(&old_p, &new_p);
    }
    new_p
}

fn load_favorites() -> HashSet<String> {
    let mut set = HashSet::new();
    if let Ok(raw) = fs::read_to_string(favs_path()) {
        if let Some(JsonVal::Arr(arr)) = parse_json(&raw) {
            for v in arr {
                if let Some(s) = v.as_str() {
                    set.insert(s.to_string());
                }
            }
        }
    }
    set
}

fn save_favorites(favs: &HashSet<String>) {
    let mut sorted: Vec<&String> = favs.iter().collect();
    sorted.sort();
    let items: Vec<String> = sorted.into_iter().map(|s| format!("\"{}\"", j_escape(s))).collect();
    let _ = fs::write(favs_path(), format!("[{}]\n", items.join(",")));
}

fn ext_lower(p: &Path) -> String {
    p.extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase()
}

fn media_kind(p: &Path) -> Option<&'static str> {
    let e = ext_lower(p);
    if IMAGE_EXTS.contains(&e.as_str()) {
        Some("image")
    } else if VIDEO_EXTS.contains(&e.as_str()) {
        Some("video")
    } else {
        None
    }
}

fn human_size(bytes: u64) -> String {
    if bytes < 1024 {
        format!("{} B", bytes)
    } else if bytes < 1024 * 1024 {
        format!("{:.1} KB", bytes as f64 / 1024.0)
    } else if bytes < 1024 * 1024 * 1024 {
        format!("{:.1} MB", bytes as f64 / (1024.0 * 1024.0))
    } else {
        format!("{:.2} GB", bytes as f64 / (1024.0 * 1024.0 * 1024.0))
    }
}

fn file_url(p: &Path) -> String {
    let s = p.to_string_lossy();
    let mut out = String::from("file://");
    for b in s.as_bytes() {
        match *b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'/' | b'-' | b'_' | b'.' | b'~' => {
                out.push(*b as char);
            }
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

fn decode_uri(input: &str) -> PathBuf {
    let trimmed = input.trim();
    let raw = if let Some(stripped) = trimmed.strip_prefix("file://") {
        stripped
    } else {
        trimmed
    };
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    let decoded = String::from_utf8_lossy(&out).to_string();
    let p = PathBuf::from(&decoded);
    fs::canonicalize(&p).unwrap_or(p)
}

fn fnv1a_hex(s: &str) -> String {
    let mut h: u64 = 0xcbf29ce484222325;
    for b in s.as_bytes() {
        h ^= *b as u64;
        h = h.wrapping_mul(0x100000001b3);
    }
    format!("{:016x}", h)
}

fn cached_thumb_path(path: &Path, mtime: i64) -> PathBuf {
    let key = format!("{}@{}", path.to_string_lossy(), mtime);
    thumb_cache_dir().join(format!("{}.jpg", fnv1a_hex(&key)))
}

fn ensure_video_thumb(path: &Path, mtime: i64) -> String {
    let thumb = cached_thumb_path(path, mtime);
    if thumb.exists() {
        return file_url(&thumb);
    }
    let failed = thumb.with_extension("failed");
    if failed.exists() {
        return String::new();
    }
    // Fast thumbnailer (non-fatal if absent)
    let ok = Command::new("ffmpegthumbnailer")
        .args([
            "-i",
            &path.to_string_lossy(),
            "-o",
            &thumb.to_string_lossy(),
            "-s",
            "360",
            "-q",
            "7",
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if ok && thumb.exists() {
        return file_url(&thumb);
    }
    // Fallback to single-frame ffmpeg grab
    let _ = Command::new("ffmpeg")
        .args([
            "-y",
            "-ss",
            "00:00:01",
            "-i",
            &path.to_string_lossy(),
            "-frames:v",
            "1",
            "-vf",
            "scale=360:-2",
            &thumb.to_string_lossy(),
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    if thumb.exists() {
        file_url(&thumb)
    } else {
        let _ = fs::write(&failed, b"");
        String::new()
    }
}

fn ensure_image_thumb(path: &Path, mtime: i64) -> String {
    let thumb = cached_thumb_path(path, mtime);
    if thumb.exists() {
        return file_url(&thumb);
    }
    let failed = thumb.with_extension("fail");
    if failed.exists() {
        return file_url(path);
    }
    if let Some(p) = thumb.parent() {
        let _ = fs::create_dir_all(p);
    }
    let tmp = thumb.with_extension("tmp.jpg");
    let status = Command::new("magick")
        .args([
            "-define",
            "jpeg:size=768x768",
            &path.to_string_lossy(),
            "-auto-orient",
            "-thumbnail",
            "420x420>",
            "-strip",
            "-quality",
            "82",
            &tmp.to_string_lossy(),
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    if status.map(|s| s.success()).unwrap_or(false) && tmp.exists() {
        let _ = fs::rename(&tmp, &thumb);
        return file_url(&thumb);
    }
    let _ = fs::remove_file(&tmp);
    let _ = fs::write(&failed, b"");
    file_url(path)
}

fn cmd_thumbs_batch(paths: &[String]) {
    use std::sync::{Arc, Mutex};
    let queue: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(paths.to_vec()));
    let results: Arc<Mutex<Vec<(String, String)>>> = Arc::new(Mutex::new(Vec::new()));
    let workers = 6.min(paths.len().max(1));
    let mut handles = Vec::new();
    for _ in 0..workers {
        let q = Arc::clone(&queue);
        let res = Arc::clone(&results);
        handles.push(std::thread::spawn(move || loop {
            let next = q.lock().ok().and_then(|mut v| v.pop());
            let Some(p_str) = next else { break };
            let p = Path::new(&p_str);
            let Ok(meta) = fs::metadata(p) else { continue };
            let mtime = meta.modified().ok().and_then(|t| t.duration_since(UNIX_EPOCH).ok()).map(|d| d.as_secs() as i64).unwrap_or(0);
            let kind = media_kind(p).unwrap_or("");
            let url = if kind == "video" {
                ensure_video_thumb(p, mtime)
            } else {
                ensure_image_thumb(p, mtime)
            };
            if !url.is_empty() {
                if let Ok(mut g) = res.lock() {
                    g.push((p_str, url));
                }
            }
        }));
    }
    for h in handles {
        let _ = h.join();
    }
    let out = results.lock().map(|g| g.clone()).unwrap_or_default();
    let pairs: Vec<String> = out
        .into_iter()
        .map(|(k, v)| format!("\"{}\":\"{}\"", j_escape(&k), j_escape(&v)))
        .collect();
    println!("{{\"ok\":true,\"thumbs\":{{{}}}}}", pairs.join(","));
}

fn format_date_parts(epoch_secs: i64) -> (String, String, String) {
    // Convert Unix timestamp to YYYY-MM-DD, human date label, HH:MM using UTC/local offset via libc
    unsafe extern "C" {
        fn localtime_r(timep: *const i64, result: *mut Tm) -> *mut Tm;
    }
    #[repr(C)]
    #[derive(Default)]
    struct Tm {
        tm_sec: i32,
        tm_min: i32,
        tm_hour: i32,
        tm_mday: i32,
        tm_mon: i32,
        tm_year: i32,
        tm_wday: i32,
        tm_yday: i32,
        tm_isdst: i32,
        tm_gmtoff: i64,
        tm_zone: *const i8,
    }
    let mut tm = Tm::default();
    let t = epoch_secs;
    unsafe {
        localtime_r(&t, &mut tm);
    }
    let year = tm.tm_year + 1900;
    let mon = (tm.tm_mon + 1).clamp(1, 12);
    let day = tm.tm_mday.clamp(1, 31);
    let months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    let date_key = format!("{:04}-{:02}-{:02}", year, mon, day);
    let date_label = format!("{} {}, {}", months[(mon - 1) as usize], day, year);
    let time_label = format!("{:02}:{:02}", tm.tm_hour.clamp(0, 23), tm.tm_min.clamp(0, 59));
    (date_key, date_label, time_label)
}

#[derive(Clone)]
struct MediaItem {
    path: String,
    url: String,
    thumb_url: String,
    name: String,
    kind: &'static str,
    ext: String,
    folder_path: String,
    folder_name: String,
    source_tag: String,
    size_bytes: u64,
    size_human: String,
    mtime: i64,
    date_key: String,
    date_label: String,
    time_label: String,
    resolution: String,
    duration: String,
    favorite: bool,
}

impl MediaItem {
    fn to_json(&self) -> String {
        format!(
            "{{\"path\":\"{}\",\"url\":\"{}\",\"thumbUrl\":\"{}\",\"name\":\"{}\",\"kind\":\"{}\",\"ext\":\"{}\",\"folderPath\":\"{}\",\"folderName\":\"{}\",\"sourceTag\":\"{}\",\"sizeBytes\":{},\"sizeHuman\":\"{}\",\"mtime\":{},\"dateKey\":\"{}\",\"dateLabel\":\"{}\",\"timeLabel\":\"{}\",\"resolution\":\"{}\",\"duration\":\"{}\",\"favorite\":{}}}",
            j_escape(&self.path),
            j_escape(&self.url),
            j_escape(&self.thumb_url),
            j_escape(&self.name),
            self.kind,
            j_escape(&self.ext),
            j_escape(&self.folder_path),
            j_escape(&self.folder_name),
            j_escape(&self.source_tag),
            self.size_bytes,
            j_escape(&self.size_human),
            self.mtime,
            j_escape(&self.date_key),
            j_escape(&self.date_label),
            j_escape(&self.time_label),
            j_escape(&self.resolution),
            j_escape(&self.duration),
            if self.favorite { "true" } else { "false" },
        )
    }
}

fn infer_source_tag(path: &Path, kind: &str) -> String {
    let lower = path.to_string_lossy().to_ascii_lowercase();
    if lower.contains("screenshot") || lower.contains("capture") || lower.contains("grim") {
        "Screenshots".to_string()
    } else if lower.contains("camera") || lower.contains("dcim") || lower.contains("webcam") {
        "Camera".to_string()
    } else if kind == "video" {
        "Videos".to_string()
    } else {
        "Photos".to_string()
    }
}

fn build_item(path: &Path, favs: &HashSet<String>, gen_video_thumbs: bool) -> Option<MediaItem> {
    let kind = media_kind(path)?;
    let meta = fs::metadata(path).ok()?;
    if !meta.is_file() || meta.len() == 0 {
        return None;
    }
    let mtime = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let (date_key, date_label, time_label) = format_date_parts(mtime);
    let path_str = path.to_string_lossy().to_string();
    let url = file_url(path);
    let thumb_url = if kind == "video" {
        let cached = cached_thumb_path(path, mtime);
        if cached.exists() {
            file_url(&cached)
        } else if gen_video_thumbs {
            ensure_video_thumb(path, mtime)
        } else {
            String::new()
        }
    } else {
        let cached = cached_thumb_path(path, mtime);
        if cached.exists() {
            file_url(&cached)
        } else {
            url.clone()
        }
    };
    let folder = path.parent().unwrap_or(Path::new("/"));
    let folder_path = folder.to_string_lossy().to_string();
    let folder_name = folder
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("Media")
        .to_string();
    let name = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("file")
        .to_string();

    Some(MediaItem {
        favorite: favs.contains(&path_str),
        source_tag: infer_source_tag(path, kind),
        path: path_str,
        url,
        thumb_url,
        name,
        kind,
        ext: ext_lower(path),
        folder_path,
        folder_name,
        size_bytes: meta.len(),
        size_human: human_size(meta.len()),
        mtime,
        date_key,
        date_label,
        time_label,
        resolution: if kind == "video" { "Video".to_string() } else { "Image".to_string() },
        duration: String::new(),
    })
}

fn walk_dir(
    dir: &Path,
    depth: usize,
    max_depth: usize,
    favs: &HashSet<String>,
    seen: &mut HashSet<String>,
    out: &mut Vec<MediaItem>,
    video_thumb_budget: &mut usize,
) {
    if depth > max_depth || !dir.is_dir() {
        return;
    }
    let rd = match fs::read_dir(dir) {
        Ok(r) => r,
        Err(_) => return,
    };
    for entry in rd.flatten() {
        let p = entry.path();
        let fname = entry.file_name();
        let fname_s = fname.to_string_lossy();
        if fname_s.starts_with('.') {
            continue;
        }
        let ft = match entry.file_type() {
            Ok(t) => t,
            Err(_) => continue,
        };
        if ft.is_dir() {
            if SKIP_DIRS.contains(&fname_s.as_ref()) {
                continue;
            }
            walk_dir(&p, depth + 1, max_depth, favs, seen, out, video_thumb_budget);
        } else if ft.is_file() {
            let key = p.to_string_lossy().to_string();
            if seen.contains(&key) {
                continue;
            }
            if let Some(kind) = media_kind(&p) {
                let gen_thumb = if kind == "video" && *video_thumb_budget > 0 {
                    *video_thumb_budget -= 1;
                    true
                } else {
                    false
                };
                if let Some(item) = build_item(&p, favs, gen_thumb) {
                    seen.insert(key);
                    out.push(item);
                }
            }
        }
    }
}

fn cmd_scan() {
    let home = home_dir();
    let pictures = home.join("Pictures");
    let videos = home.join("Videos");
    let photos = pictures.join("Photos");
    let camera = pictures.join("Camera");
    let screenshots = pictures.join("Screenshots");
    let wallpapers = home.join(".local/share/wallpapers");
    let downloads = home.join("Downloads");
    let desktop = home.join("Desktop");

    let favs = load_favorites();
    let mut seen = HashSet::new();
    let mut items: Vec<MediaItem> = Vec::new();
    let mut video_thumb_budget = 0usize; // Non-blocking instant scan! Call `thumbs-batch` async.

    let roots = [
        (&pictures, 4usize),
        (&videos, 4usize),
        (&wallpapers, 2usize),
        (&downloads, 2usize),
        (&desktop, 2usize),
    ];
    for (root_dir, max_d) in roots {
        walk_dir(
            root_dir,
            0,
            max_d,
            &favs,
            &mut seen,
            &mut items,
            &mut video_thumb_budget,
        );
    }

    items.sort_by(|a, b| b.mtime.cmp(&a.mtime));

    let total_photos = items.iter().filter(|i| i.kind == "image").count();
    let total_videos = items.iter().filter(|i| i.kind == "video").count();

    // Group by date descending
    let mut by_date: BTreeMap<String, (String, Vec<&MediaItem>)> = BTreeMap::new();
    for it in &items {
        by_date
            .entry(it.date_key.clone())
            .or_insert_with(|| (it.date_label.clone(), Vec::new()))
            .1
            .push(it);
    }
    let mut groups_json = Vec::new();
    for (date_key, (date_label, grp_items)) in by_date.into_iter().rev() {
        let arr: Vec<String> = grp_items.into_iter().map(|i| i.to_json()).collect();
        groups_json.push(format!(
            "{{\"dateKey\":\"{}\",\"dateLabel\":\"{}\",\"items\":[{}]}}",
            j_escape(&date_key),
            j_escape(&date_label),
            arr.join(",")
        ));
    }

    // Group by folder
    let mut by_folder: HashMap<String, Vec<&MediaItem>> = HashMap::new();
    for it in &items {
        by_folder.entry(it.folder_path.clone()).or_default().push(it);
    }
    let mut folders_vec: Vec<(String, Vec<&MediaItem>)> = by_folder.into_iter().collect();
    folders_vec.sort_by(|a, b| {
        let ma = a.1.first().map(|x| x.mtime).unwrap_or(0);
        let mb = b.1.first().map(|x| x.mtime).unwrap_or(0);
        mb.cmp(&ma)
    });
    let home_str = home.to_string_lossy().to_string();
    let mut folders_json = Vec::new();
    for (fpath, fitems) in &folders_vec {
        let fname = Path::new(fpath)
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("Folder");
        let parent_hint = fpath.replacen(&home_str, "~", 1);
        let cover = fitems
            .first()
            .map(|i| {
                if !i.thumb_url.is_empty() {
                    i.thumb_url.as_str()
                } else {
                    i.url.as_str()
                }
            })
            .unwrap_or("");
        let covers: Vec<String> = fitems
            .iter()
            .take(4)
            .map(|i| {
                let u = if !i.thumb_url.is_empty() {
                    i.thumb_url.as_str()
                } else {
                    i.url.as_str()
                };
                format!("\"{}\"", j_escape(u))
            })
            .collect();
        let arr: Vec<String> = fitems.iter().map(|i| i.to_json()).collect();
        folders_json.push(format!(
            "{{\"folderPath\":\"{}\",\"folderName\":\"{}\",\"parentHint\":\"{}\",\"count\":{},\"coverUrl\":\"{}\",\"covers\":[{}],\"items\":[{}]}}",
            j_escape(fpath),
            j_escape(fname),
            j_escape(&parent_hint),
            fitems.len(),
            j_escape(cover),
            covers.join(","),
            arr.join(",")
        ));
    }

    let gallery_arr: Vec<String> = items.iter().map(|i| i.to_json()).collect();
    let favs_arr: Vec<String> = favs.iter().map(|s| format!("\"{}\"", j_escape(s))).collect();
    let _ = (&photos, &camera, &screenshots);

    println!(
        "{{\"ok\":true,\"photosDir\":\"{}\",\"cameraDir\":\"{}\",\"picturesDir\":\"{}\",\"totalGallery\":{},\"totalPhotos\":{},\"totalVideos\":{},\"totalGlobal\":{},\"totalFolders\":{},\"favorites\":[{}],\"gallery\":[{}],\"galleryGroups\":[{}],\"globalFolders\":[{}]}}",
        j_escape(&photos.to_string_lossy()),
        j_escape(&camera.to_string_lossy()),
        j_escape(&pictures.to_string_lossy()),
        items.len(),
        total_photos,
        total_videos,
        items.len(),
        folders_json.len(),
        favs_arr.join(","),
        gallery_arr.join(","),
        groups_json.join(","),
        folders_json.join(",")
    );
}

fn cmd_open_file(arg: &str) {
    let p = decode_uri(arg);
    let favs = load_favorites();
    if let Some(item) = build_item(&p, &favs, true) {
        let mut siblings: Vec<MediaItem> = Vec::new();
        if let Some(parent) = p.parent() {
            if let Ok(rd) = fs::read_dir(parent) {
                for e in rd.flatten() {
                    let sp = e.path();
                    if sp.is_file() && media_kind(&sp).is_some() {
                        if let Some(it) = build_item(&sp, &favs, false) {
                            siblings.push(it);
                        }
                    }
                }
            }
        }
        siblings.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
        let sib_json = siblings.iter().map(|s| s.to_json()).collect::<Vec<_>>().join(",");
        println!(
            "{{\"ok\":true,\"item\":{},\"siblings\":[{}]}}",
            item.to_json(),
            sib_json
        );
    } else {
        println!(
            "{{\"ok\":false,\"error\":\"Unsupported or missing media file: {}\"}}",
            j_escape(&p.to_string_lossy())
        );
    }
}

fn format_duration_secs(secs: f64) -> String {
    let total = secs.max(0.0).round() as u64;
    let h = total / 3600;
    let m = (total % 3600) / 60;
    let s = total % 60;
    if h > 0 {
        format!("{}:{:02}:{:02}", h, m, s)
    } else {
        format!("{:02}:{:02}", m, s)
    }
}

fn cmd_info(arg: &str) {
    let p = decode_uri(arg);
    let meta = match fs::metadata(&p) {
        Ok(m) => m,
        Err(e) => {
            println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(&e.to_string()));
            return;
        }
    };
    let kind = media_kind(&p).unwrap_or("image");
    let mtime = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let (_, date_label, time_label) = format_date_parts(mtime);

    let mut fields: Vec<(&str, String)> = vec![
        ("File", p.file_name().and_then(|s| s.to_str()).unwrap_or("").to_string()),
        ("Folder", p.parent().map(|d| d.to_string_lossy().to_string()).unwrap_or_default()),
        ("Type", format!("{} ({})", if kind == "video" { "Video" } else { "Image" }, ext_lower(&p).to_uppercase())),
        ("Size", format!("{} ({} bytes)", human_size(meta.len()), meta.len())),
        ("Modified", format!("{} at {}", date_label, time_label)),
    ];

    let mut width: u64 = 0;
    let mut height: u64 = 0;
    let mut duration_secs: f64 = 0.0;

    if kind == "video" {
        if let Ok(out) = Command::new("ffprobe")
            .args([
                "-v",
                "quiet",
                "-print_format",
                "json",
                "-show_format",
                "-show_streams",
                &p.to_string_lossy(),
            ])
            .output()
        {
            if let Ok(text) = String::from_utf8(out.stdout) {
                if let Some(val) = parse_json(&text) {
                    if let Some(fmt) = val.get("format") {
                        if let Some(dur_s) = fmt.get("duration").and_then(|v| v.as_str()) {
                            if let Ok(d) = dur_s.parse::<f64>() {
                                duration_secs = d;
                                fields.push(("Duration", format_duration_secs(d)));
                            }
                        }
                        if let Some(br_s) = fmt.get("bit_rate").and_then(|v| v.as_str()) {
                            if let Ok(br) = br_s.parse::<u64>() {
                                fields.push(("Bitrate", format!("{:.1} Mbps", br as f64 / 1_000_000.0)));
                            }
                        }
                    }
                    if let Some(streams) = val.get("streams").and_then(|v| v.as_arr()) {
                        for st in streams {
                            let ctype = st.get("codec_type").and_then(|v| v.as_str()).unwrap_or("");
                            if ctype == "video" && width == 0 {
                                width = st.get("width").and_then(|v| v.as_i64()).unwrap_or(0) as u64;
                                height = st.get("height").and_then(|v| v.as_i64()).unwrap_or(0) as u64;
                                if width > 0 && height > 0 {
                                    fields.push(("Resolution", format!("{} × {}", width, height)));
                                }
                                if let Some(codec) = st.get("codec_name").and_then(|v| v.as_str()) {
                                    fields.push(("Video Codec", codec.to_uppercase()));
                                }
                                if let Some(fps) = st.get("avg_frame_rate").and_then(|v| v.as_str()) {
                                    let parts: Vec<&str> = fps.split('/').collect();
                                    if parts.len() == 2 {
                                        if let (Ok(n), Ok(d)) = (parts[0].parse::<f64>(), parts[1].parse::<f64>()) {
                                            if d > 0.0 {
                                                fields.push(("Frame Rate", format!("{:.2} fps", n / d)));
                                            }
                                        }
                                    }
                                }
                            } else if ctype == "audio" {
                                let codec = st.get("codec_name").and_then(|v| v.as_str()).unwrap_or("audio");
                                let sr = st.get("sample_rate").and_then(|v| v.as_str()).unwrap_or("");
                                let ch = st.get("channels").and_then(|v| v.as_i64()).unwrap_or(0);
                                fields.push((
                                    "Audio",
                                    format!("{} · {} Hz · {} ch", codec.to_uppercase(), sr, ch),
                                ));
                            }
                        }
                    }
                }
            }
        }
    } else {
        // Image dimensions + color space via ImageMagick identify
        if let Ok(out) = Command::new("magick")
            .args([
                "identify",
                "-format",
                "%w|%h|%[colorspace]|%z|%m",
                &format!("{}[0]", p.to_string_lossy()),
            ])
            .output()
        {
            if out.status.success() {
                let s = String::from_utf8_lossy(&out.stdout);
                let parts: Vec<&str> = s.trim().split('|').collect();
                if parts.len() >= 5 {
                    width = parts[0].parse().unwrap_or(0);
                    height = parts[1].parse().unwrap_or(0);
                    if width > 0 && height > 0 {
                        let mp = (width as f64 * height as f64) / 1_000_000.0;
                        fields.push(("Resolution", format!("{} × {} ({:.1} MP)", width, height, mp)));
                    }
                    fields.push(("Color Space", format!("{} ({}-bit)", parts[2], parts[3])));
                }
            }
        }
        // EXIF tags via exiv2
        if let Ok(out) = Command::new("exiv2")
            .args(["-p", "s", &p.to_string_lossy()])
            .output()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            for line in text.lines() {
                if let Some((k, v)) = line.split_once(':') {
                    let key = k.trim();
                    let val = v.trim();
                    if val.is_empty() {
                        continue;
                    }
                    let label = match key {
                        "Camera make" => Some("Camera Make"),
                        "Camera model" => Some("Camera Model"),
                        "Image timestamp" => Some("Captured"),
                        "Exposure time" => Some("Shutter"),
                        "Aperture" => Some("Aperture"),
                        "ISO speed" => Some("ISO"),
                        "Focal length" => Some("Focal Length"),
                        "Lens" => Some("Lens"),
                        _ => None,
                    };
                    if let Some(l) = label {
                        fields.push((l, val.to_string()));
                    }
                }
            }
        }
    }

    let rows: Vec<String> = fields
        .into_iter()
        .map(|(k, v)| format!("{{\"label\":\"{}\",\"value\":\"{}\"}}", j_escape(k), j_escape(&v)))
        .collect();

    println!(
        "{{\"ok\":true,\"path\":\"{}\",\"kind\":\"{}\",\"width\":{},\"height\":{},\"durationSecs\":{:.3},\"fields\":[{}]}}",
        j_escape(&p.to_string_lossy()),
        kind,
        width,
        height,
        duration_secs,
        rows.join(",")
    );
}

fn edited_output_path(src: &Path, ext_override: Option<&str>, overwrite: bool) -> PathBuf {
    if overwrite && ext_override.is_none() {
        return src.to_path_buf();
    }
    let parent = src.parent().unwrap_or(Path::new("/tmp"));
    let stem = src.file_stem().and_then(|s| s.to_str()).unwrap_or("media");
    let ext = ext_override
        .map(|s| s.to_string())
        .unwrap_or_else(|| {
            let e = ext_lower(src);
            if e.is_empty() { "png".to_string() } else { e }
        });
    let ts = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() % 100000)
        .unwrap_or(1);
    parent.join(format!("{}_edited_{}.{}", stem, ts, ext))
}

fn cmd_edit_image(path_arg: &str, json_arg: &str) {
    let src = decode_uri(path_arg);
    if !src.exists() {
        println!("{{\"ok\":false,\"error\":\"Source image not found\"}}");
        return;
    }
    let cfg = parse_json(json_arg).unwrap_or(JsonVal::Null);
    let brightness = cfg.get("brightness").and_then(|v| v.as_f64()).unwrap_or(0.0); // -50..50
    let contrast = cfg.get("contrast").and_then(|v| v.as_f64()).unwrap_or(0.0); // -50..50
    let saturation = cfg.get("saturation").and_then(|v| v.as_f64()).unwrap_or(0.0); // -100..100
    let warmth = cfg.get("warmth").and_then(|v| v.as_f64()).unwrap_or(0.0); // -50..50
    let sharpness = cfg.get("sharpness").and_then(|v| v.as_f64()).unwrap_or(0.0); // 0..100
    let vignette = cfg.get("vignette").and_then(|v| v.as_f64()).unwrap_or(0.0); // 0..100
    let straighten = cfg.get("straighten").and_then(|v| v.as_f64()).unwrap_or(0.0); // -45..45
    let free_angle = cfg.get("angle").and_then(|v| v.as_f64()).unwrap_or(0.0); // optional -180..180
    let rotation = cfg.get("rotation").and_then(|v| v.as_i64()).unwrap_or(0); // 0,90,180,270
    let flip_h = cfg.get("flipH").and_then(|v| v.as_bool()).unwrap_or(false);
    let flip_v = cfg.get("flipV").and_then(|v| v.as_bool()).unwrap_or(false);
    let preset = cfg.get("preset").and_then(|v| v.as_str()).unwrap_or("none");
    let overwrite = cfg.get("overwrite").and_then(|v| v.as_bool()).unwrap_or(false);
    let crop_aspect = cfg.get("cropAspect").and_then(|v| v.as_str()).unwrap_or("none");
    let crop_rect = cfg.get("cropRect").and_then(|v| {
        let cx = v.get("x")?.as_f64()?;
        let cy = v.get("y")?.as_f64()?;
        let cw = v.get("w")?.as_f64()?;
        let ch = v.get("h")?.as_f64()?;
        let cx = cx.clamp(0.0, 0.99);
        let cy = cy.clamp(0.0, 0.99);
        let cw = cw.clamp(0.02, 1.0 - cx);
        let ch = ch.clamp(0.02, 1.0 - cy);
        if cx > 0.002 || cy > 0.002 || cw < 0.998 || ch < 0.998 {
            Some((cx, cy, cw, ch))
        } else {
            None
        }
    });

    let out_path = edited_output_path(&src, None, overwrite);
    let tmp_path = out_path.with_extension(format!("tmp.{}", ext_lower(&out_path)));

    let mut args: Vec<String> = vec![src.to_string_lossy().to_string(), "-auto-orient".to_string()];

    let total_rot = (rotation.rem_euclid(360) as f64) + straighten.clamp(-45.0, 45.0) + free_angle.clamp(-180.0, 180.0);
    if total_rot.abs() > 0.05 {
        args.extend(["-background".into(), "#05070c".into(), "-rotate".into(), format!("{:.2}", total_rot)]);
    }
    if flip_h {
        args.push("-flop".to_string());
    }
    if flip_v {
        args.push("-flip".to_string());
    }
    if let Some((cx, cy, cw, ch)) = crop_rect {
        // Post-transform normalized free crop box (exact pixel coordinates via IM7 fx)
        args.push("-crop".to_string());
        args.push(format!(
            "%[fx:max(1,round(w*{:.5}))]x%[fx:max(1,round(h*{:.5}))]+%[fx:round(w*{:.5})]+%[fx:round(h*{:.5})]",
            cw, ch, cx, cy
        ));
        args.push("+repage".to_string());
    } else if crop_aspect != "none" && !crop_aspect.is_empty() {
        args.push("-gravity".to_string());
        args.push("center".to_string());
        args.push("-crop".to_string());
        args.push(format!("{}+0+0", crop_aspect));
        args.push("+repage".to_string());
    }
    if brightness.abs() > 0.1 || contrast.abs() > 0.1 {
        args.push("-brightness-contrast".to_string());
        args.push(format!("{:.1}x{:.1}", brightness, contrast));
    }
    if saturation.abs() > 0.1 {
        let sat = (100.0_f64 + saturation).clamp(0.0, 200.0);
        args.push("-modulate".to_string());
        args.push(format!("100,{:.1},100", sat));
    }
    if warmth.abs() > 1.0 {
        let pct = (warmth.abs() * 0.36).clamp(1.0, 20.0);
        let tint = if warmth > 0.0 { "#ff9840" } else { "#48a8ff" };
        args.extend(["-fill".into(), tint.into(), "-colorize".into(), format!("{:.0}%", pct)]);
    }
    if sharpness > 1.0 {
        let sigma = (sharpness / 35.0).clamp(0.4, 3.0);
        args.extend(["-unsharp".into(), format!("0x{:.2}", sigma)]);
    }
    if vignette > 1.0 {
        let vig = (vignette * 0.65).clamp(4.0, 75.0);
        args.extend(["-background".into(), "black".into(), "-vignette".into(), format!("0x{:.0}", vig)]);
    }
    match preset {
        "vivid" => {
            args.extend(["-modulate".into(), "103,128,100".into(), "-sigmoidal-contrast".into(), "3x50%".into()]);
        }
        "mono" => {
            args.extend(["-colorspace".into(), "Gray".into(), "-sigmoidal-contrast".into(), "4x50%".into()]);
        }
        "matte" => {
            args.extend(["-level".into(), "5%,95%,1.05".into(), "-modulate".into(), "100,86,100".into()]);
        }
        "warm" => {
            args.extend(["-modulate".into(), "101,112,98".into(), "-fill".into(), "#ffb070".into(), "-colorize".into(), "8%".into()]);
        }
        "cool" => {
            args.extend(["-modulate".into(), "100,108,102".into(), "-fill".into(), "#60b8ff".into(), "-colorize".into(), "8%".into()]);
        }
        "cinema" | "film" => {
            args.extend(["-sigmoidal-contrast".into(), "5x52%".into(), "-modulate".into(), "98,92,100".into()]);
        }
        _ => {}
    }

    // Flatten optional normalized markup strokes onto image
    if let Some(JsonVal::Arr(strokes)) = cfg.get("strokes") {
        if !strokes.is_empty() {
            let mut img_w = 1920.0_f64;
            let mut img_h = 1080.0_f64;
            if let Ok(id_out) = Command::new("magick")
                .args(["identify", "-format", "%w %h", &src.to_string_lossy()])
                .output()
            {
                let txt = String::from_utf8_lossy(&id_out.stdout);
                let mut it = txt.split_whitespace();
                if let (Some(ws), Some(hs)) = (it.next(), it.next()) {
                    if let (Ok(w), Ok(h)) = (ws.parse::<f64>(), hs.parse::<f64>()) {
                        if w > 0.0 && h > 0.0 {
                            img_w = w;
                            img_h = h;
                        }
                    }
                }
            }
            for st in strokes {
                let tool = st.get("tool").and_then(|v| v.as_str()).unwrap_or("pen");
                let color = st.get("color").and_then(|v| v.as_str()).unwrap_or("#01d2fb");
                let stroke_w = st.get("width").and_then(|v| v.as_f64()).unwrap_or(5.0);
                let Some(JsonVal::Arr(pts)) = st.get("points") else { continue };
                if pts.len() < 2 {
                    continue;
                }
                let mut coords: Vec<String> = Vec::new();
                for pt in pts {
                    if let JsonVal::Arr(xy) = pt {
                        if xy.len() >= 2 {
                            let x = xy[0].as_f64().unwrap_or(0.0).clamp(0.0, 1.0) * img_w;
                            let y = xy[1].as_f64().unwrap_or(0.0).clamp(0.0, 1.0) * img_h;
                            coords.push(format!("{:.1},{:.1}", x, y));
                        }
                    }
                }
                if coords.len() < 2 {
                    continue;
                }
                let scaled_w = ((stroke_w / 900.0) * img_w.max(img_h)).clamp(2.0, 48.0);
                if tool == "redact" {
                    // Solid privacy bar along stroke bounding box
                    let mut min_x = img_w;
                    let mut min_y = img_h;
                    let mut max_x = 0.0_f64;
                    let mut max_y = 0.0_f64;
                    for pt in pts {
                        if let JsonVal::Arr(xy) = pt {
                            if xy.len() >= 2 {
                                let x = xy[0].as_f64().unwrap_or(0.0).clamp(0.0, 1.0) * img_w;
                                let y = xy[1].as_f64().unwrap_or(0.0).clamp(0.0, 1.0) * img_h;
                                min_x = min_x.min(x);
                                min_y = min_y.min(y);
                                max_x = max_x.max(x);
                                max_y = max_y.max(y);
                            }
                        }
                    }
                    let pad = scaled_w * 0.8;
                    args.extend([
                        "-fill".into(), "#090d16".into(),
                        "-stroke".into(), "none".into(),
                        "-draw".into(),
                        format!(
                            "roundrectangle {:.1},{:.1} {:.1},{:.1} 6,6",
                            (min_x - pad).max(0.0),
                            (min_y - pad).max(0.0),
                            (max_x + pad).min(img_w),
                            (max_y + pad).min(img_h)
                        ),
                    ]);
                } else {
                    let draw_col = if tool == "highlight" {
                        format!("{}70", color.trim_end_matches(';'))
                    } else {
                        color.to_string()
                    };
                    let sw = if tool == "highlight" { scaled_w * 2.4 } else { scaled_w };
                    args.extend([
                        "-fill".into(), "none".into(),
                        "-stroke".into(), draw_col,
                        "-strokewidth".into(), format!("{:.1}", sw),
                        "-strokelinecap".into(), "round".into(),
                        "-strokelinejoin".into(), "round".into(),
                        "-draw".into(), format!("polyline {}", coords.join(" ")),
                    ]);
                }
            }
        }
    }

    args.push("-quality".to_string());
    args.push("94".to_string());
    args.push(tmp_path.to_string_lossy().to_string());

    let res = Command::new("magick").args(&args).output();
    match res {
        Ok(o) if o.status.success() => {
            if let Err(e) = fs::rename(&tmp_path, &out_path) {
                let _ = fs::remove_file(&tmp_path);
                println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(&e.to_string()));
                return;
            }
            println!(
                "{{\"ok\":true,\"output\":\"{}\",\"url\":\"{}\"}}",
                j_escape(&out_path.to_string_lossy()),
                j_escape(&file_url(&out_path))
            );
        }
        Ok(o) => {
            let _ = fs::remove_file(&tmp_path);
            let err = String::from_utf8_lossy(&o.stderr);
            println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(err.trim()));
        }
        Err(e) => {
            println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(&e.to_string()));
        }
    }
}

fn cmd_edit_video(path_arg: &str, json_arg: &str) {
    let src = decode_uri(path_arg);
    if !src.exists() {
        println!("{{\"ok\":false,\"error\":\"Source video not found\"}}");
        return;
    }
    let cfg = parse_json(json_arg).unwrap_or(JsonVal::Null);
    let trim_start = cfg.get("trimStart").and_then(|v| v.as_f64()).unwrap_or(0.0).max(0.0);
    let trim_end = cfg.get("trimEnd").and_then(|v| v.as_f64()).unwrap_or(0.0).max(0.0);
    let rotation = cfg.get("rotation").and_then(|v| v.as_i64()).unwrap_or(0).rem_euclid(360);
    let mute = cfg.get("mute").and_then(|v| v.as_bool()).unwrap_or(false);
    let format = cfg.get("format").and_then(|v| v.as_str()).unwrap_or("mp4");
    let resolution = cfg.get("resolution").and_then(|v| v.as_str()).unwrap_or("original");
    let quality = cfg.get("quality").and_then(|v| v.as_str()).unwrap_or("high");

    let out_ext = match format {
        "webm" => "webm",
        "gif" => "gif",
        "m4a" | "audio" => "m4a",
        _ => "mp4",
    };
    let out_path = edited_output_path(&src, Some(out_ext), false);

    let mut args: Vec<String> = vec!["-y".into()];
    if trim_start > 0.05 {
        args.extend(["-ss".into(), format!("{:.3}", trim_start)]);
    }
    args.extend(["-i".into(), src.to_string_lossy().to_string()]);
    if trim_end > trim_start + 0.1 {
        args.extend(["-t".into(), format!("{:.3}", trim_end - trim_start)]);
    }

    let mut vf: Vec<String> = Vec::new();
    match rotation {
        90 => vf.push("transpose=1".into()),
        180 => vf.push("transpose=2,transpose=2".into()),
        270 => vf.push("transpose=2".into()),
        _ => {}
    }
    match resolution {
        "1080p" => vf.push("scale=-2:min(1080\\,ih)".into()),
        "720p" => vf.push("scale=-2:min(720\\,ih)".into()),
        _ => {}
    }

    let crf = match quality {
        "small" => "28",
        "balanced" => "23",
        _ => "19",
    };

    if out_ext == "m4a" {
        args.extend(["-vn".into(), "-c:a".into(), "aac".into(), "-b:a".into(), "192k".into()]);
    } else if out_ext == "gif" {
        vf.push("fps=15,scale=720:-1:flags=lanczos".into());
        args.extend(["-vf".into(), vf.join(","), "-loop".into(), "0".into()]);
    } else {
        if !vf.is_empty() {
            args.extend(["-vf".into(), vf.join(",")]);
        }
        if out_ext == "webm" {
            args.extend(["-c:v".into(), "libvpx-vp9".into(), "-crf".into(), crf.into(), "-b:v".into(), "0".into()]);
            if mute {
                args.push("-an".into());
            } else {
                args.extend(["-c:a".into(), "libopus".into()]);
            }
        } else {
            if vf.is_empty() && trim_start <= 0.05 && trim_end <= 0.05 && quality == "high" {
                args.extend(["-c:v".into(), "copy".into()]);
            } else {
                args.extend(["-c:v".into(), "libx264".into(), "-preset".into(), "fast".into(), "-crf".into(), crf.into()]);
            }
            if mute {
                args.push("-an".into());
            } else {
                args.extend(["-c:a".into(), "aac".into(), "-b:a".into(), "192k".into()]);
            }
        }
    }

    args.push(out_path.to_string_lossy().to_string());
    match Command::new("ffmpeg").args(&args).output() {
        Ok(o) if o.status.success() => {
            println!(
                "{{\"ok\":true,\"output\":\"{}\",\"url\":\"{}\"}}",
                j_escape(&out_path.to_string_lossy()),
                j_escape(&file_url(&out_path))
            );
        }
        Ok(o) => {
            let err = String::from_utf8_lossy(&o.stderr);
            let tail: String = err.lines().rev().take(3).collect::<Vec<_>>().into_iter().rev().collect::<Vec<_>>().join(" | ");
            println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(&tail));
        }
        Err(e) => {
            println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(&e.to_string()));
        }
    }
}

fn cmd_toggle_favorite(arg: &str) {
    let p = decode_uri(arg).to_string_lossy().to_string();
    let mut favs = load_favorites();
    let is_fav = if favs.contains(&p) {
        favs.remove(&p);
        false
    } else {
        favs.insert(p.clone());
        true
    };
    save_favorites(&favs);
    println!("{{\"ok\":true,\"path\":\"{}\",\"favorite\":{}}}", j_escape(&p), is_fav);
}

fn cmd_delete(arg: &str) {
    let p = decode_uri(arg);
    if !p.exists() {
        println!("{{\"ok\":false,\"error\":\"File not found\"}}");
        return;
    }
    let ok = Command::new("gio")
        .args(["trash", &p.to_string_lossy()])
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if ok {
        println!("{{\"ok\":true}}");
        return;
    }
    let trash = home_dir().join(".local/share/Trash/files");
    let _ = fs::create_dir_all(&trash);
    let dest = trash.join(p.file_name().unwrap_or_default());
    match fs::rename(&p, &dest) {
        Ok(_) => println!("{{\"ok\":true}}"),
        Err(e) => println!("{{\"ok\":false,\"error\":\"{}\"}}", j_escape(&e.to_string())),
    }
}

fn cmd_copy(arg: &str) {
    let p = decode_uri(arg);
    let mime = match ext_lower(&p).as_str() {
        "jpg" | "jpeg" => "image/jpeg",
        "webp" => "image/webp",
        "gif" => "image/gif",
        "svg" => "image/svg+xml",
        "mp4" => "video/mp4",
        "webm" => "video/webm",
        _ => "image/png",
    };
    if let Ok(bytes) = fs::read(&p) {
        if let Ok(mut child) = Command::new("wl-copy")
            .args(["--type", mime])
            .stdin(Stdio::piped())
            .spawn()
        {
            if let Some(mut stdin) = child.stdin.take() {
                use std::io::Write;
                let _ = stdin.write_all(&bytes);
            }
            let _ = child.wait();
            println!("{{\"ok\":true}}");
            return;
        }
    }
    println!("{{\"ok\":false,\"error\":\"Failed to copy to clipboard\"}}");
}

pub fn run(args: &[String]) {
    let sub = args.first().map(|s| s.as_str()).unwrap_or("scan");
    match sub {
        "scan" => cmd_scan(),
        "thumbs-batch" => cmd_thumbs_batch(&args[1..]),
        "open-file" => {
            if let Some(p) = args.get(1) {
                cmd_open_file(p);
            }
        }
        "info" => {
            if let Some(p) = args.get(1) {
                cmd_info(p);
            }
        }
        "edit-image" => {
            if let (Some(p), Some(j)) = (args.get(1), args.get(2)) {
                cmd_edit_image(p, j);
            }
        }
        "edit-video" => {
            if let (Some(p), Some(j)) = (args.get(1), args.get(2)) {
                cmd_edit_video(p, j);
            }
        }
        "toggle-favorite" => {
            if let Some(p) = args.get(1) {
                cmd_toggle_favorite(p);
            }
        }
        "delete" => {
            if let Some(p) = args.get(1) {
                cmd_delete(p);
            }
        }
        "copy" => {
            if let Some(p) = args.get(1) {
                cmd_copy(p);
            }
        }
        _ => println!("{{\"ok\":false,\"error\":\"Unknown media subcommand\"}}"),
    }
}
