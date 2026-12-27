// Ephemeral zero-dependency local Wi-Fi file drop HTTP server for DropShelf Pocket.
// Serves staged files over LAN with an auto-generated one-line JSON startup banner
// containing the LAN URL for instant QR code generation.

use std::fs::{self, File};
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream, UdpSocket};
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

fn detect_lan_ip() -> String {
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0") {
        if sock.connect("1.1.1.1:80").is_ok() {
            if let Ok(addr) = sock.local_addr() {
                return addr.ip().to_string();
            }
        }
    }
    "127.0.0.1".to_string()
}

fn handle_client(mut stream: TcpStream, files: Arc<Vec<PathBuf>>) {
    let mut req = [0u8; 4096];
    let n = match stream.read(&mut req) {
        Ok(n) if n > 0 => n,
        _ => return,
    };
    let req_str = String::from_utf8_lossy(&req[..n]);
    let first_line = req_str.lines().next().unwrap_or("");
    let path = first_line.split_whitespace().nth(1).unwrap_or("/");

    if let Some(idx_str) = path.strip_prefix("/dl/") {
        if let Ok(idx) = idx_str.parse::<usize>() {
            if let Some(fp) = files.get(idx) {
                if let Ok(mut f) = File::open(fp) {
                    let meta = fs::metadata(fp).ok();
                    let size = meta.map(|m| m.len()).unwrap_or(0);
                    let fname = fp
                        .file_name()
                        .map(|n| n.to_string_lossy().into_owned())
                        .unwrap_or_else(|| "file".to_string())
                        .replace('"', "_");
                    let hdr = format!(
                        "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Disposition: attachment; filename=\"{}\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        fname, size
                    );
                    let _ = stream.write_all(hdr.as_bytes());
                    let mut buf = [0u8; 65536];
                    while let Ok(r) = f.read(&mut buf) {
                        if r == 0 {
                            break;
                        }
                        if stream.write_all(&buf[..r]).is_err() {
                            break;
                        }
                    }
                    return;
                }
            }
        }
    }

    // Sleek dark HTML index page for mobile browser
    let mut items = String::new();
    for (i, fp) in files.iter().enumerate() {
        let fname = fp
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "file".to_string());
        let size = fs::metadata(fp).map(|m| m.len()).unwrap_or(0);
        let kb = (size as f64) / 1024.0;
        let sz = if kb >= 1024.0 {
            format!("{:.1} MB", kb / 1024.0)
        } else {
            format!("{:.1} KB", kb)
        };
        items.push_str(&format!(
            "<a class='card' href='/dl/{}'><span>{}</span><small>{}</small></a>",
            i, fname, sz
        ));
    }

    let body = format!(
        "<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'><title>Atrium OS DropShelf</title><style>body{{background:#0b0f17;color:#e5eefb;font-family:system-ui,sans-serif;max-width:520px;margin:28px auto;padding:0 16px}}h2{{font-weight:600;color:#7dd3fc}}.card{{display:flex;justify-content:space-between;align-items:center;padding:14px 16px;margin:10px 0;background:#131a26;border:1px solid #243248;border-radius:12px;color:#fff;text-decoration:none}}.card:active{{background:#1c273a}}small{{color:#93a8c8}}</style></head><body><h2>AnidOS DropShelf</h2>{}</body></html>",
        items
    );
    let hdr = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        body.len()
    );
    let _ = stream.write_all(hdr.as_bytes());
    let _ = stream.write_all(body.as_bytes());
}

pub fn run(args: &[String]) {
    let files: Vec<PathBuf> = args
        .iter()
        .filter(|a| !a.starts_with('-'))
        .map(PathBuf::from)
        .filter(|p| p.is_file())
        .collect();
    if files.is_empty() {
        println!("{{\"ok\":false,\"error\":\"No files to share\"}}");
        return;
    }

    let listener = match TcpListener::bind("0.0.0.0:0") {
        Ok(l) => l,
        Err(e) => {
            println!("{{\"ok\":false,\"error\":\"{}\"}}", e);
            return;
        }
    };
    let port = listener.local_addr().map(|a| a.port()).unwrap_or(0);
    let ip = detect_lan_ip();
    println!(
        "{{\"ok\":true,\"url\":\"http://{}:{}/\",\"port\":{},\"count\":{}}}",
        ip,
        port,
        port,
        files.len()
    );
    let _ = std::io::stdout().flush();

    let shared = Arc::new(files);
    for conn in listener.incoming().flatten() {
        let f = Arc::clone(&shared);
        thread::spawn(move || handle_client(conn, f));
    }
}
