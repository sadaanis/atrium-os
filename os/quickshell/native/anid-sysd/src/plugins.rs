// Native Linux inotify watcher for ~/.local/share/anidos/plugins.
// Replaces plugins_watch.py + inotifywait (~18 MB -> ~2.5 MB RSS, zero child procs).

use std::collections::HashMap;
use std::env;
use std::ffi::{CStr, CString};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

const PR_SET_PDEATHSIG: i32 = 1;
const SIGTERM: i32 = 15;
const IN_CLOEXEC: i32 = 0o2000000;
const IN_CLOSE_WRITE: u32 = 0x0000_0008;
const IN_MOVED_FROM: u32 = 0x0000_0040;
const IN_MOVED_TO: u32 = 0x0000_0080;
const IN_CREATE: u32 = 0x0000_0100;
const IN_DELETE: u32 = 0x0000_0200;
const IN_ISDIR: u32 = 0x4000_0000;
const WATCH_MASK: u32 = IN_CLOSE_WRITE | IN_MOVED_FROM | IN_MOVED_TO | IN_CREATE | IN_DELETE;

extern "C" {
    fn prctl(option: i32, arg2: usize, arg3: usize, arg4: usize, arg5: usize) -> i32;
    fn inotify_init1(flags: i32) -> i32;
    fn inotify_add_watch(fd: i32, pathname: *const i8, mask: u32) -> i32;
    fn read(fd: i32, buf: *mut u8, count: usize) -> isize;
}

#[repr(C)]
struct InotifyEventHeader {
    wd: i32,
    mask: u32,
    cookie: u32,
    len: u32,
}

fn should_skip(name: &str) -> bool {
    matches!(name, "target" | ".git" | "__pycache__" | "build") || name.ends_with(".o")
}

fn add_recursive_watches(fd: i32, dir: &Path, map: &mut HashMap<i32, PathBuf>, depth: usize) {
    if depth > 6 {
        return;
    }
    if let Some(name) = dir.file_name().and_then(|n| n.to_str()) {
        if should_skip(name) {
            return;
        }
    }
    if let Ok(cpath) = CString::new(dir.to_string_lossy().as_bytes()) {
        let wd = unsafe { inotify_add_watch(fd, cpath.as_ptr(), WATCH_MASK) };
        if wd >= 0 {
            map.insert(wd, dir.to_path_buf());
        }
    }
    if let Ok(rd) = fs::read_dir(dir) {
        for entry in rd.flatten() {
            let p = entry.path();
            if p.is_dir() {
                add_recursive_watches(fd, &p, map, depth + 1);
            }
        }
    }
}

pub fn run_watch() {
    unsafe {
        prctl(PR_SET_PDEATHSIG, SIGTERM as usize, 0, 0, 0);
    }

    let plugins_dir = env::var("ANIDOS_PLUGINS_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| {
            let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
            PathBuf::from(home).join(".local/share/anidos/plugins")
        });
    let _ = fs::create_dir_all(&plugins_dir);

    let fd = unsafe { inotify_init1(IN_CLOEXEC) };
    if fd < 0 {
        eprintln!("anid-sysd plugins-watch: inotify_init1 failed");
        std::process::exit(1);
    }

    let mut wd_map: HashMap<i32, PathBuf> = HashMap::new();
    add_recursive_watches(fd, &plugins_dir, &mut wd_map, 0);

    let mut stdout = io::stdout().lock();
    let _ = writeln!(stdout, "READY|{}", plugins_dir.display());
    let _ = stdout.flush();

    let mut buf = [0u8; 8192];
    let hdr_size = std::mem::size_of::<InotifyEventHeader>();

    loop {
        let n = unsafe { read(fd, buf.as_mut_ptr(), buf.len()) };
        if n <= 0 {
            break;
        }
        let n = n as usize;
        let mut offset = 0;
        while offset + hdr_size <= n {
            let hdr = unsafe { &*(buf.as_ptr().add(offset) as *const InotifyEventHeader) };
            let name_start = offset + hdr_size;
            let name_end = (name_start + hdr.len as usize).min(n);
            let name = if hdr.len > 0 && name_start < name_end {
                let slice = &buf[name_start..name_end];
                let nul = slice.iter().position(|&b| b == 0).unwrap_or(slice.len());
                CStr::from_bytes_with_nul(&slice[..=nul.min(slice.len().saturating_sub(1))])
                    .ok()
                    .and_then(|c| c.to_str().ok())
                    .unwrap_or("")
                    .to_string()
            } else {
                String::new()
            };

            if !should_skip(&name) {
                if let Some(base) = wd_map.get(&hdr.wd).cloned() {
                    let full = if name.is_empty() { base } else { base.join(&name) };
                    if (hdr.mask & (IN_CREATE | IN_MOVED_TO)) != 0 && (hdr.mask & IN_ISDIR) != 0 {
                        add_recursive_watches(fd, &full, &mut wd_map, 1);
                    }
                    let ev_kind = if (hdr.mask & IN_DELETE) != 0 {
                        "DELETE"
                    } else if (hdr.mask & IN_CREATE) != 0 {
                        "CREATE"
                    } else if (hdr.mask & (IN_MOVED_TO | IN_MOVED_FROM)) != 0 {
                        "MOVE"
                    } else {
                        "CLOSE_WRITE"
                    };
                    let _ = writeln!(stdout, "{}|{}", ev_kind, full.display());
                    let _ = stdout.flush();
                }
            }
            offset += hdr_size + hdr.len as usize;
        }
    }
}
