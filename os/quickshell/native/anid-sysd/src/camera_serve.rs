// Native `v4l2loopback` ("Atrium Camera") idle server (`camera.py serve` replacement).
// Holds the loopback fd at rest with ~3.0 MiB RSS (instead of 18.9 MiB Python) and spawns
// `camera.py run <fd>` ONLY when an application actually opens the virtual camera.

use crate::crypto::json_escape;
use std::collections::BTreeSet;
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::os::unix::io::IntoRawFd;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command};
use std::thread;
use std::time::{Duration, Instant};

#[repr(C)]
struct pollfd {
    fd: i32,
    events: i16,
    revents: i16,
}

extern "C" {
    fn ioctl(fd: i32, request: u64, argp: *mut u8) -> i32;
    fn poll(fds: *mut pollfd, nfds: u64, timeout: i32) -> i32;
    fn kill(pid: i32, sig: i32) -> i32;
}

const POLLPRI: i16 = 0x0002;
const WIDTH: u32 = 1280;
const HEIGHT: u32 = 720;
const VIDIOC_S_FMT: u64 = 0xC0D0_5605;
const VIDIOC_DQEVENT: u64 = 0x8088_5659;
const VIDIOC_SUBSCRIBE_EVENT: u64 = 0x4020_565A;
const BUF_TYPE_OUTPUT: u32 = 2;
const EVENT_CLIENT_USAGE: u32 = 0x0800_0000 + 0x08E0_0000 + 1;
const EVENT_SEND_INITIAL: u32 = 1;
const LABEL: &str = "Atrium Camera";

fn find_loopback() -> Option<String> {
    let rd = fs::read_dir("/sys/class/video4linux").ok()?;
    let mut nodes: Vec<PathBuf> = rd.flatten().map(|e| e.path()).collect();
    nodes.sort_by_key(|p| {
        p.file_name()
            .and_then(|n| n.to_str())
            .and_then(|s| s.strip_prefix("video"))
            .and_then(|d| d.parse::<u32>().ok())
            .unwrap_or(0)
    });
    for node in nodes {
        let name = fs::read_to_string(node.join("name")).unwrap_or_default();
        if name.trim() == LABEL {
            if let Some(dev_name) = node.file_name().and_then(|n| n.to_str()) {
                return Some(format!("/dev/{}", dev_name));
            }
        }
    }
    None
}

fn displace_previous() {
    let rt = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let dir = Path::new(&rt).join("impasto-camera");
    let _ = fs::create_dir_all(&dir);
    let pidfile = dir.join("serve.pid");
    if let Ok(s) = fs::read_to_string(&pidfile) {
        if let Ok(prev) = s.trim().parse::<i32>() {
            if prev > 0 && prev != (std::process::id() as i32) {
                if let Ok(cmd) = fs::read(format!("/proc/{}/cmdline", prev)) {
                    let cs = String::from_utf8_lossy(&cmd);
                    if cs.contains("camera") {
                        unsafe {
                            kill(prev, 15);
                        }
                        thread::sleep(Duration::from_millis(200));
                    }
                }
            }
        }
    }
    let _ = fs::write(&pidfile, format!("{}\n", std::process::id()));
}

fn claim_device(path: &str) -> Result<i32, String> {
    let mut file = OpenOptions::new()
        .read(true)
        .write(true)
        .open(path)
        .map_err(|e| e.to_string())?;
    let size = WIDTH * HEIGHT * 3 / 2;
    let fourcc = u32::from_le_bytes(*b"YU12");
    let mut fmt = [0u8; 208];
    fmt[0..4].copy_from_slice(&BUF_TYPE_OUTPUT.to_le_bytes());
    fmt[8..12].copy_from_slice(&WIDTH.to_le_bytes());
    fmt[12..16].copy_from_slice(&HEIGHT.to_le_bytes());
    fmt[16..20].copy_from_slice(&fourcc.to_le_bytes());
    fmt[20..24].copy_from_slice(&1u32.to_le_bytes());
    fmt[24..28].copy_from_slice(&WIDTH.to_le_bytes());
    fmt[28..32].copy_from_slice(&size.to_le_bytes());
    fmt[32..36].copy_from_slice(&8u32.to_le_bytes());

    use std::os::unix::io::AsRawFd;
    let raw_fd = file.as_raw_fd();
    if unsafe { ioctl(raw_fd, VIDIOC_S_FMT, fmt.as_mut_ptr()) } < 0 {
        return Err("VIDIOC_S_FMT failed".to_string());
    }

    let y_len = (WIDTH * HEIGHT) as usize;
    let uv_len = y_len / 2;
    let mut frame = Vec::with_capacity(y_len + uv_len);
    frame.resize(y_len, 16u8);
    frame.resize(y_len + uv_len, 128u8);
    let _ = file.write_all(&frame);

    let fd = file.into_raw_fd();
    let mut sub = [0u8; 32];
    sub[0..4].copy_from_slice(&EVENT_CLIENT_USAGE.to_le_bytes());
    sub[8..12].copy_from_slice(&EVENT_SEND_INITIAL.to_le_bytes());
    if unsafe { ioctl(fd, VIDIOC_SUBSCRIBE_EVENT, sub.as_mut_ptr()) } < 0 {
        return Err("VIDIOC_SUBSCRIBE_EVENT failed".to_string());
    }
    Ok(fd)
}

fn current_readers(path: &str) -> Vec<String> {
    let mut names = BTreeSet::new();
    let Ok(rd) = fs::read_dir("/proc") else {
        return Vec::new();
    };
    let my_pid = std::process::id().to_string();
    for entry in rd.flatten() {
        let fname = entry.file_name();
        let Some(pid_s) = fname.to_str() else { continue };
        if !pid_s.chars().all(|c| c.is_ascii_digit()) || pid_s == my_pid {
            continue;
        }
        let pid_dir = entry.path();
        if let Ok(cmd) = fs::read(pid_dir.join("cmdline")) {
            let cs = String::from_utf8_lossy(&cmd);
            if cs.contains("camera.py") || cs.contains("camera-serve") {
                continue;
            }
        }
        let Ok(fds) = fs::read_dir(pid_dir.join("fd")) else {
            continue;
        };
        let mut holds = false;
        for fd_e in fds.flatten() {
            if let Ok(link) = fs::read_link(fd_e.path()) {
                if link.to_string_lossy() == path {
                    holds = true;
                    break;
                }
            }
        }
        if holds {
            if let Ok(comm) = fs::read_to_string(pid_dir.join("comm")) {
                let n = comm.trim();
                if !n.is_empty() {
                    names.insert(n.to_string());
                }
            }
        }
    }
    names.into_iter().collect()
}

fn print_state(state: Option<&str>, readers: &[String]) {
    let r_json: Vec<String> = readers.iter().map(|r| json_escape(r)).collect();
    if let Some(st) = state {
        println!(
            "{{\"state\":{},\"readers\":[{}]}}",
            json_escape(st),
            r_json.join(",")
        );
    } else {
        println!("{{\"readers\":[{}]}}", r_json.join(","));
    }
    let _ = io::stdout().flush();
}

fn stop_child(child: &mut Option<Child>) {
    if let Some(mut c) = child.take() {
        unsafe {
            kill(c.id() as i32, 15);
        }
        let _ = c.wait();
    }
}

pub fn run() {
    displace_previous();
    let Some(path) = find_loopback() else {
        println!("{{\"state\":\"error\",\"error\":\"loopback\"}}");
        std::process::exit(1);
    };

    let mut fd = -1;
    for attempt in 0..25 {
        match claim_device(&path) {
            Ok(claimed) => {
                fd = claimed;
                break;
            }
            Err(e) => {
                if attempt == 24 {
                    println!(
                        "{{\"state\":\"error\",\"error\":{}}}",
                        json_escape(&format!("loopback: {}", e))
                    );
                    std::process::exit(1);
                }
                thread::sleep(Duration::from_millis(200));
            }
        }
    }

    print_state(Some("idle"), &[]);
    let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
    let camera_py = Path::new(&home).join(".config/quickshell/scripts/camera.py");

    let mut child: Option<Child> = None;
    let mut seen: Vec<String> = Vec::new();
    let mut last_scan = Instant::now();

    loop {
        let mut pfd = pollfd {
            fd,
            events: POLLPRI,
            revents: 0,
        };
        let ready = unsafe { poll(&mut pfd, 1, 1500) };
        if ready <= 0 {
            if let Some(c) = child.as_mut() {
                if let Ok(Some(status)) = c.try_wait() {
                    child = None;
                    let r = current_readers(&path);
                    print_state(Some(if status.success() { "idle" } else { "error" }), &r);
                } else if last_scan.elapsed() > Duration::from_secs(5) {
                    last_scan = Instant::now();
                    let now = current_readers(&path);
                    if now != seen {
                        seen = now.clone();
                        print_state(None, &seen);
                    }
                }
            }
            continue;
        }

        let mut ev = [0u8; 136];
        if unsafe { ioctl(fd, VIDIOC_DQEVENT, ev.as_mut_ptr()) } < 0 {
            continue;
        }
        let kind = u32::from_le_bytes([ev[0], ev[1], ev[2], ev[3]]);
        if kind != EVENT_CLIENT_USAGE {
            continue;
        }
        let consumers = u32::from_le_bytes([ev[8], ev[9], ev[10], ev[11]]);
        let streaming = consumers > 0;
        let child_alive = child
            .as_mut()
            .and_then(|c| c.try_wait().ok())
            .map(|opt| opt.is_none())
            .unwrap_or(false);

        if streaming && !child_alive {
            let fd_str = fd.to_string();
            let mut cmd = Command::new("/usr/bin/python3");
            cmd.args([camera_py.to_string_lossy().as_ref(), "run", &fd_str]);
            unsafe {
                cmd.pre_exec(move || {
                    // Clear FD_CLOEXEC on `fd` so the child inherits the open loopback descriptor
                    libc_fcntl_clear_cloexec(fd);
                    Ok(())
                });
            }
            if let Ok(spawned) = cmd.spawn() {
                child = Some(spawned);
                seen = current_readers(&path);
                print_state(Some("live"), &seen);
            }
        } else if !streaming {
            stop_child(&mut child);
            seen.clear();
            print_state(Some("idle"), &[]);
        }
    }
}

unsafe fn libc_fcntl_clear_cloexec(fd: i32) {
    extern "C" {
        fn fcntl(fd: i32, cmd: i32, arg: i32) -> i32;
    }
    const F_SETFD: i32 = 2;
    let _ = fcntl(fd, F_SETFD, 0);
}
