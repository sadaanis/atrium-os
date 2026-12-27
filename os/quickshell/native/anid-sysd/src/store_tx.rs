//! Atrium OS 100% Native Rust Store Transaction Runner & App Launcher.
//!
//! Completely replaces `/usr/bin/shelly` for all package operations:
//! - Official repos: `pkexec /usr/bin/pacman -Sy --needed --noconfirm` / `-Rs --noconfirm`
//! - AUR packages: native Rust RPC v5 `PackageBase` + `git clone` + `.SRCINFO` dep
//!   resolution + recursive transitive AUR deps + valid `makepkg --config` with
//!   `PACMAN_AUTH=(/usr/bin/pkexec)` + `pkexec /usr/bin/pacman -U --noconfirm`
//! - Flatpak apps: native `flatpak install/uninstall/update -y --noninteractive`
//! - STRICT post-transaction verification (`pacman -Q` / `flatpak info`) so the
//!   Store NEVER claims an app was installed or removed unless it truly succeeded!

use std::collections::HashSet;
use std::env;
use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime};

use crate::crypto::json_escape;
use crate::json::parse_json;

fn emit(stage: &str, progress: i32, log_line: &str) {
    println!(
        "{{\"stage\":{},\"progress\":{},\"log\":{}}}",
        json_escape(stage),
        progress,
        json_escape(log_line)
    );
    let _ = std::io::stdout().flush();
}

fn emit_blocked(stage: &str, blocked_by: &[String], log_line: &str) {
    let arr: Vec<String> = blocked_by.iter().map(|s| json_escape(s)).collect();
    println!(
        "{{\"stage\":{},\"progress\":0,\"blockedBy\":[{}],\"log\":{}}}",
        json_escape(stage),
        arr.join(","),
        json_escape(log_line)
    );
    let _ = std::io::stdout().flush();
}

fn extract_reverse_deps(lines: &[String]) -> Vec<String> {
    let mut deps = Vec::new();
    for line in lines {
        if let Some((_, rest)) = line.split_once(" required by ") {
            if let Some(pkg) = rest.split_whitespace().next() {
                let clean = pkg.trim_matches(|c: char| !c.is_alphanumeric() && c != '-' && c != '_' && c != '.' && c != '+');
                if !clean.is_empty() && !deps.iter().any(|d| d == clean) {
                    deps.push(clean.to_string());
                }
            }
        }
    }
    deps
}

fn extract_pacman_error(lines: &[String]) -> Option<String> {
    for line in lines.iter().rev() {
        let low = line.to_lowercase();
        if low.starts_with("error:") || low.starts_with("==> error:") || low.contains("failed to commit transaction") {
            return Some(line.clone());
        }
    }
    None
}

fn pacman_is_installed(pkg: &str) -> bool {
    Command::new("/usr/bin/pacman")
        .args(["-Q", pkg])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn flatpak_is_installed(app_id: &str, scope: &str) -> bool {
    let flag = if scope == "system" { "--system" } else { "--user" };
    if Command::new("/usr/bin/flatpak")
        .args(["info", flag, app_id])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
    {
        return true;
    }
    Command::new("/usr/bin/flatpak")
        .args(["info", app_id])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn pacman_safe_shell_cmd(pacman_body: &str, args: &[&str]) -> Command {
    // Runs inside a single pkexec /bin/bash -c invocation:
    //  1. Waits up to 15s if a live pacman holds db.lck; clears stale db.lck if no pacman is alive.
    //  2. Strips DisableDownloadTimeout into a temp pacman.conf so dead mirrors fail over in 10s.
    //  3. Runs the requested pacman command with live unbuffered output.
    let prelude = r#"set -o pipefail
LOCK=/var/lib/pacman/db.lck
if [ -e "$LOCK" ]; then
  waited=0
  while [ -e "$LOCK" ] && pgrep -x pacman >/dev/null 2>&1 && [ $waited -lt 15 ]; do
    echo ":: Waiting for active pacman transaction ($waited/15s)..."
    sleep 1
    waited=$((waited+1))
  done
  if [ -e "$LOCK" ] && ! pgrep -x pacman >/dev/null 2>&1; then
    echo ":: Clearing stale pacman database lock..."
    rm -f "$LOCK"
  fi
fi
if ! pgrep -x pacman >/dev/null 2>&1; then
  rm -rf /var/cache/pacman/pkg/download-* /var/lib/pacman/sync/download-* 2>/dev/null || true
fi
TMPCONF="/tmp/atrium-pacman-$$.conf"
sed '/^[[:space:]]*DisableDownloadTimeout/d' /etc/pacman.conf > "$TMPCONF" 2>/dev/null || TMPCONF=/etc/pacman.conf
trap 'rm -f "/tmp/atrium-pacman-$$.conf"' EXIT
"#;
    let script = format!("{}\n{}", prelude, pacman_body);
    let mut cmd = Command::new("/usr/bin/pkexec");
    cmd.args(["/bin/bash", "-c", &script, "atrium-pacman"]);
    cmd.args(args);
    cmd
}

fn snapshot_pkg_cache() -> (usize, u64) {
    let mut count = 0usize;
    let mut bytes = 0u64;
    if let Ok(rd) = fs::read_dir("/var/cache/pacman/pkg") {
        for e in rd.flatten() {
            if let Ok(m) = e.metadata() {
                count += 1;
                bytes += m.len();
            }
        }
    }
    (count, bytes)
}

fn newest_pkg_cache_name(since: SystemTime) -> Option<(String, usize, u64)> {
    let mut newest: Option<(SystemTime, String)> = None;
    let mut new_count = 0usize;
    let mut new_bytes = 0u64;
    if let Ok(rd) = fs::read_dir("/var/cache/pacman/pkg") {
        for e in rd.flatten() {
            let Ok(m) = e.metadata() else { continue };
            let Ok(mt) = m.modified() else { continue };
            if mt >= since {
                let name = e.file_name().to_string_lossy().to_string();
                if name.ends_with(".sig") {
                    continue;
                }
                new_count += 1;
                new_bytes += m.len();
                if newest.as_ref().map(|(t, _)| mt > *t).unwrap_or(true) {
                    newest = Some((mt, name));
                }
            }
        }
    }
    newest.map(|(_, n)| (n, new_count, new_bytes))
}

fn extract_percent(line: &str) -> Option<i32> {
    let bytes = line.as_bytes();
    for (i, &b) in bytes.iter().enumerate() {
        if b == b'%' && i > 0 {
            let mut j = i;
            while j > 0 && bytes[j - 1].is_ascii_digit() {
                j -= 1;
            }
            if j < i {
                if let Ok(v) = line[j..i].parse::<i32>() {
                    if (0..=100).contains(&v) {
                        return Some(v);
                    }
                }
            }
        }
    }
    None
}

fn run_streaming_capture(cmd: &mut Command, base_stage: &str, base_pct: i32) -> (i32, Vec<String>) {
    cmd.process_group(0)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let Ok(mut child) = cmd.spawn() else {
        emit("Failed to spawn command", 0, "Error: failed to launch backend process");
        return (127, Vec::new());
    };

    let stdout = child.stdout.take();
    let stderr = child.stderr.take();
    let stage_s = base_stage.to_string();
    let captured: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let retrieving = Arc::new(AtomicBool::new(false));
    let done_flag = Arc::new(AtomicBool::new(false));
    let tx_start = SystemTime::now();
    let (init_count, init_bytes) = snapshot_pkg_cache();

    // Background watcher: while pacman is in `Retrieving packages...`, emit live
    // downloaded file count & MB progress every 500ms so the UI never appears frozen!
    let ret_watch = Arc::clone(&retrieving);
    let done_watch = Arc::clone(&done_flag);
    let h_watch = std::thread::spawn(move || {
        let mut last_bytes = 0u64;
        let mut last_files = 0usize;
        let mut ticks = 0u32;
        while !done_watch.load(Ordering::Relaxed) {
            std::thread::sleep(Duration::from_millis(500));
            if !ret_watch.load(Ordering::Relaxed) || done_watch.load(Ordering::Relaxed) {
                continue;
            }
            ticks += 1;
            if let Some((latest, n_files, n_bytes)) = newest_pkg_cache_name(tx_start) {
                if n_bytes != last_bytes || n_files != last_files || ticks % 4 == 0 {
                    last_bytes = n_bytes;
                    last_files = n_files;
                    let short = latest
                        .trim_end_matches(".part")
                        .split('-')
                        .take(3)
                        .collect::<Vec<_>>()
                        .join("-");
                    let mb = (n_bytes as f64) / (1024.0 * 1024.0);
                    let pct = (24 + ((n_files as i32) * 2).min(42)).min(68);
                    let msg = format!("Downloading {} ({} files · {:.1} MB)…", short, n_files, mb);
                    emit(&msg, pct, &format!("[download] {}", msg));
                }
            } else {
                let (cur_c, cur_b) = snapshot_pkg_cache();
                if cur_b > init_bytes || cur_c > init_count {
                    let mb = (cur_b.saturating_sub(init_bytes) as f64) / (1024.0 * 1024.0);
                    let msg = format!("Downloading packages ({:.1} MB)…", mb);
                    emit(&msg, 35, &format!("[download] {}", msg));
                }
            }
        }
    });

    let cap_err = Arc::clone(&captured);
    let ret_err = Arc::clone(&retrieving);
    let h_err = stderr.map(|mut se| {
        let st = stage_s.clone();
        std::thread::spawn(move || {
            let mut buf = [0u8; 2048];
            let mut pending = String::new();
            let mut last_cr_emit = Instant::now() - Duration::from_secs(1);
            let mut current_stage = st.clone();
            let mut current_pct = base_pct;
            while let Ok(n) = se.read(&mut buf) {
                if n == 0 {
                    break;
                }
                pending.push_str(&String::from_utf8_lossy(&buf[..n]));
                while let Some(pos) = pending.find(|c| c == '\n' || c == '\r') {
                    let delim = pending.as_bytes()[pos];
                    let raw_line: String = pending.drain(..=pos).collect();
                    let clean = raw_line.trim();
                    if clean.is_empty() {
                        continue;
                    }
                    let low = clean.to_lowercase();
                    let mut pct = -1;
                    let mut stage_out = current_stage.clone();
                    if low.contains("cloning") {
                        stage_out = "Cloning source…".into();
                        pct = 14;
                    } else if low.contains("downloading") || low.contains("retrieving") {
                        ret_err.store(true, Ordering::Relaxed);
                        stage_out = "Downloading packages…".into();
                        pct = 24;
                    } else if low.contains("building") || low.contains("compiling") {
                        ret_err.store(false, Ordering::Relaxed);
                        stage_out = "Building package…".into();
                        pct = 55;
                    } else if low.contains("packaging") || low.contains("creating package") {
                        ret_err.store(false, Ordering::Relaxed);
                        stage_out = "Creating package…".into();
                        pct = 75;
                    } else if let Some(p) = extract_percent(clean) {
                        if low.contains("receiving objects") || low.contains("cloning") {
                            stage_out = format!("Cloning source ({}%)…", p);
                            pct = 12 + (p * 12 / 100);
                        } else if low.contains("resolving deltas") {
                            stage_out = format!("Unpacking source ({}%)…", p);
                            pct = 24 + (p * 6 / 100);
                        } else {
                            stage_out = format!("Downloading ({}%)…", p);
                            pct = 24 + (p * 44 / 100);
                        }
                    }
                    current_stage = stage_out.clone();
                    if pct >= 0 {
                        current_pct = pct;
                    }
                    if delim == b'\r' {
                        let now = Instant::now();
                        if now.duration_since(last_cr_emit) < Duration::from_millis(350) {
                            continue;
                        }
                        last_cr_emit = now;
                        emit(&stage_out, if pct >= 0 { pct } else { current_pct }, clean);
                    } else {
                        if let Ok(mut guard) = cap_err.lock() {
                            if guard.len() < 400 {
                                guard.push(clean.to_string());
                            }
                        }
                        emit(&stage_out, pct, clean);
                    }
                }
            }
            let rem = pending.trim();
            if !rem.is_empty() {
                if let Ok(mut guard) = cap_err.lock() {
                    if guard.len() < 400 {
                        guard.push(rem.to_string());
                    }
                }
                emit(&current_stage, -1, rem);
            }
        })
    });

    if let Some(mut so) = stdout {
        let mut buf = [0u8; 2048];
        let mut pending = String::new();
        while let Ok(n) = so.read(&mut buf) {
            if n == 0 {
                break;
            }
            pending.push_str(&String::from_utf8_lossy(&buf[..n]));
            while let Some(pos) = pending.find(|c| c == '\n' || c == '\r') {
                let raw_line: String = pending.drain(..=pos).collect();
                let clean = raw_line.trim();
                if clean.is_empty() {
                    continue;
                }
                if let Ok(mut guard) = captured.lock() {
                    if guard.len() < 400 {
                        guard.push(clean.to_string());
                    }
                }
                let mut pct = base_pct;
                let low = clean.to_lowercase();
                let mut st = base_stage.to_string();
                if low.contains("waiting for active pacman") {
                    st = clean.trim_start_matches(":: ").to_string();
                    pct = 10;
                } else if low.contains("synchronizing") || low.contains("syncing") {
                    st = "Syncing repositories…".into();
                    pct = 15;
                } else if low.contains("downloading") || low.contains("retrieving") {
                    retrieving.store(true, Ordering::Relaxed);
                    st = "Downloading packages…".into();
                    pct = 24;
                } else if low.contains("checking keys") || low.contains("keyring") || low.contains("checking package integrity") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Verifying signatures…".into();
                    pct = 70;
                } else if low.contains("loading package files") || low.contains("checking for file conflicts") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Preparing install…".into();
                    pct = 74;
                } else if low.contains("installing") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Installing packages…".into();
                    pct = 82;
                } else if low.contains("upgrading") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Upgrading packages…".into();
                    pct = 82;
                } else if low.contains("removing") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Removing packages…".into();
                    pct = 75;
                } else if low.contains("running post-transaction hooks") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Running system hooks…".into();
                    pct = 92;
                } else if low.contains("installing runtime/") || low.contains("updating runtime/") {
                    retrieving.store(false, Ordering::Relaxed);
                    st = "Fetching Flatpak runtime…".into();
                    if let Some(p) = extract_percent(clean) {
                        pct = 20 + (p * 40 / 100);
                    } else {
                        pct = 38;
                    }
                } else if let Some(p) = extract_percent(clean) {
                    if low.contains("total") || low.contains("download") || retrieving.load(Ordering::Relaxed) {
                        st = format!("Downloading packages ({}%)…", p);
                        pct = 24 + (p * 44 / 100);
                    } else if low.contains("installing") || low.contains("upgrading") {
                        st = format!("Installing ({}%)…", p);
                        pct = 72 + (p * 20 / 100);
                    } else if p > base_pct && p < 98 {
                        pct = p;
                    }
                }
                emit(&st, pct, clean);
            }
        }
        let rem = pending.trim();
        if !rem.is_empty() {
            if let Ok(mut guard) = captured.lock() {
                guard.push(rem.to_string());
            }
            emit(base_stage, base_pct, rem);
        }
    }

    done_flag.store(true, Ordering::Relaxed);
    let _ = h_watch.join();
    if let Some(h) = h_err {
        let _ = h.join();
    }
    let code = child.wait().map(|s| s.code().unwrap_or(1)).unwrap_or(1);
    let lines = captured.lock().map(|g| g.clone()).unwrap_or_default();
    (code, lines)
}

fn run_streaming(cmd: &mut Command, base_stage: &str, base_pct: i32) -> i32 {
    run_streaming_capture(cmd, base_stage, base_pct).0
}

fn strip_dep_ver(dep: &str) -> String {
    dep.split(|c| c == '<' || c == '>' || c == '=' || c == ':')
        .next()
        .unwrap_or("")
        .trim()
        .to_string()
}

fn in_official_repos(dep_base: &str) -> bool {
    Command::new("/usr/bin/pacman")
        .args(["-Sp", "--print-format", "%n", dep_base])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
        || Command::new("/usr/bin/pacman")
            .args(["-Si", dep_base])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false)
}

fn aur_rpc_get(url: &str) -> Option<crate::json::JsonVal> {
    let out = Command::new("/usr/bin/curl")
        .args(["-fsSL", "--max-time", "12", "-A", "AtriumOS-Store/1.0", url])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    parse_json(String::from_utf8_lossy(&out.stdout).trim())
}

fn aur_package_base(pkg: &str) -> String {
    let url = format!("https://aur.archlinux.org/rpc/v5/info?arg[]={}", url_encode(pkg));
    if let Some(v) = aur_rpc_get(&url) {
        if let Some(crate::json::JsonVal::Arr(res)) = v.get("results") {
            if let Some(first) = res.first() {
                let pb = first.get_str("PackageBase");
                if !pb.is_empty() {
                    return pb.to_string();
                }
            }
        }
    }
    pkg.to_string()
}

fn aur_find_provider(dep_base: &str) -> Option<String> {
    let url1 = format!("https://aur.archlinux.org/rpc/v5/info?arg[]={}", url_encode(dep_base));
    if let Some(v) = aur_rpc_get(&url1) {
        if let Some(crate::json::JsonVal::Arr(res)) = v.get("results") {
            if let Some(first) = res.first() {
                let name = first.get_str("Name");
                if !name.is_empty() {
                    return Some(name.to_string());
                }
            }
        }
    }
    let url2 = format!(
        "https://aur.archlinux.org/rpc/v5/search/{}?by=provides",
        url_encode(dep_base)
    );
    if let Some(v) = aur_rpc_get(&url2) {
        if let Some(crate::json::JsonVal::Arr(res)) = v.get("results") {
            // Prioritize exact name match over arbitrary first provides hit.
            if let Some(exact) = res.iter().find(|item| item.get_str("Name") == dep_base) {
                let name = exact.get_str("Name");
                if !name.is_empty() {
                    return Some(name.to_string());
                }
            }
            if let Some(first) = res.first() {
                let name = first.get_str("Name");
                if !name.is_empty() {
                    return Some(name.to_string());
                }
            }
        }
    }
    None
}

pub fn url_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len() * 2);
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.' || b == b'~' {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

fn make_pkexec_makepkg_conf() -> Result<PathBuf, String> {
    let path = env::temp_dir().join(format!("atrium-makepkg-{}.conf", std::process::id()));
    let content = "\
# Generated by Atrium OS Store native Rust AUR builder
source /etc/makepkg.conf
if [[ -d /etc/makepkg.conf.d ]]; then
    for _c in /etc/makepkg.conf.d/*.conf; do
        [[ -r \"$_c\" ]] && source \"$_c\"
    done
fi
_xdg_pacman=\"${XDG_CONFIG_HOME:-$HOME/.config}/pacman\"
if [[ -r \"$_xdg_pacman/makepkg.conf\" ]]; then
    source \"$_xdg_pacman/makepkg.conf\"
elif [[ -r \"$HOME/.makepkg.conf\" ]]; then
    source \"$HOME/.makepkg.conf\"
fi
PACMAN_AUTH=(/usr/bin/pkexec)
DLAGENTS=('file::/usr/bin/curl -qgC - -o %o %u'
          'ftp::/usr/bin/curl -qgfC - --ftp-pasv --retry 3 --retry-delay 3 --connect-timeout 15 --speed-limit 1024 --speed-time 30 -o %o %u'
          'http::/usr/bin/curl -qgb \"\" -fLC - --retry 3 --retry-delay 3 --connect-timeout 15 --speed-limit 1024 --speed-time 30 -o %o %u'
          'https::/usr/bin/curl -qgb \"\" -fLC - --retry 3 --retry-delay 3 --connect-timeout 15 --speed-limit 1024 --speed-time 30 -o %o %u'
          'rsync::/usr/bin/rsync --no-motd -z %u %o'
          'scp::/usr/bin/scp -C %u %o')
";
    fs::write(&path, content).map_err(|e| e.to_string())?;
    Ok(path)
}

fn parse_srcinfo(pkg_dir: &Path) -> (Vec<String>, Vec<String>) {
    let srcinfo = pkg_dir.join(".SRCINFO");
    let text = if srcinfo.is_file() {
        fs::read_to_string(&srcinfo).unwrap_or_default()
    } else {
        Command::new("/usr/bin/makepkg")
            .arg("--printsrcinfo")
            .current_dir(pkg_dir)
            .output()
            .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
            .unwrap_or_default()
    };
    let mut deps = Vec::new();
    let mut keys = Vec::new();
    for raw in text.lines() {
        let line = raw.trim();
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let k = k.trim();
        let v = v.trim();
        if v.is_empty() {
            continue;
        }
        if matches!(
            k,
            "depends" | "makedepends" | "checkdepends" | "depends_x86_64" | "makedepends_x86_64" | "checkdepends_x86_64"
        ) {
            deps.push(v.to_string());
        } else if k == "validpgpkeys" {
            keys.push(v.to_string());
        }
    }
    (deps, keys)
}

fn find_missing_deps(deps: &[String]) -> Vec<String> {
    if deps.is_empty() {
        return Vec::new();
    }
    let Ok(out) = Command::new("/usr/bin/pacman").arg("-T").args(deps).output() else {
        return Vec::new();
    };
    if out.status.success() {
        return Vec::new();
    }
    String::from_utf8_lossy(&out.stdout)
        .lines()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

fn build_aur_recursive(
    pkg: &str,
    build_root: &Path,
    conf_path: &Path,
    visited: &mut HashSet<String>,
    as_dep: bool,
) -> Result<(), String> {
    if !visited.insert(pkg.to_string()) {
        return Ok(());
    }
    let pkg_base = aur_package_base(pkg);
    let pkg_dir = build_root.join(&pkg_base);
    let _ = fs::remove_dir_all(&pkg_dir);

    emit(
        &format!("Fetching {} from AUR…", pkg),
        if as_dep { 18 } else { 10 },
        &format!("[AUR] Cloning https://aur.archlinux.org/{}.git", pkg_base),
    );
    let mut clone_cmd = Command::new("/usr/bin/timeout");
    clone_cmd.env("GIT_TERMINAL_PROMPT", "0").args([
        "45s",
        "/usr/bin/git",
        "clone",
        "--depth",
        "1",
        &format!("https://aur.archlinux.org/{}.git", pkg_base),
        &pkg_dir.to_string_lossy(),
    ]);
    let rc = run_streaming(&mut clone_cmd, "Fetching AUR source…", 15);
    if rc != 0 {
        return Err(format!("Failed to clone AUR repo '{}' (exit {})", pkg_base, rc));
    }

    let (deps, pgp_keys) = parse_srcinfo(&pkg_dir);
    let missing = find_missing_deps(&deps);
    if !missing.is_empty() {
        let mut official_deps = Vec::new();
        let mut aur_deps = Vec::new();
        for d in &missing {
            let base = strip_dep_ver(d);
            if base.is_empty() || base == pkg {
                continue;
            }
            if in_official_repos(&base) {
                if !official_deps.contains(&base) {
                    official_deps.push(base);
                }
            } else if let Some(prov) = aur_find_provider(&base) {
                if !aur_deps.contains(&prov) && !visited.contains(&prov) {
                    aur_deps.push(prov);
                }
            } else if !official_deps.contains(&base) {
                official_deps.push(base);
            }
        }
        if !official_deps.is_empty() {
            emit(
                &format!("Installing {} repository dependencies…", official_deps.len()),
                25,
                &format!("[AUR] Missing repo deps: {}", official_deps.join(", ")),
            );
            let dep_refs: Vec<&str> = official_deps.iter().map(|s| s.as_str()).collect();
            let mut pcmd = pacman_safe_shell_cmd(
                r#"/usr/bin/pacman --config "$TMPCONF" -S --needed --noconfirm --asdeps -- "$@""#,
                &dep_refs,
            );
            let rc = run_streaming(&mut pcmd, "Installing dependencies…", 28);
            if rc != 0 {
                return Err(format!("Failed to install repo dependencies (exit {})", rc));
            }
        }
        for ad in aur_deps {
            emit(
                &format!("Building AUR dependency {}…", ad),
                32,
                &format!("[AUR] Resolving transitive AUR dependency {}", ad),
            );
            build_aur_recursive(&ad, build_root, conf_path, visited, true)?;
        }
    }

    if !pgp_keys.is_empty() {
        let _ = Command::new("/usr/bin/timeout")
            .args([
                "15s",
                "/usr/bin/gpg",
                "--batch",
                "--keyserver",
                "hkps://keyserver.ubuntu.com",
                "--recv-keys",
            ])
            .args(&pgp_keys)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }

    emit(
        &format!("Building {}…", pkg),
        48,
        &format!("[AUR] Running makepkg for {}", pkg),
    );
    let mut mk = Command::new("/usr/bin/makepkg");
    mk.current_dir(&pkg_dir)
        .env("GIT_TERMINAL_PROMPT", "0")
        .env_remove("PACMAN_AUTH")
        .args([
            "--config",
            &conf_path.to_string_lossy(),
            "-s",
            "-f",
            "--noconfirm",
            "--needed",
        ]);
    let rc = run_streaming(&mut mk, &format!("Building {}…", pkg), 55);
    if rc != 0 {
        return Err(format!("makepkg failed for {} (exit {})", pkg, rc));
    }

    let mut archives: Vec<PathBuf> = fs::read_dir(&pkg_dir)
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| {
            let n = p.file_name().and_then(|s| s.to_str()).unwrap_or("");
            n.contains(".pkg.tar.") && !n.ends_with(".sig")
        })
        .collect();
    archives.sort();
    if archives.is_empty() {
        return Err(format!("makepkg produced no package archive for {}", pkg));
    }
    if archives.len() > 1 {
        let prefix = format!("{}-", pkg);
        let matched: Vec<PathBuf> = archives
            .iter()
            .filter(|p| {
                p.file_name()
                    .and_then(|s| s.to_str())
                    .map(|n| n.starts_with(&prefix))
                    .unwrap_or(false)
            })
            .cloned()
            .collect();
        if !matched.is_empty() {
            archives = matched;
        }
    }

    emit(
        &format!("Installing {}…", pkg),
        85,
        &format!("[AUR] Installing {} archive(s) via Polkit", archives.len()),
    );
    let mut inst_args: Vec<String> = Vec::new();
    for a in &archives {
        inst_args.push(a.to_string_lossy().to_string());
    }
    let inst_refs: Vec<&str> = inst_args.iter().map(|s| s.as_str()).collect();
    let inst_body = if as_dep {
        r#"/usr/bin/pacman --config "$TMPCONF" -U --noconfirm --asdeps -- "$@""#
    } else {
        r#"/usr/bin/pacman --config "$TMPCONF" -U --noconfirm -- "$@""#
    };
    let mut inst = pacman_safe_shell_cmd(inst_body, &inst_refs);
    let rc = run_streaming(&mut inst, &format!("Installing {}…", pkg), 88);
    let _ = fs::remove_dir_all(&pkg_dir);
    if rc != 0 {
        return Err(format!("pacman -U failed for {} (exit {})", pkg, rc));
    }
    Ok(())
}

pub fn hidden_atrium_apps_path() -> PathBuf {
    let state = env::var("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into())).join(".local/state"));
    state.join("quickshell/hidden-apps.json")
}

pub fn load_hidden_atrium_apps() -> HashSet<String> {
    let p = hidden_atrium_apps_path();
    let mut out = HashSet::new();
    let Ok(raw) = fs::read_to_string(&p) else { return out };
    if let Some(crate::json::JsonVal::Arr(arr)) = parse_json(raw.trim()) {
        for v in arr {
            if let crate::json::JsonVal::Str(s) = v {
                out.insert(s);
            }
        }
    }
    out
}

fn save_hidden_atrium_apps(set: &HashSet<String>) {
    let p = hidden_atrium_apps_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let mut items: Vec<&String> = set.iter().collect();
    items.sort();
    let body = items.iter().map(|s| json_escape(s)).collect::<Vec<_>>().join(",");
    let _ = fs::write(&p, format!("[{}]\n", body));
}

pub struct AtriumBuiltinSpec {
    pub id: &'static str,
    pub title: &'static str,
    pub desc: &'static str,
    pub desktop: &'static str,
    pub icon: &'static str,
    pub data_paths: &'static [&'static str],
}

// Protected (non-uninstallable): Settings (anidos-settings) and Atrium Store (com.shellyorg.shelly)
pub const ATRIUM_BUILTINS: &[AtriumBuiltinSpec] = &[
    AtriumBuiltinSpec {
        id: "atrium-notes",
        title: "Atrium Notes & To-Do",
        desc: "Markdown notes, task board, and timed reminders",
        desktop: "anidos-notes.desktop",
        icon: "accessories-text-editor",
        data_paths: &[".local/state/quickshell/notes.json", ".local/state/quickshell/tasks.json"],
    },
    AtriumBuiltinSpec {
        id: "atrium-calendar",
        title: "Atrium Calendar",
        desc: "Events, agenda, and reminder schedule",
        desktop: "anidos-calendar.desktop",
        icon: "office-calendar",
        data_paths: &[".local/state/quickshell/calendar.json"],
    },
    AtriumBuiltinSpec {
        id: "atrium-photos",
        title: "Atrium Photos",
        desc: "Photo & video gallery, viewer, and editor (keeps ~/Pictures safe)",
        desktop: "anidos-photos.desktop",
        icon: "multimedia-photo-viewer",
        data_paths: &[".local/state/atrium-photos/favorites.json", ".cache/atrium-media-thumbs"],
    },
    AtriumBuiltinSpec {
        id: "atrium-camera",
        title: "Atrium Camera",
        desc: "Live webcam studio with filters & reactions (keeps ~/Pictures/Camera safe)",
        desktop: "anidos-camera.desktop",
        icon: "camera-web",
        data_paths: &[".local/share/impasto/camera"],
    },
    AtriumBuiltinSpec {
        id: "atrium-calculator",
        title: "Atrium Calculator",
        desc: "Standard, scientific, and unit converter calculator",
        desktop: "anidos-calculator.desktop",
        icon: "accessories-calculator",
        data_paths: &[],
    },
    AtriumBuiltinSpec {
        id: "atrium-clock",
        title: "Atrium Clock",
        desc: "World clocks, timers, stopwatch, and alarms",
        desktop: "anidos-clock.desktop",
        icon: "preferences-system-time",
        data_paths: &[".local/state/quickshell/clock.json"],
    },
    AtriumBuiltinSpec {
        id: "atrium-weather",
        title: "Atrium Weather",
        desc: "Live local weather forecast and conditions",
        desktop: "anidos-weather.desktop",
        icon: "weather-clear",
        data_paths: &[],
    },
    AtriumBuiltinSpec {
        id: "atrium-taskmanager",
        title: "Atrium Task Manager",
        desc: "Processes, performance graphs, startup apps, and services",
        desktop: "anidos-taskmanager.desktop",
        icon: "utilities-system-monitor",
        data_paths: &[".local/state/quickshell/screentime"],
    },
    AtriumBuiltinSpec {
        id: "atrium-appmanager",
        title: "Atrium App Manager",
        desc: "Windows (WAM), Android (MAM), macOS (DAM), and AppImage (LAM) suite",
        desktop: "anidos-appmanager.desktop",
        icon: "system-software-install",
        data_paths: &[".local/share/anid/wam/rules.db"],
    },
    AtriumBuiltinSpec {
        id: "atrium-assistant",
        title: "Atrium AI",
        desc: "Local AI assistant with vision, voice, tools, and chat history",
        desktop: "anidos-assistant.desktop",
        icon: "atrium-assistant",
        data_paths: &[".hermes/memories"],
    },
];

fn update_dock_pin_removed(desktop_stem: &str) {
    let p = env::var("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into())).join(".local/state"))
        .join("quickshell/settings.json");
    let Ok(raw) = fs::read_to_string(&p) else { return };
    // Best-effort surgical Python JSON update to avoid stripping unrelated settings fields
    let script = r#"
import json, sys
p, stem = sys.argv[1], sys.argv[2]
d = json.load(open(p, "r", encoding="utf-8"))
pins = d.get("dockPinned")
if isinstance(pins, list):
    d["dockPinned"] = [x for x in pins if x != stem and x != stem + ".desktop"]
    open(p, "w", encoding="utf-8").write(json.dumps(d, indent=4) + "\n")
"#;
    let _ = Command::new("/usr/bin/python3")
        .args(["-c", script, &p.to_string_lossy(), desktop_stem])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

pub fn run_tx(args: &[String]) {
    // Usage: tx <install|remove|remove-cascade|upgrade> <standard|aur|flatpak|atrium> <pkg> [user|system]
    let action = args.first().map(|s| s.as_str()).unwrap_or("");
    let source = args.get(1).map(|s| s.as_str()).unwrap_or("standard");
    let pkg = args.get(2).map(|s| s.as_str()).unwrap_or("");
    let scope = args.get(3).map(|s| s.as_str()).unwrap_or("user");

    let exit_code: i32 = match (action, source) {
        ("remove", "atrium") => {
            if let Some(spec) = ATRIUM_BUILTINS.iter().find(|b| b.id == pkg) {
                emit(&format!("Removing {}…", spec.title), 25, &format!("[atrium] Hiding built-in app {}", spec.title));
                let home = PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into()));
                let local_apps = home.join(".local/share/applications");
                let _ = fs::create_dir_all(&local_apps);
                let dst = local_apps.join(spec.desktop);
                let sys_src = Path::new("/usr/share/applications").join(spec.desktop);
                let mut content = fs::read_to_string(&dst)
                    .or_else(|_| fs::read_to_string(&sys_src))
                    .unwrap_or_else(|_| format!("[Desktop Entry]\nType=Application\nName={}\n", spec.title));
                // Remove any prior Hidden/NoDisplay lines and mark hidden
                let filtered: Vec<&str> = content
                    .lines()
                    .filter(|l| !l.trim().starts_with("Hidden=") && !l.trim().starts_with("NoDisplay="))
                    .collect();
                content = format!("{}\nHidden=true\nNoDisplay=true\n", filtered.join("\n"));
                let _ = fs::write(&dst, content);
                // Record in hidden-apps.json
                let mut hidden = load_hidden_atrium_apps();
                hidden.insert(spec.id.to_string());
                save_hidden_atrium_apps(&hidden);
                // Unpin from dock
                let stem = spec.desktop.trim_end_matches(".desktop");
                update_dock_pin_removed(stem);
                // Wipe app user data (NEVER touches ~/Pictures/ or ~/Pictures/Camera/)
                for rel in spec.data_paths {
                    let target = home.join(rel);
                    if target.is_dir() {
                        let _ = fs::remove_dir_all(&target);
                    } else if target.is_file() {
                        let _ = fs::remove_file(&target);
                    }
                }
                emit("Completed", 100, &format!("[ok] Removed '{}' and cleared its app data. You can reinstall it anytime from Atrium Store.", spec.title));
                0
            } else {
                emit("Protected app", 0, &format!("[error] '{}' is protected or unknown and cannot be uninstalled.", pkg));
                1
            }
        }
        ("install", "atrium") => {
            if let Some(spec) = ATRIUM_BUILTINS.iter().find(|b| b.id == pkg) {
                emit(&format!("Restoring {}…", spec.title), 40, &format!("[atrium] Restoring built-in app {}", spec.title));
                let home = PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into()));
                let dst = home.join(".local/share/applications").join(spec.desktop);
                let sys_src = Path::new("/usr/share/applications").join(spec.desktop);
                if sys_src.is_file() {
                    let _ = fs::copy(&sys_src, &dst);
                } else if dst.is_file() {
                    if let Ok(raw) = fs::read_to_string(&dst) {
                        let clean: Vec<&str> = raw
                            .lines()
                            .filter(|l| !l.trim().starts_with("Hidden=") && !l.trim().starts_with("NoDisplay="))
                            .collect();
                        let _ = fs::write(&dst, clean.join("\n") + "\n");
                    }
                }
                let mut hidden = load_hidden_atrium_apps();
                hidden.remove(spec.id);
                save_hidden_atrium_apps(&hidden);
                emit("Completed", 100, &format!("[ok] Restored '{}'.", spec.title));
                0
            } else {
                emit("Unknown app", 0, &format!("[error] Unknown Atrium app '{}'.", pkg));
                1
            }
        }
        ("install", "standard" | "official") => {
            emit(&format!("Installing {}…", pkg), 10, &format!("[pacman] Installing {}", pkg));
            // Skip redundant -Sy when sync DB is <30 min fresh; auto-retry with -Sy on 404/stale mirror.
            let body = r#"
DB=/var/lib/pacman/sync/extra.db
NEED_SYNC=0
if [ ! -f "$DB" ]; then
  NEED_SYNC=1
else
  NOW=$(date +%s)
  MTIME=$(stat -c %Y "$DB" 2>/dev/null || echo 0)
  if [ $((NOW - MTIME)) -gt 1800 ]; then
    NEED_SYNC=1
  fi
fi
if [ "$NEED_SYNC" -eq 1 ]; then
  /usr/bin/pacman --config "$TMPCONF" -Sy --needed --noconfirm -- "$1"
else
  if ! /usr/bin/pacman --config "$TMPCONF" -S --needed --noconfirm -- "$1"; then
    echo ":: Refreshing repository databases and retrying..."
    /usr/bin/pacman --config "$TMPCONF" -Sy --needed --noconfirm -- "$1"
  fi
fi
"#;
            let mut cmd = pacman_safe_shell_cmd(body, &[pkg]);
            let (rc, lines) = run_streaming_capture(&mut cmd, &format!("Installing {}…", pkg), 50);
            if rc != 0 {
                let reason = extract_pacman_error(&lines)
                    .unwrap_or_else(|| format!("pacman exited with code {}", rc));
                emit("Installation failed", 0, &format!("[error] {}", reason));
                rc
            } else if !pacman_is_installed(pkg) {
                emit(
                    "Verification failed",
                    0,
                    &format!("[error] '{}' is NOT present in local pacman DB after install!", pkg),
                );
                2
            } else {
                emit("Completed", 100, &format!("[ok] Verified '{}' is installed.", pkg));
                0
            }
        }
        ("install", "aur") => {
            let cache_home = env::var("XDG_CACHE_HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|_| PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into())).join(".cache"));
            let build_root = cache_home.join("atrium-aur");
            let _ = fs::create_dir_all(&build_root);
            let conf = match make_pkexec_makepkg_conf() {
                Ok(p) => p,
                Err(e) => {
                    emit("Failed", 0, &format!("[error] {}", e));
                    std::process::exit(1);
                }
            };
            let mut visited = HashSet::new();
            let res = build_aur_recursive(pkg, &build_root, &conf, &mut visited, false);
            let _ = fs::remove_file(&conf);
            match res {
                Ok(()) => {
                    if pacman_is_installed(pkg) {
                        emit("Completed", 100, &format!("[ok] Verified AUR package '{}' is installed.", pkg));
                        0
                    } else {
                        emit("Verification failed", 0, &format!("[error] '{}' not found in pacman DB after build.", pkg));
                        2
                    }
                }
                Err(e) => {
                    emit("Build failed", 0, &format!("[error] {}", e));
                    1
                }
            }
        }
        ("install", "flatpak") => {
            let flag = if scope == "system" { "--system" } else { "--user" };
            emit(&format!("Installing {} (Flatpak)…", pkg), 15, &format!("[flatpak] Installing {} ({})", pkg, scope));
            let mut cmd = if scope == "system" {
                let mut c = Command::new("/usr/bin/pkexec");
                c.args(["/usr/bin/flatpak", "install", "-y", "--noninteractive", "--system", "flathub", pkg]);
                c
            } else {
                let mut c = Command::new("/usr/bin/flatpak");
                c.args(["install", "-y", "--noninteractive", flag, "flathub", pkg]);
                c
            };
            let (rc, lines) = run_streaming_capture(&mut cmd, &format!("Installing {}…", pkg), 55);
            if rc != 0 {
                let reason = extract_pacman_error(&lines)
                    .unwrap_or_else(|| format!("flatpak exited with code {}", rc));
                emit("Flatpak install failed", 0, &format!("[error] {}", reason));
                rc
            } else if !flatpak_is_installed(pkg, scope) {
                emit("Verification failed", 0, &format!("[error] Flatpak '{}' not found after install!", pkg));
                2
            } else {
                emit("Completed", 100, &format!("[ok] Verified Flatpak '{}' is installed.", pkg));
                0
            }
        }
        ("remove", "standard" | "official" | "aur") => {
            emit(&format!("Removing {}…", pkg), 20, &format!("[pacman] Removing {} (safe non-cascade -Rs)", pkg));
            let mut cmd = pacman_safe_shell_cmd(
                r#"/usr/bin/pacman --config "$TMPCONF" -Rs --noconfirm -- "$1""#,
                &[pkg],
            );
            let (rc, lines1) = run_streaming_capture(&mut cmd, &format!("Removing {}…", pkg), 60);
            if rc != 0 {
                let rev1 = extract_reverse_deps(&lines1);
                if !rev1.is_empty() {
                    emit_blocked(
                        &format!("Blocked: required by {}", rev1.join(", ")),
                        &rev1,
                        &format!(
                            "[blocked] '{}' is required by: {}. Use 'Remove with Dependents' only if you intend to remove them too.",
                            pkg,
                            rev1.join(", ")
                        ),
                    );
                    rc
                } else {
                    // Retry with plain -R if -Rs hit an optional/shared dependency cycle
                    emit("Retrying safe remove…", 70, "[pacman] Retrying with pacman -R --noconfirm");
                    let mut cmd2 = pacman_safe_shell_cmd(
                        r#"/usr/bin/pacman --config "$TMPCONF" -R --noconfirm -- "$1""#,
                        &[pkg],
                    );
                    let (rc2, lines2) = run_streaming_capture(&mut cmd2, &format!("Removing {}…", pkg), 80);
                    if rc2 != 0 {
                        let rev2 = extract_reverse_deps(&lines2);
                        if !rev2.is_empty() {
                            emit_blocked(
                                &format!("Blocked: required by {}", rev2.join(", ")),
                                &rev2,
                                &format!(
                                    "[blocked] '{}' is required by: {}. Use 'Remove with Dependents' to force cascade removal.",
                                    pkg,
                                    rev2.join(", ")
                                ),
                            );
                        } else {
                            let reason = extract_pacman_error(&lines2)
                                .unwrap_or_else(|| format!("Could not remove '{}' (exit {})", pkg, rc2));
                            emit("Removal failed", 0, &format!("[error] {}", reason));
                        }
                        rc2
                    } else if pacman_is_installed(pkg) {
                        emit("Verification failed", 0, &format!("[error] '{}' is still installed!", pkg));
                        2
                    } else {
                        emit("Completed", 100, &format!("[ok] Verified '{}' was removed.", pkg));
                        0
                    }
                }
            } else if pacman_is_installed(pkg) {
                emit("Verification failed", 0, &format!("[error] '{}' is still installed!", pkg));
                2
            } else {
                emit("Completed", 100, &format!("[ok] Verified '{}' was removed.", pkg));
                0
            }
        }
        ("remove-cascade", "standard" | "official" | "aur") => {
            emit(
                &format!("Removing {} & dependents…", pkg),
                20,
                &format!("[pacman] Confirmed cascade remove: pacman -Rsc --noconfirm {}", pkg),
            );
            let mut cmd = pacman_safe_shell_cmd(
                r#"/usr/bin/pacman --config "$TMPCONF" -Rsc --noconfirm -- "$1""#,
                &[pkg],
            );
            let (rc, lines) = run_streaming_capture(&mut cmd, &format!("Removing {} & dependents…", pkg), 65);
            if rc != 0 {
                let reason = extract_pacman_error(&lines)
                    .unwrap_or_else(|| format!("pacman -Rsc exited with code {}", rc));
                emit("Cascade removal failed", 0, &format!("[error] {}", reason));
                rc
            } else if pacman_is_installed(pkg) {
                emit("Verification failed", 0, &format!("[error] '{}' is still installed!", pkg));
                2
            } else {
                emit("Completed", 100, &format!("[ok] Verified '{}' and dependents were removed.", pkg));
                0
            }
        }
        ("remove", "flatpak") => {
            // Try matching installation scope cleanly (auto-detect if caller defaulted wrong!)
            let actual_scope = if Command::new("/usr/bin/flatpak")
                .args(["info", "--user", pkg])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success())
                .unwrap_or(false)
            {
                "user"
            } else {
                "system"
            };
            emit(
                &format!("Removing {} (Flatpak)…", pkg),
                20,
                &format!("[flatpak] Uninstalling {} ({})", pkg, actual_scope),
            );
            let mut cmd = if actual_scope == "system" {
                let mut c = Command::new("/usr/bin/pkexec");
                c.args(["/usr/bin/flatpak", "uninstall", "-y", "--noninteractive", "--system", pkg]);
                c
            } else {
                let mut c = Command::new("/usr/bin/flatpak");
                c.args(["uninstall", "-y", "--noninteractive", "--user", pkg]);
                c
            };
            let rc = run_streaming(&mut cmd, &format!("Removing {}…", pkg), 65);
            if rc != 0 {
                emit("Flatpak removal failed", 0, &format!("[error] flatpak uninstall exited with code {}", rc));
                rc
            } else if flatpak_is_installed(pkg, actual_scope) {
                emit("Verification failed", 0, &format!("[error] Flatpak '{}' is still installed!", pkg));
                2
            } else {
                emit("Completed", 100, &format!("[ok] Verified Flatpak '{}' was removed.", pkg));
                0
            }
        }
        ("upgrade", "standard" | "official") => {
            emit("Upgrading system packages…", 10, "[pacman] Running pacman -Syu --noconfirm");
            let mut cmd = pacman_safe_shell_cmd(
                r#"/usr/bin/pacman --config "$TMPCONF" -Syu --noconfirm"#,
                &[],
            );
            let (rc, lines) = run_streaming_capture(&mut cmd, "Upgrading system packages…", 50);
            if rc == 0 {
                emit("Completed", 100, "[ok] System packages upgraded.");
            } else {
                let reason = extract_pacman_error(&lines)
                    .unwrap_or_else(|| format!("pacman -Syu exited with code {}", rc));
                emit("Upgrade failed", 0, &format!("[error] {}", reason));
            }
            rc
        }
        ("upgrade", "flatpak") => {
            emit("Upgrading user Flatpak apps…", 15, "[flatpak] Running flatpak update -y --user");
            let mut cmd_u = Command::new("/usr/bin/flatpak");
            cmd_u.args(["update", "-y", "--noninteractive", "--user"]);
            let rc_u = run_streaming(&mut cmd_u, "Upgrading user Flatpak apps…", 45);

            // Check if any system Flatpak updates exist before prompting pkexec
            let has_sys_updates = Command::new("/usr/bin/flatpak")
                .args(["remote-ls", "--updates", "--system", "--columns=application"])
                .output()
                .map(|o| o.status.success() && !String::from_utf8_lossy(&o.stdout).trim().is_empty())
                .unwrap_or(false);
            let mut rc_s = 0;
            if has_sys_updates {
                emit("Upgrading system Flatpak apps…", 65, "[flatpak] Running flatpak update -y --system");
                let mut cmd_s = Command::new("/usr/bin/pkexec");
                cmd_s.args(["/usr/bin/flatpak", "update", "-y", "--noninteractive", "--system"]);
                rc_s = run_streaming(&mut cmd_s, "Upgrading system Flatpak apps…", 80);
            }
            let rc = if rc_u != 0 { rc_u } else { rc_s };
            if rc == 0 {
                emit("Completed", 100, "[ok] Flatpak apps upgraded.");
            }
            rc
        }
        _ => {
            emit("Invalid action", 0, &format!("[error] Unsupported tx: {} {}", action, source));
            1
        }
    };
    std::process::exit(exit_code);
}

fn is_protected_proc_name(comm: &str) -> bool {
    let low = comm.trim().to_lowercase();
    matches!(
        low.as_str(),
        "qs"
            | "quickshell"
            | "anidos-qs-watch"
            | "anidos-qs-watchdog"
            | "hyprland"
            | "start-hyprland"
            | "sddm"
            | "systemd"
            | "dbus-daemon"
            | "pipewire"
            | "antigravity"
            | "antigravity-app"
    )
}

fn read_proc_ppid_map() -> (std::collections::HashMap<u32, u32>, std::collections::HashMap<u32, Vec<u32>>) {
    let mut ppid_of = std::collections::HashMap::new();
    let mut children = std::collections::HashMap::new();
    let Ok(rd) = fs::read_dir("/proc") else {
        return (ppid_of, children);
    };
    for e in rd.flatten() {
        let Ok(pid) = e.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let Ok(stat) = fs::read_to_string(format!("/proc/{}/stat", pid)) else {
            continue;
        };
        if let Some(rparen) = stat.rfind(')') {
            let rest = &stat[rparen + 1..];
            let mut it = rest.split_whitespace();
            let _state = it.next();
            if let Some(ppid_s) = it.next() {
                if let Ok(ppid) = ppid_s.parse::<u32>() {
                    ppid_of.insert(pid, ppid);
                    children.entry(ppid).or_insert_with(Vec::new).push(pid);
                }
            }
        }
    }
    (ppid_of, children)
}

fn collect_ancestors(start: u32, ppid_of: &std::collections::HashMap<u32, u32>) -> HashSet<u32> {
    let mut set = HashSet::new();
    let mut cur = start;
    for _ in 0..64 {
        if cur <= 1 || !set.insert(cur) {
            break;
        }
        match ppid_of.get(&cur) {
            Some(&p) => cur = p,
            None => break,
        }
    }
    set
}

fn signal_pid(pid: u32, sig: &str) {
    let _ = Command::new("/usr/bin/kill")
        .args([sig, &pid.to_string()])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

pub fn run_cancel(args: &[String]) {
    let pkg = args.first().map(|s| s.as_str()).unwrap_or("");
    let my_pid = std::process::id();
    let (ppid_of, children) = read_proc_ppid_map();
    let ancestors = collect_ancestors(my_pid, &ppid_of);

    // 1. Collect target unprivileged AUR / Flatpak / store tx PIDs and their descendants
    //    NEVER kill qs, quickshell, anidos-qs-watchdog, Hyprland, or own PID/ancestors.
    let mut roots: Vec<u32> = Vec::new();
    for pat in ["anid-sysd store tx", "/usr/bin/makepkg", "/usr/bin/flatpak"] {
        if let Ok(out) = Command::new("/usr/bin/pgrep").args(["-f", pat]).output() {
            for pid_str in String::from_utf8_lossy(&out.stdout).split_whitespace() {
                let Ok(pid) = pid_str.parse::<u32>() else { continue };
                if pid <= 1 || pid == my_pid || ancestors.contains(&pid) {
                    continue;
                }
                let comm = fs::read_to_string(format!("/proc/{}/comm", pid)).unwrap_or_default();
                if is_protected_proc_name(&comm) {
                    continue;
                }
                let cmdline = fs::read_to_string(format!("/proc/{}/cmdline", pid))
                    .unwrap_or_default()
                    .replace('\0', " ");
                if cmdline.contains("store cancel") {
                    continue;
                }
                if !pkg.is_empty() && !cmdline.contains(pkg) && pat != "/usr/bin/makepkg" {
                    continue;
                }
                roots.push(pid);
            }
        }
    }

    let mut targets: Vec<u32> = Vec::new();
    let mut seen = HashSet::new();
    let mut stack = roots;
    while let Some(pid) = stack.pop() {
        if pid <= 1 || pid == my_pid || ancestors.contains(&pid) || !seen.insert(pid) {
            continue;
        }
        let comm = fs::read_to_string(format!("/proc/{}/comm", pid)).unwrap_or_default();
        if is_protected_proc_name(&comm) {
            continue;
        }
        targets.push(pid);
        if let Some(kids) = children.get(&pid) {
            for &kid in kids {
                stack.push(kid);
            }
        }
    }

    if !targets.is_empty() {
        // Kill children first (reverse BFS/DFS order)
        for &pid in targets.iter().rev() {
            signal_pid(pid, "-TERM");
        }
        std::thread::sleep(Duration::from_millis(400));
        for &pid in targets.iter().rev() {
            if Path::new(&format!("/proc/{}", pid)).exists() {
                signal_pid(pid, "-KILL");
            }
        }
    }

    // 2. If privileged pacman is running OR db.lck exists, invoke helperd to cleanly terminate & unlock
    let pacman_running = Command::new("/usr/bin/pgrep")
        .args(["-x", "pacman"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    let lock_exists = Path::new("/var/lib/pacman/db.lck").exists();
    if pacman_running || lock_exists {
        let _ = Command::new("/usr/bin/pkexec")
            .args(["/usr/lib/anid/anidos-helperd", "cancel-shelly", pkg])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
    println!("{{\"ok\":true,\"cancelled\":true}}");
}

fn score_desktop_file(path: &str, pkg: &str) -> Option<(i32, String)> {
    let content = fs::read_to_string(path).ok()?;
    let mut in_entry = false;
    let mut no_display = false;
    let mut hidden = false;
    let mut is_app = true;
    let mut exec_val = String::new();
    for raw in content.lines() {
        let line = raw.trim();
        if line.starts_with('[') && line.ends_with(']') {
            in_entry = line == "[Desktop Entry]";
            continue;
        }
        if !in_entry || line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some((k, v)) = line.split_once('=') {
            let key = k.trim();
            let val = v.trim();
            if key == "NoDisplay" && val.eq_ignore_ascii_case("true") {
                no_display = true;
            } else if key == "Hidden" && val.eq_ignore_ascii_case("true") {
                hidden = true;
            } else if key == "Type" && val != "Application" {
                is_app = false;
            } else if key == "Exec" {
                exec_val = val.to_string();
            }
        }
    }
    if no_display || hidden || !is_app {
        return None;
    }
    let file_name = Path::new(path).file_name()?.to_str()?;
    let stem = file_name.strip_suffix(".desktop")?;
    let low_stem = stem.to_lowercase();
    let low_pkg = pkg.to_lowercase();
    let mut score = 10;
    if low_stem == low_pkg {
        score = 100;
    } else if low_stem.ends_with(&format!(".{}", low_pkg)) {
        score = 90;
    } else if let Some(bin) = exec_val.split_whitespace().next() {
        let bin_base = Path::new(bin).file_name().and_then(|s| s.to_str()).unwrap_or(bin).to_lowercase();
        if bin_base == low_pkg {
            score = 80;
        } else if low_stem.starts_with(&format!("{}-", low_pkg)) || low_stem.starts_with(&format!("{}_", low_pkg)) {
            score = 40;
        }
    }
    Some((score, stem.to_string()))
}

fn display_socket_exists(disp: &str) -> bool {
    let trimmed = disp.trim();
    let Some(rest) = trimmed.strip_prefix(':') else {
        return false;
    };
    let num = rest.split('.').next().unwrap_or("");
    if num.is_empty() || !num.chars().all(|c| c.is_ascii_digit()) {
        return false;
    }
    Path::new(&format!("/tmp/.X11-unix/X{}", num)).exists()
}

fn find_x11_display() -> Option<String> {
    if let Ok(d) = env::var("DISPLAY") {
        if !d.is_empty() && display_socket_exists(&d) {
            return Some(d);
        }
    }
    let my_uid = fs::metadata("/proc/self")
        .ok()
        .map(|m| {
            use std::os::unix::fs::MetadataExt;
            m.uid()
        });
    if let Ok(rd) = fs::read_dir("/tmp/.X11-unix") {
        let mut owned: Vec<String> = Vec::new();
        let mut other: Vec<String> = Vec::new();
        for e in rd.flatten() {
            let Some(name) = e.file_name().to_str().map(|s| s.to_string()) else {
                continue;
            };
            if !(name.starts_with('X') && name.len() > 1 && name[1..].chars().all(|c| c.is_ascii_digit())) {
                continue;
            }
            let is_mine = my_uid
                .and_then(|uid| {
                    use std::os::unix::fs::MetadataExt;
                    e.metadata().ok().map(|m| m.uid() == uid)
                })
                .unwrap_or(false);
            if is_mine {
                owned.push(name);
            } else {
                other.push(name);
            }
        }
        owned.sort();
        other.sort();
        if let Some(first) = owned.first().or_else(|| other.first()) {
            return Some(format!(":{}", &first[1..]));
        }
    }
    None
}

fn configure_clean_gui_env(cmd: &mut Command) {
    cmd.env_remove("QSG_RENDER_LOOP")
        .env_remove("MALLOC_ARENA_MAX")
        .env_remove("QT_QPA_GENERIC_PLUGINS")
        .env("QT_QPA_PLATFORM", "wayland;xcb");
    if let Some(disp) = find_x11_display() {
        cmd.env("DISPLAY", disp);
    }
}

pub fn run_launch(args: &[String]) {
    let mut dry_run = false;
    let mut positional: Vec<&str> = Vec::new();
    for a in args {
        if a == "--dry-run" {
            dry_run = true;
        } else {
            positional.push(a.as_str());
        }
    }
    let pkg = positional.first().copied().unwrap_or("");
    let source = positional.get(1).copied().unwrap_or("standard");
    if pkg.is_empty() {
        return;
    }
    if source == "flatpak" {
        if dry_run {
            println!("{{\"ok\":true,\"kind\":\"flatpak\",\"target\":{}}}", json_escape(pkg));
            return;
        }
        let mut cmd = Command::new("/usr/bin/setsid");
        configure_clean_gui_env(&mut cmd);
        cmd.args(["-f", "/usr/bin/flatpak", "run", pkg])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        let _ = cmd.spawn();
        return;
    }
    // Look up and rank all visible Application .desktop files owned by this package
    let mut candidates: Vec<(i32, String, String)> = Vec::new();
    if let Ok(out) = Command::new("/usr/bin/pacman").args(["-Ql", pkg]).output() {
        for line in String::from_utf8_lossy(&out.stdout).lines() {
            if let Some((_, path)) = line.split_once(' ') {
                let p = path.trim();
                if p.ends_with(".desktop") && p.contains("/applications/") {
                    if let Some((score, desktop_id)) = score_desktop_file(p, pkg) {
                        candidates.push((score, desktop_id, p.to_string()));
                    }
                }
            }
        }
    }
    candidates.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.len().cmp(&b.1.len())));
    if let Some((_score, best_id, best_path)) = candidates.first() {
        if dry_run {
            println!(
                "{{\"ok\":true,\"kind\":\"desktop\",\"desktopId\":{},\"path\":{}}}",
                json_escape(best_id),
                json_escape(best_path)
            );
            return;
        }
        let mut cmd = Command::new("/usr/bin/setsid");
        configure_clean_gui_env(&mut cmd);
        cmd.args(["-f", "/usr/bin/gtk-launch", best_id])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        let _ = cmd.spawn();
        return;
    }
    if dry_run {
        println!("{{\"ok\":false,\"kind\":\"fallback\",\"target\":{}}}", json_escape(pkg));
        return;
    }
    // Fallback: detached gtk-launch or direct binary with clean GUI env
    let mut cmd = Command::new("/usr/bin/setsid");
    configure_clean_gui_env(&mut cmd);
    cmd.args(["-f", "/usr/bin/gtk-launch", pkg])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    if cmd.spawn().is_err() {
        let mut fb = Command::new("/usr/bin/setsid");
        configure_clean_gui_env(&mut fb);
        fb.args(["-f", pkg])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        let _ = fb.spawn();
    }
}
