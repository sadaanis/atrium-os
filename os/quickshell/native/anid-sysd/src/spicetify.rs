// Embedded Zero-Overhead Spicetify WebSocket (:27654) + HTTP RPC (:27655) Bridge
// Replaces the 30.4 MiB Python `spicetify_mcp_server.py` background daemon.

use crate::crypto::{base64_encode, json_escape, sha1};
use crate::json::{parse_json, JsonVal};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const WS_PORT: u16 = 27654;
const RPC_PORT: u16 = 27655;
const WS_GUID: &str = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

struct WsClient {
    stream: TcpStream,
}

fn ws_accept_key(client_key: &str) -> String {
    let mut input = String::with_capacity(client_key.len() + WS_GUID.len());
    input.push_str(client_key.trim());
    input.push_str(WS_GUID);
    let digest = sha1(input.as_bytes());
    base64_encode(&digest)
}

fn read_ws_frame(stream: &mut TcpStream) -> io::Result<Option<String>> {
    let mut hdr = [0u8; 2];
    stream.read_exact(&mut hdr)?;
    let opcode = hdr[0] & 0x0f;
    if opcode == 0x08 {
        // Close frame
        return Ok(None);
    }
    let masked = (hdr[1] & 0x80) != 0;
    let mut payload_len = (hdr[1] & 0x7f) as usize;
    if payload_len == 126 {
        let mut ext = [0u8; 2];
        stream.read_exact(&mut ext)?;
        payload_len = u16::from_be_bytes(ext) as usize;
    } else if payload_len == 127 {
        let mut ext = [0u8; 8];
        stream.read_exact(&mut ext)?;
        payload_len = u64::from_be_bytes(ext) as usize;
    }
    if payload_len > 8 * 1024 * 1024 {
        return Ok(None);
    }
    let mut mask_key = [0u8; 4];
    if masked {
        stream.read_exact(&mut mask_key)?;
    }
    let mut data = vec![0u8; payload_len];
    stream.read_exact(&mut data)?;
    if masked {
        for (i, b) in data.iter_mut().enumerate() {
            *b ^= mask_key[i & 3];
        }
    }
    if opcode == 0x09 {
        // Ping -> send Pong
        let _ = write_ws_frame(stream, 0x0a, &data);
        return Ok(Some(String::new()));
    }
    Ok(Some(String::from_utf8_lossy(&data).to_string()))
}

fn write_ws_frame(stream: &mut TcpStream, opcode: u8, payload: &[u8]) -> std::io::Result<()> {
    let mut frame = Vec::with_capacity(10 + payload.len());
    frame.push(0x80 | (opcode & 0x0f));
    if payload.len() < 126 {
        frame.push(payload.len() as u8);
    } else if payload.len() <= 65535 {
        frame.push(126);
        frame.extend_from_slice(&(payload.len() as u16).to_be_bytes());
    } else {
        frame.push(127);
        frame.extend_from_slice(&(payload.len() as u64).to_be_bytes());
    }
    frame.extend_from_slice(payload);
    stream.write_all(&frame)?;
    stream.flush()
}

fn perform_ws_handshake(stream: &mut TcpStream) -> bool {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(4)));
    let Ok(cloned) = stream.try_clone() else {
        return false;
    };
    let mut reader = BufReader::new(cloned);
    let mut sec_key = String::new();
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line).unwrap_or(0) == 0 {
            return false;
        }
        if line == "\r\n" || line == "\n" {
            break;
        }
        if let Some((k, v)) = line.split_once(':') {
            if k.trim().eq_ignore_ascii_case("Sec-WebSocket-Key") {
                sec_key = v.trim().to_string();
            }
        }
    }
    if sec_key.is_empty() {
        return false;
    }
    let accept = ws_accept_key(&sec_key);
    let resp = format!(
        "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {}\r\n\r\n",
        accept
    );
    stream.write_all(resp.as_bytes()).is_ok() && stream.flush().is_ok()
}

fn extract_json_str(json: &str, key: &str) -> Option<String> {
    let pat = format!("\"{}\"", key);
    let idx = json.find(&pat)?;
    let rest = &json[idx + pat.len()..];
    let colon = rest.find(':')?;
    let after = rest[colon + 1..].trim_start();
    if !after.starts_with('"') {
        return None;
    }
    let mut out = String::new();
    let mut chars = after[1..].chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            if let Some(esc) = chars.next() {
                out.push(esc);
            }
        } else if c == '"' {
            return Some(out);
        } else {
            out.push(c);
        }
    }
    None
}

fn extract_json_object_raw(json: &str, key: &str) -> Option<String> {
    let pat = format!("\"{}\"", key);
    let idx = json.find(&pat)?;
    let rest = &json[idx + pat.len()..];
    let colon = rest.find(':')?;
    let after = rest[colon + 1..].trim_start();
    if after.starts_with('{') {
        let mut depth = 0i32;
        let mut in_str = false;
        let mut esc = false;
        for (i, ch) in after.char_indices() {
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
                    '{' => depth += 1,
                    '}' => {
                        depth -= 1;
                        if depth == 0 {
                            return Some(after[..=i].to_string());
                        }
                    }
                    _ => {}
                }
            }
        }
    }
    None
}

fn call_ws_client(client: &Arc<Mutex<Option<WsClient>>>, action: &str, params_raw: &str) -> String {
    let mut guard = match client.lock() {
        Ok(g) => g,
        Err(_) => return "{\"result\":null}".to_string(),
    };
    let Some(ws) = guard.as_mut() else {
        return "{\"result\":null}".to_string();
    };
    let req_id = format!(
        "req_{}",
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos()
    );
    let msg = format!(
        "{{\"id\":{},\"action\":{},\"params\":{}}}",
        json_escape(&req_id),
        json_escape(action),
        if params_raw.is_empty() { "{}" } else { params_raw }
    );
    let _ = ws.stream.set_read_timeout(Some(Duration::from_secs(6)));
    let _ = ws.stream.set_write_timeout(Some(Duration::from_secs(3)));
    if write_ws_frame(&mut ws.stream, 0x01, msg.as_bytes()).is_err() {
        *guard = None;
        return "{\"result\":null}".to_string();
    }
    for _ in 0..8 {
        match read_ws_frame(&mut ws.stream) {
            Ok(Some(txt)) if !txt.is_empty() => {
                if txt.contains(&req_id) {
                    if let Some(err) = extract_json_str(&txt, "error") {
                        return format!("{{\"result\":{{\"error\":{}}}}}", json_escape(&err));
                    }
                    if let Some(res_obj) = extract_json_object_raw(&txt, "result") {
                        return format!("{{\"result\":{}}}", res_obj);
                    }
                    return "{\"result\":{\"ok\":true}}".to_string();
                }
            }
            Ok(Some(_)) => continue,
            _ => {
                *guard = None;
                return "{\"result\":null}".to_string();
            }
        }
    }
    "{\"result\":null}".to_string()
}

pub fn spawn_background_bridge() {
    thread::spawn(|| {
        run_blocking();
    });
}

pub fn run_blocking() {
    let Ok(ws_listener) = TcpListener::bind(("127.0.0.1", WS_PORT)) else {
        return;
    };
    let Ok(rpc_listener) = TcpListener::bind(("127.0.0.1", RPC_PORT)) else {
        return;
    };
    let active_client: Arc<Mutex<Option<WsClient>>> = Arc::new(Mutex::new(None));
    let client_for_ws = Arc::clone(&active_client);

    thread::spawn(move || {
        for stream in ws_listener.incoming().flatten() {
            let mut s = stream;
            if perform_ws_handshake(&mut s) {
                let _ = s.set_read_timeout(Some(Duration::from_secs(6)));
                if let Ok(mut guard) = client_for_ws.lock() {
                    *guard = Some(WsClient { stream: s });
                }
            }
        }
    });

    for mut rpc_stream in rpc_listener.incoming().flatten() {
        let _ = rpc_stream.set_read_timeout(Some(Duration::from_secs(3)));
        let Ok(cloned) = rpc_stream.try_clone() else {
            continue;
        };
        let mut reader = BufReader::new(cloned);
        let mut content_len = 0usize;
        loop {
            let mut line = String::new();
            if reader.read_line(&mut line).unwrap_or(0) == 0 || line == "\r\n" || line == "\n" {
                break;
            }
            if let Some((k, v)) = line.split_once(':') {
                if k.trim().eq_ignore_ascii_case("content-length") {
                    content_len = v.trim().parse::<usize>().unwrap_or(0);
                }
            }
        }
        let mut body = vec![0u8; content_len.min(65536)];
        let _ = reader.read_exact(&mut body);
        let body_str = String::from_utf8_lossy(&body);
        let action = extract_json_str(&body_str, "action").unwrap_or_default();
        let out_json = if action == "__ping__" {
            let spotify_alive = is_spotify_client_running();
            let connected = spotify_alive && active_client.lock().map(|g| g.is_some()).unwrap_or(false);
            if !spotify_alive {
                if let Ok(mut g) = active_client.lock() {
                    *g = None;
                }
            }
            format!("{{\"result\":{{\"ok\":true,\"bridge_connected\":{}}}}}", connected)
        } else {
            let params_raw = extract_json_object_raw(&body_str, "params").unwrap_or_else(|| "{}".to_string());
            call_ws_client(&active_client, &action, &params_raw)
        };
        let http_resp = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
            out_json.len(),
            out_json
        );
        let _ = rpc_stream.write_all(http_resp.as_bytes());
        let _ = rpc_stream.flush();
    }
}

// ── Native Rust MCP stdio server (replaces 79 MiB Python spicetify_mcp_server.py) ──

fn relay_http_call(action: &str, params_json: &str, timeout_s: f32) -> Option<String> {
    let mut stream = TcpStream::connect(("127.0.0.1", RPC_PORT)).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs_f32((timeout_s + 1.5).max(3.0))));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let body = format!(
        "{{\"action\":{},\"params\":{},\"timeout\":{}}}",
        json_escape(action),
        if params_json.trim().is_empty() { "{}" } else { params_json },
        timeout_s
    );
    let req = format!(
        "POST / HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        RPC_PORT,
        body.len(),
        body
    );
    stream.write_all(req.as_bytes()).ok()?;
    let mut raw = String::new();
    let _ = stream.read_to_string(&mut raw);
    let idx = raw.find("\r\n\r\n").or_else(|| raw.find("\n\n"))?;
    let sep = if raw[idx..].starts_with("\r\n\r\n") { 4 } else { 2 };
    let body_out = raw[idx + sep..].trim();
    let val = parse_json(body_out)?;
    if matches!(val.get("result"), None | Some(JsonVal::Null)) {
        return None;
    }
    extract_json_object_raw(body_out, "result")
}

fn is_spotify_client_running() -> bool {
    if playerctl_cmd(&["status"]).0 {
        return true;
    }
    // Exact process name match — never match `spicetify-bridge` or shell args!
    Command::new("pgrep")
        .args(["-x", "spotify"])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn launch_spotify_client() -> &'static str {
    use std::os::unix::process::CommandExt;
    let is_flatpak = Command::new("flatpak")
        .args(["info", "com.spotify.Client"])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false);
    let exec_cmd = if is_flatpak {
        "[workspace special:spotify silent] flatpak run com.spotify.Client --minimized"
    } else {
        "[workspace special:spotify silent] spotify --minimized"
    };
    // Prefer Hyprland silent background workspace so Spotify opens minimized without stealing focus!
    let mut hcmd = Command::new("hyprctl");
    if std::env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default().is_empty() {
        let rt = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| format!("/run/user/{}", unsafe { libc_getuid() }));
        if let Ok(rd) = std::fs::read_dir(format!("{}/hypr", rt)) {
            if let Some(first) = rd.flatten().next() {
                hcmd.env("HYPRLAND_INSTANCE_SIGNATURE", first.file_name());
            }
        }
    }
    let launched_hypr = hcmd
        .args(["dispatch", "exec", exec_cmd])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if launched_hypr {
        return exec_cmd;
    }
    if is_flatpak {
        let _ = Command::new("flatpak")
            .args(["run", "com.spotify.Client", "--minimized"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .process_group(0)
            .spawn();
        "flatpak run com.spotify.Client --minimized"
    } else {
        let _ = Command::new("spotify")
            .arg("--minimized")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .process_group(0)
            .spawn();
        "spotify --minimized"
    }
}

unsafe extern "C" {
    #[link_name = "getuid"]
    fn libc_getuid() -> u32;
}

fn ensure_bridge_or_spawn() {
    if relay_http_call("__ping__", "{}", 1.0).is_none() {
        spawn_background_bridge();
        thread::sleep(Duration::from_millis(80));
    }
}

fn relay_http_call_with_autolaunch(action: &str, params_json: &str, timeout_s: f32) -> Option<String> {
    ensure_bridge_or_spawn();
    if let Some(res) = relay_http_call(action, params_json, timeout_s) {
        if !res.contains("not connected") && !res.contains("bridge_disconnected") {
            return Some(res);
        }
    }
    if !is_spotify_client_running() {
        launch_spotify_client();
    }
    // Wait up to 20s for Spotify Electron + Spicetify WS extension to come online
    for _ in 0..45 {
        thread::sleep(Duration::from_millis(450));
        let connected = relay_http_call("__ping__", "{}", 1.0)
            .and_then(|s| parse_json(&s))
            .map(|v| v.get_bool("bridge_connected"))
            .unwrap_or(false);
        if connected {
            // Brief settle for Spicetify GraphQL / Player API hydration + 3x retry
            thread::sleep(Duration::from_millis(400));
            for attempt in 0..3 {
                if let Some(res) = relay_http_call(action, params_json, timeout_s) {
                    if !res.contains("\"error\"") || attempt == 2 {
                        return Some(res);
                    }
                }
                thread::sleep(Duration::from_millis(650));
            }
            return None;
        }
    }
    None
}

fn playerctl_cmd(args: &[&str]) -> (bool, String) {
    let Ok(out) = Command::new("playerctl").arg("-p").arg("spotify").args(args).output() else {
        return (false, "playerctl not available".to_string());
    };
    let text = String::from_utf8_lossy(if out.stdout.is_empty() { &out.stderr } else { &out.stdout })
        .trim()
        .to_string();
    (out.status.success(), text)
}

fn dispatch_mcp_tool(name: &str, args: Option<&JsonVal>) -> String {
    let get_s = |k: &str| args.and_then(|a| a.get(k)).and_then(|v| v.as_str()).unwrap_or("").to_string();
    let get_query = || -> String {
        for key in ["query", "q", "song", "track", "term", "text", "name"] {
            let v = get_s(key);
            if !v.trim().is_empty() {
                return v;
            }
        }
        String::new()
    };
    let get_b = |k: &str, def: bool| args.and_then(|a| a.get(k)).and_then(|v| v.as_bool()).unwrap_or(def);
    let get_i = |k: &str, def: i64| args.and_then(|a| a.get(k)).and_then(|v| v.as_i64()).unwrap_or(def);

    match name {
        "spotify_launch" => {
            let (ok, _) = playerctl_cmd(&["status"]);
            let connected = relay_http_call("__ping__", "{}", 1.2)
                .and_then(|s| parse_json(&s))
                .map(|v| v.get_bool("bridge_connected"))
                .unwrap_or(false);
            if ok || is_spotify_client_running() {
                return format!("{{\"ok\":true,\"already_running\":true,\"bridge_connected\":{}}}", connected);
            }
            let launched = launch_spotify_client();
            format!("{{\"ok\":true,\"launched\":{}}}", json_escape(launched))
        }
        "spotify_status" => {
            if let Some(res) = relay_http_call("status", "{}", 4.0) {
                if !res.contains("\"error\"") {
                    return res;
                }
            }
            let (ok, status_txt) = playerctl_cmd(&["status"]);
            if !ok {
                return "{\"running\":false,\"status\":\"Stopped / Not running\"}".to_string();
            }
            let (_, title) = playerctl_cmd(&["metadata", "xesam:title"]);
            let (_, artist) = playerctl_cmd(&["metadata", "xesam:artist"]);
            let (_, album) = playerctl_cmd(&["metadata", "xesam:album"]);
            let (_, url) = playerctl_cmd(&["metadata", "xesam:url"]);
            let (_, vol) = playerctl_cmd(&["volume"]);
            format!(
                "{{\"source\":\"mpris\",\"running\":true,\"status\":{},\"title\":{},\"artist\":{},\"album\":{},\"url\":{},\"volume\":{}}}",
                json_escape(&status_txt), json_escape(&title), json_escape(&artist),
                json_escape(&album), json_escape(&url), json_escape(&vol)
            )
        }
        "spotify_playback" => {
            let act = get_s("action").trim().to_lowercase();
            let val = get_s("value");
            let mapped = match act.as_str() {
                "play" => Some(("play", "{}".to_string())),
                "pause" => Some(("pause", "{}".to_string())),
                "toggle" | "play_pause" => Some(("toggle_play", "{}".to_string())),
                "next" => Some(("next", "{}".to_string())),
                "previous" | "prev" => Some(("previous", "{}".to_string())),
                "like" => Some(("toggle_like", "{}".to_string())),
                "shuffle_on" => Some(("set_shuffle", "{\"enabled\":true}".to_string())),
                "shuffle_off" => Some(("set_shuffle", "{\"enabled\":false}".to_string())),
                "repeat_off" => Some(("set_repeat", "{\"mode\":0}".to_string())),
                "repeat_context" => Some(("set_repeat", "{\"mode\":1}".to_string())),
                "repeat_track" => Some(("set_repeat", "{\"mode\":2}".to_string())),
                "volume" => {
                    let v = val.parse::<f64>().unwrap_or(50.0).clamp(0.0, 100.0) as i64;
                    Some(("set_volume", format!("{{\"volume_percent\":{}}}", v)))
                }
                "seek_ms" => {
                    let ms = val.parse::<i64>().unwrap_or(0).max(0);
                    Some(("seek", format!("{{\"position_ms\":{}}}", ms)))
                }
                _ => None,
            };
            if let Some((b_act, b_par)) = mapped {
                if let Some(res) = relay_http_call_with_autolaunch(b_act, &b_par, 4.0) {
                    return res;
                }
            }
            let mpris = match act.as_str() {
                "play" => Some("play"),
                "pause" => Some("pause"),
                "toggle" | "play_pause" => Some("play-pause"),
                "next" => Some("next"),
                "previous" | "prev" => Some("previous"),
                _ => None,
            };
            if let Some(m) = mpris {
                let (ok, out) = playerctl_cmd(&[m]);
                return format!("{{\"ok\":{},\"action\":{},\"detail\":{}}}", ok, json_escape(&act), json_escape(&out));
            }
            if act == "volume" {
                let v = val.parse::<f64>().unwrap_or(50.0).clamp(0.0, 100.0);
                let (ok, out) = playerctl_cmd(&["volume", &format!("{:.2}", v / 100.0)]);
                return format!("{{\"ok\":{},\"volume\":{},\"detail\":{}}}", ok, v as i64, json_escape(&out));
            }
            format!("{{\"error\":\"Unknown playback action: {}\"}}", act)
        }
        "spotify_search" => {
            let query = get_query();
            let types = {
                let t = get_s("types");
                if t.is_empty() { "track,artist,album,playlist".to_string() } else { t }
            };
            let limit = get_i("limit", 8);
            let par = format!("{{\"query\":{},\"types\":{},\"limit\":{}}}", json_escape(&query), json_escape(&types), limit);
            relay_http_call_with_autolaunch("search", &par, 7.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet (open Spotify once).\"}".to_string())
        }
        "spotify_play_search" => {
            let query = get_query();
            let kind = {
                let k = get_s("kind");
                if k.is_empty() { "track".to_string() } else { k }
            };
            let queue_only = get_b("queue_only", false);
            let par = format!("{{\"query\":{},\"kind\":{},\"queue_only\":{}}}", json_escape(&query), json_escape(&kind), queue_only);
            relay_http_call_with_autolaunch("play_search", &par, 7.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet (open Spotify once).\"}".to_string())
        }
        "spotify_play_uri" => {
            let uri = get_s("uri");
            let queue_only = get_b("queue_only", false);
            let act = if queue_only { "add_to_queue" } else { "play_uri" };
            let par = format!("{{\"uri\":{}}}", json_escape(&uri));
            if let Some(res) = relay_http_call_with_autolaunch(act, &par, 5.0) {
                return res;
            }
            if !queue_only {
                let (ok, out) = playerctl_cmd(&["open", &uri]);
                return format!("{{\"ok\":{},\"uri\":{},\"source\":\"mpris\",\"detail\":{}}}", ok, json_escape(&uri), json_escape(&out));
            }
            "{\"error\":\"Spicetify bridge not connected yet (open Spotify first to queue tracks).\"}".to_string()
        }
        "spotify_queue" => relay_http_call_with_autolaunch("get_queue", "{}", 5.0)
            .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet.\"}".to_string()),
        "spotify_playlists" => relay_http_call_with_autolaunch("get_playlists", "{}", 5.0)
            .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet.\"}".to_string()),
        "spotify_liked" => {
            let limit = get_i("limit", 20);
            relay_http_call_with_autolaunch("get_liked", &format!("{{\"limit\":{}}}", limit), 5.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet.\"}".to_string())
        }
        "spotify_library" => {
            let act = get_s("action").trim().to_lowercase();
            let b_act = if matches!(act.as_str(), "save" | "add" | "like") { "save_track" } else { "remove_track" };
            let uri = get_s("uri");
            relay_http_call_with_autolaunch(b_act, &format!("{{\"uri\":{}}}", json_escape(&uri)), 5.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet.\"}".to_string())
        }
        "spotify_create_playlist" => {
            let name = get_s("name");
            relay_http_call_with_autolaunch("create_playlist", &format!("{{\"name\":{}}}", json_escape(&name)), 5.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet.\"}".to_string())
        }
        "spotify_add_to_playlist" => {
            let p_uri = get_s("playlist_uri");
            let t_uri = get_s("track_uri");
            relay_http_call_with_autolaunch("add_to_playlist", &format!("{{\"playlist_uri\":{},\"track_uri\":{}}}", json_escape(&p_uri), json_escape(&t_uri)), 5.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected yet.\"}".to_string())
        }
        "spicetify_marketplace_info" => {
            let home = std::env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string());
            let cfg_dir = PathBuf::from(&home).join(".config/spicetify");
            let list_dir = |sub: &str| -> String {
                let mut names: Vec<String> = std::fs::read_dir(cfg_dir.join(sub))
                    .ok()
                    .into_iter()
                    .flatten()
                    .flatten()
                    .filter_map(|e| e.file_name().into_string().ok())
                    .collect();
                names.sort();
                let parts: Vec<String> = names.iter().map(|n| json_escape(n)).collect();
                format!("[{}]", parts.join(","))
            };
            let connected = relay_http_call("__ping__", "{}", 1.2)
                .and_then(|s| parse_json(&s))
                .map(|v| v.get_bool("bridge_connected"))
                .unwrap_or(false);
            format!(
                "{{\"spicetify_config_dir\":{},\"custom_apps\":{},\"extensions\":{},\"themes\":{},\"bridge_connected\":{}}}",
                json_escape(&cfg_dir.to_string_lossy()),
                list_dir("CustomApps"),
                list_dir("Extensions"),
                list_dir("Themes"),
                connected
            )
        }
        "spicetify_notify" => {
            let msg = get_s("message");
            let is_err = get_b("is_error", false);
            relay_http_call("notify", &format!("{{\"message\":{},\"is_error\":{}}}", json_escape(&msg), is_err), 4.0)
                .unwrap_or_else(|| "{\"error\":\"Spicetify bridge not connected (Spotify not open).\"}".to_string())
        }
        _ => format!("{{\"error\":\"Unknown tool: {}\"}}", name),
    }
}

// MCP stdio JSON-RPC is strictly newline-delimited; keep this payload single-line.
fn mcp_tools_list_json() -> &'static str {
    concat!(
        r#"{"tools":["#,
        r#"{"name":"spotify_search","description":"Search Spotify catalog (tracks, artists, albums, playlists) and return matching names and URIs.","inputSchema":{"type":"object","properties":{"query":{"type":"string","description":"Song, artist, album, or playlist query"},"types":{"type":"string","description":"Comma-separated: track,artist,album,playlist"},"limit":{"type":"integer"}},"required":["query"]}},"#,
        r#"{"name":"spotify_play_search","description":"Search Spotify and immediately play or queue the top matching track, artist, album, or playlist.","inputSchema":{"type":"object","properties":{"query":{"type":"string","description":"Song, artist, album, or playlist to search and play"},"kind":{"type":"string","description":"track, artist, album, or playlist"},"queue_only":{"type":"boolean"}},"required":["query"]}},"#,
        r#"{"name":"spotify_play_uri","description":"Play or queue an exact Spotify URI (e.g. spotify:track:...).","inputSchema":{"type":"object","properties":{"uri":{"type":"string"},"queue_only":{"type":"boolean"}},"required":["uri"]}},"#,
        r#"{"name":"spotify_playback","description":"Control current Spotify playback only (play, pause, toggle, next, previous, volume 0-100, like, shuffle, repeat).","inputSchema":{"type":"object","properties":{"action":{"type":"string","description":"play|pause|toggle|next|previous|volume|seek_ms|shuffle_on|shuffle_off|repeat_off|repeat_context|repeat_track|like"},"value":{"type":"string"}},"required":["action"]}},"#,
        r#"{"name":"spotify_status","description":"Get currently playing Spotify track, artist, album, state, volume, and bridge status.","inputSchema":{"type":"object","properties":{}}},"#,
        r#"{"name":"spotify_launch","description":"Launch Spotify desktop client with Spicetify bridge.","inputSchema":{"type":"object","properties":{}}},"#,
        r#"{"name":"spotify_queue","description":"Inspect currently playing track and upcoming Spotify queue.","inputSchema":{"type":"object","properties":{}}},"#,
        r#"{"name":"spotify_playlists","description":"List user Spotify playlists with names, track counts, and URIs.","inputSchema":{"type":"object","properties":{}}},"#,
        r#"{"name":"spotify_liked","description":"List user recently Liked Songs on Spotify.","inputSchema":{"type":"object","properties":{"limit":{"type":"integer"}}}},"#,
        r#"{"name":"spotify_library","description":"Save or remove a track URI in Spotify Liked Songs (save | remove).","inputSchema":{"type":"object","properties":{"action":{"type":"string"},"uri":{"type":"string"}},"required":["action","uri"]}},"#,
        r#"{"name":"spotify_create_playlist","description":"Create a new Spotify playlist and return its URI.","inputSchema":{"type":"object","properties":{"name":{"type":"string"}},"required":["name"]}},"#,
        r#"{"name":"spotify_add_to_playlist","description":"Add a track URI to a Spotify playlist URI.","inputSchema":{"type":"object","properties":{"playlist_uri":{"type":"string"},"track_uri":{"type":"string"}},"required":["playlist_uri","track_uri"]}},"#,
        r#"{"name":"spicetify_marketplace_info","description":"Inspect installed Spicetify extensions, themes, custom apps, and bridge status.","inputSchema":{"type":"object","properties":{}}},"#,
        r#"{"name":"spicetify_notify","description":"Show an in-app toast notification inside the Spotify client.","inputSchema":{"type":"object","properties":{"message":{"type":"string"},"is_error":{"type":"boolean"}},"required":["message"]}}"#,
        r#"]}"#
    )
}

pub fn run_mcp_stdio() {
    ensure_bridge_or_spawn();
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = stdout.lock();

    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else { break };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let Some(req) = parse_json(trimmed) else { continue };
        let method = req.get_str("method");
        let id_raw = match req.get("id") {
            Some(JsonVal::Str(s)) => Some(json_escape(s)),
            Some(JsonVal::Num(n)) => Some(format!("{}", *n as i64)),
            _ => None,
        };
        let Some(id_str) = id_raw else {
            // Notification (e.g., notifications/initialized) -> no response
            continue;
        };

        let result_json = match method {
            "initialize" => format!(
                "{{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{{\"tools\":{{}}}},\"serverInfo\":{{\"name\":\"spicetify\",\"version\":\"2.0.0-rust\"}}}}"
            ),
            "ping" => "{}".to_string(),
            "tools/list" => mcp_tools_list_json().to_string(),
            "tools/call" => {
                let params = req.get("params");
                let tname = params.and_then(|p| p.get("name")).and_then(|v| v.as_str()).unwrap_or("");
                let targs = params.and_then(|p| p.get("arguments"));
                let txt = dispatch_mcp_tool(tname, targs);
                format!("{{\"content\":[{{\"type\":\"text\",\"text\":{}}}],\"isError\":false}}", json_escape(&txt))
            }
            _ => {
                let err_resp = format!(
                    "{{\"jsonrpc\":\"2.0\",\"id\":{},\"error\":{{\"code\":-32601,\"message\":{}}}}}\n",
                    id_str,
                    json_escape(&format!("Method not found: {}", method))
                );
                let _ = out.write_all(err_resp.as_bytes());
                let _ = out.flush();
                continue;
            }
        };

        let resp = format!("{{\"jsonrpc\":\"2.0\",\"id\":{},\"result\":{}}}\n", id_str, result_json);
        if out.write_all(resp.as_bytes()).is_err() || out.flush().is_err() {
            break;
        }
    }
}

pub fn run_cli_call(args: &[String]) {
    ensure_bridge_or_spawn();
    let Some(tool) = args.first().map(|s| s.as_str()) else {
        println!("{{\"ok\":false,\"error\":\"Usage: anid-sysd spicetify-call <tool> [json]\"}}");
        return;
    };
    let parsed = args.get(1).and_then(|s| parse_json(s));
    println!("{}", dispatch_mcp_tool(tool, parsed.as_ref()));
}
