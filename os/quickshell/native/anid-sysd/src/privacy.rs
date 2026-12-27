use crate::crypto::json_escape;
use std::collections::BTreeSet;
use std::ffi::CString;
use std::fs;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::PathBuf;
use std::thread;
use std::time::Duration;

extern "C" {
    fn inotify_init1(flags: i32) -> i32;
    fn inotify_add_watch(fd: i32, pathname: *const i8, mask: u32) -> i32;
    fn read(fd: i32, buf: *mut u8, count: usize) -> isize;
    fn close(fd: i32) -> i32;
}

const IN_OPEN: u32 = 0x0000_0020;
const IN_CLOSE_WRITE: u32 = 0x0000_0008;
const IN_CLOSE_NOWRITE: u32 = 0x0000_0010;

fn video_devices() -> Vec<PathBuf> {
    let Ok(rd) = fs::read_dir("/dev") else {
        return Vec::new();
    };
    let mut out: Vec<PathBuf> = rd
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .map(|s| s.starts_with("video"))
                .unwrap_or(false)
        })
        .collect();
    out.sort();
    out
}

fn holders(devices: &[PathBuf]) -> Vec<String> {
    let mut found = BTreeSet::new();
    let Ok(proc_rd) = fs::read_dir("/proc") else {
        return Vec::new();
    };
    for entry in proc_rd.flatten() {
        let fname = entry.file_name();
        let Some(s) = fname.to_str() else { continue };
        if !s.chars().all(|c| c.is_ascii_digit()) {
            continue;
        }
        let pid_dir = entry.path();
        let fd_dir = pid_dir.join("fd");
        let Ok(fds) = fs::read_dir(&fd_dir) else {
            continue;
        };
        let mut holds_video = false;
        for fd_entry in fds.flatten() {
            if let Ok(target) = fs::read_link(fd_entry.path()) {
                if devices.iter().any(|d| d == &target) {
                    holds_video = true;
                    break;
                }
            }
        }
        if !holds_video {
            continue;
        }
        if let Ok(cmdline) = fs::read(pid_dir.join("cmdline")) {
            let cmd_str = String::from_utf8_lossy(&cmdline).replace('\0', " ");
            if cmd_str.contains("camera.py")
                || (cmd_str.contains("anid-sysd") && cmd_str.contains("camera-serve"))
            {
                continue;
            }
        }
        if let Ok(comm) = fs::read_to_string(pid_dir.join("comm")) {
            let name = comm.trim();
            if !name.is_empty() {
                if name == "pipewire" || name == "wireplumber" {
                    found.insert("pipewire".to_string());
                } else {
                    found.insert(name.to_string());
                }
            }
        }
    }
    found.into_iter().collect()
}

fn format_holders(list: &[String]) -> String {
    let items: Vec<String> = list.iter().map(|s| json_escape(s)).collect();
    format!("{{\"camera\":[{}]}}", items.join(","))
}

pub fn run() {
    let devices = video_devices();
    let mut last = holders(&devices);
    println!("{}", format_holders(&last));
    let _ = io::stdout().flush();

    if devices.is_empty() {
        return;
    }

    let fd = unsafe { inotify_init1(0) };
    if fd < 0 {
        return;
    }

    let mut watched = 0;
    for dev in &devices {
        if let Ok(c_path) = CString::new(dev.as_os_str().as_bytes()) {
            let wd = unsafe {
                inotify_add_watch(fd, c_path.as_ptr(), IN_OPEN | IN_CLOSE_WRITE | IN_CLOSE_NOWRITE)
            };
            if wd >= 0 {
                watched += 1;
            }
        }
    }

    if watched > 0 {
        let mut buf = [0u8; 4096];
        loop {
            let n = unsafe { read(fd, buf.as_mut_ptr(), buf.len()) };
            if n <= 0 {
                break;
            }
            // Wait out 250ms camera probe bursts (e.g. Discord probing /dev/video*)
            thread::sleep(Duration::from_millis(250));
            let now = holders(&devices);
            if now != last {
                println!("{}", format_holders(&now));
                if io::stdout().flush().is_err() {
                    break;
                }
                last = now;
            }
        }
    }

    unsafe { close(fd) };
}
