use crate::json::json_escape;
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::path::Path;
use std::process::{Command, Output};

fn which_exists(bin: &str) -> bool {
    if let Ok(path_var) = std::env::var("PATH") {
        for dir in path_var.split(':') {
            if dir.is_empty() {
                continue;
            }
            if Path::new(dir).join(bin).is_file() {
                return true;
            }
        }
    }
    Path::new("/usr/bin").join(bin).is_file()
}

fn run_cmd(bin: &str, args: &[&str]) -> Result<Output, String> {
    Command::new(bin)
        .env("LC_ALL", "C")
        .args(args)
        .output()
        .map_err(|e| format!("Failed to launch {}: {}", bin, e))
}

fn run_privileged(bin: &str, args: &[&str]) -> Result<Output, String> {
    let out = run_cmd(bin, args)?;
    if out.status.success() {
        return Ok(out);
    }
    let err = String::from_utf8_lossy(&out.stderr).to_lowercase();
    if err.contains("unauthorized")
        || err.contains("forbidden")
        || err.contains("permission")
        || err.contains("authentication")
        || err.contains("interactive authentication")
        || out.status.code() == Some(1)
    {
        let mut pk_args = Vec::with_capacity(args.len() + 1);
        pk_args.push(bin);
        pk_args.extend_from_slice(args);
        return run_cmd("pkexec", &pk_args);
    }
    Ok(out)
}

fn pct_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            let hex = &s[i + 1..i + 3];
            if let Ok(b) = u8::from_str_radix(hex, 16) {
                out.push(b);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

fn friendly_name_from_uri(uri: &str) -> String {
    let scheme_split = uri.splitn(2, "://").collect::<Vec<_>>();
    if scheme_split.len() != 2 {
        return uri.to_string();
    }
    let scheme = scheme_split[0];
    let rest = scheme_split[1];
    if scheme == "dnssd" {
        let head = rest.split("._").next().unwrap_or(rest);
        let decoded = pct_decode(head).trim().to_string();
        if !decoded.is_empty() {
            return decoded;
        }
    }
    if scheme == "usb" {
        let head = rest.split('?').next().unwrap_or(rest).replace('/', " ");
        let decoded = pct_decode(&head).trim().to_string();
        if !decoded.is_empty() {
            return decoded;
        }
    }
    let host_part = rest.split('/').next().unwrap_or(rest);
    let clean_host = host_part.split(':').next().unwrap_or(host_part);
    let trimmed_dnssd = clean_host.split("._").next().unwrap_or(clean_host);
    let decoded = pct_decode(trimmed_dnssd);
    decoded
        .strip_suffix(".local")
        .unwrap_or(&decoded)
        .trim()
        .to_string()
}

fn sanitize_queue_name(raw: &str) -> String {
    let mut out = String::new();
    let mut prev_us = false;
    for ch in raw.chars() {
        if ch.is_ascii_alphanumeric() || ch == '-' || ch == '_' {
            out.push(ch);
            prev_us = false;
        } else if !prev_us && !out.is_empty() {
            out.push('_');
            prev_us = true;
        }
    }
    while out.ends_with('_') {
        out.pop();
    }
    if out.is_empty() {
        "AnidPrinter".to_string()
    } else {
        out.chars().take(48).collect()
    }
}

fn service_active(unit: &str) -> bool {
    Command::new("systemctl")
        .args(["is-active", "--quiet", unit])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

#[derive(Default)]
struct PrinterInfo {
    name: String,
    uri: String,
    state: String,
    state_reason: String,
    enabled: bool,
    is_default: bool,
    media: String,
    sides: String,
    color_mode: String,
    supported_media: Vec<String>,
    supports_duplex: bool,
    supports_color: bool,
}

fn parse_printer_options(info: &mut PrinterInfo) {
    info.media = "A4".to_string();
    info.sides = "one-sided".to_string();
    info.color_mode = "auto".to_string();
    info.supports_color = true;

    if let Ok(out) = run_cmd("lpoptions", &["-p", &info.name]) {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            for tok in txt.split_whitespace() {
                if let Some((k, v)) = tok.split_once('=') {
                    let clean_v = v.trim_matches('\'').trim_matches('"');
                    match k {
                        "media" | "PageSize" => info.media = normalize_media_token(clean_v),
                        "sides" | "Duplex" => {
                            if clean_v.contains("short") || clean_v == "DuplexTumble" {
                                info.sides = "two-sided-short-edge".to_string();
                            } else if clean_v.contains("long") || clean_v == "DuplexNoTumble" {
                                info.sides = "two-sided-long-edge".to_string();
                            } else {
                                info.sides = "one-sided".to_string();
                            }
                        }
                        "print-color-mode" | "ColorModel" => {
                            let low = clean_v.to_lowercase();
                            if low.contains("mono") || low.contains("gray") {
                                info.color_mode = "monochrome".to_string();
                            } else if low == "color" || low == "rgb" {
                                info.color_mode = "color".to_string();
                            } else {
                                info.color_mode = "auto".to_string();
                            }
                        }
                        _ => {}
                    }
                }
            }
        }
    }

    if let Ok(out) = run_cmd("lpoptions", &["-p", &info.name, "-l"]) {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            for line in txt.lines() {
                if line.starts_with("PageSize/") || line.starts_with("media/") {
                    if let Some((_, rhs)) = line.split_once(':') {
                        for opt in rhs.split_whitespace() {
                            let clean = opt.trim_start_matches('*');
                            if !info.supported_media.contains(&clean.to_string()) {
                                info.supported_media.push(clean.to_string());
                            }
                            if opt.starts_with('*') && info.media == "A4" {
                                info.media = normalize_media_token(clean);
                            }
                        }
                    }
                } else if line.starts_with("Duplex/") || line.starts_with("sides/") {
                    if line.contains("two-sided") || line.contains("Duplex") {
                        info.supports_duplex = true;
                    }
                } else if line.starts_with("ColorModel/") || line.starts_with("print-color-mode/") {
                    if let Some((_, rhs)) = line.split_once(':') {
                        for opt in rhs.split_whitespace() {
                            if opt.starts_with('*') {
                                let clean = opt.trim_start_matches('*').to_lowercase();
                                if clean.contains("gray") || clean.contains("mono") {
                                    info.color_mode = "monochrome".to_string();
                                } else if clean.contains("rgb") || clean.contains("color") {
                                    info.color_mode = "color".to_string();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

fn normalize_media_token(raw: &str) -> String {
    let low = raw.to_lowercase();
    if low == "letter" || low.starts_with("na_letter") {
        "Letter".to_string()
    } else if low == "legal" || low.starts_with("na_legal") {
        "Legal".to_string()
    } else if low == "a4" || low.starts_with("iso_a4") {
        "A4".to_string()
    } else if low == "a5" || low.starts_with("iso_a5") {
        "A5".to_string()
    } else {
        raw.to_string()
    }
}

fn cmd_status() -> String {
    let cups_running = service_active("cups.service");
    let avahi_running = service_active("avahi-daemon.service");
    let sane_available = which_exists("scanimage");

    if !cups_running {
        return format!(
            "{{\"ok\":true,\"cupsRunning\":false,\"avahiRunning\":{},\"saneAvailable\":{},\"defaultPrinter\":\"\",\"printers\":[],\"jobs\":[]}}",
            avahi_running, sane_available
        );
    }

    let mut default_printer = String::new();
    if let Ok(out) = run_cmd("lpstat", &["-d"]) {
        if out.status.success() {
            let txt = String::from_utf8_lossy(&out.stdout);
            for line in txt.lines() {
                if let Some(rest) = line.strip_prefix("system default destination:") {
                    default_printer = rest.trim().to_string();
                }
            }
        }
    }

    let mut map: BTreeMap<String, PrinterInfo> = BTreeMap::new();

    if let Ok(out) = run_cmd("lpstat", &["-v"]) {
        let txt = String::from_utf8_lossy(&out.stdout);
        for line in txt.lines() {
            if let Some(rest) = line.strip_prefix("device for ") {
                if let Some((name, uri)) = rest.split_once(':') {
                    let qname = name.trim().to_string();
                    let entry = map.entry(qname.clone()).or_default();
                    entry.name = qname.clone();
                    entry.uri = uri.trim().to_string();
                    entry.is_default = qname == default_printer;
                }
            }
        }
    }

    if let Ok(out) = run_cmd("lpstat", &["-p"]) {
        let txt = String::from_utf8_lossy(&out.stdout);
        let mut last_name = String::new();
        for line in txt.lines() {
            if line.starts_with("printer ") {
                let parts: Vec<&str> = line.split_whitespace().collect();
                if parts.len() >= 3 {
                    let qname = parts[1].to_string();
                    last_name = qname.clone();
                    let entry = map.entry(qname.clone()).or_default();
                    entry.name = qname.clone();
                    entry.is_default = qname == default_printer;
                    let low = line.to_lowercase();
                    if low.contains("disabled") {
                        entry.enabled = false;
                        entry.state = "paused".to_string();
                    } else if low.contains("printing") {
                        entry.enabled = true;
                        entry.state = "printing".to_string();
                    } else {
                        entry.enabled = true;
                        entry.state = "idle".to_string();
                    }
                    entry.state_reason = line.trim().to_string();
                }
            }
            let _ = &last_name;
        }
    }

    for entry in map.values_mut() {
        parse_printer_options(entry);
    }

    let printers_json = map
        .values()
        .map(|p| {
            let media_json = p
                .supported_media
                .iter()
                .map(|m| json_escape(m))
                .collect::<Vec<_>>()
                .join(",");
            format!(
                "{{\"name\":{},\"uri\":{},\"state\":{},\"stateReason\":{},\"enabled\":{},\"isDefault\":{},\"media\":{},\"sides\":{},\"colorMode\":{},\"supportsDuplex\":{},\"supportsColor\":{},\"supportedMedia\":[{}]}}",
                json_escape(&p.name),
                json_escape(&p.uri),
                json_escape(&p.state),
                json_escape(&p.state_reason),
                p.enabled,
                p.is_default,
                json_escape(&p.media),
                json_escape(&p.sides),
                json_escape(&p.color_mode),
                p.supports_duplex,
                p.supports_color,
                media_json
            )
        })
        .collect::<Vec<_>>()
        .join(",");

    let mut jobs_json_items: Vec<String> = Vec::new();
    if let Ok(out) = run_cmd("lpstat", &["-W", "not-completed", "-o"]) {
        let txt = String::from_utf8_lossy(&out.stdout);
        for line in txt.lines() {
            let parts: Vec<&str> = line.split_whitespace().collect();
            if parts.len() >= 4 {
                let job_id = parts[0];
                let printer = job_id.rsplitn(2, '-').nth(1).unwrap_or("");
                let user = parts[1];
                let size_bytes = parts[2].parse::<u64>().unwrap_or(0);
                let ts = parts[3..].join(" ");
                jobs_json_items.push(format!(
                    "{{\"id\":{},\"printer\":{},\"user\":{},\"sizeBytes\":{},\"submitted\":{}}}",
                    json_escape(job_id),
                    json_escape(printer),
                    json_escape(user),
                    size_bytes,
                    json_escape(&ts)
                ));
            }
        }
    }

    format!(
        "{{\"ok\":true,\"cupsRunning\":true,\"avahiRunning\":{},\"saneAvailable\":{},\"defaultPrinter\":{},\"printers\":[{}],\"jobs\":[{}]}}",
        avahi_running,
        sane_available,
        json_escape(&default_printer),
        printers_json,
        jobs_json_items.join(",")
    )
}

fn cmd_discover() -> String {
    if !service_active("cups.service") {
        return "{\"ok\":false,\"error\":\"CUPS service is not running\"}".to_string();
    }

    let mut configured_uris: HashSet<String> = HashSet::new();
    if let Ok(out) = run_cmd("lpstat", &["-v"]) {
        let txt = String::from_utf8_lossy(&out.stdout);
        for line in txt.lines() {
            if let Some(rest) = line.strip_prefix("device for ") {
                if let Some((_, uri)) = rest.split_once(':') {
                    configured_uris.insert(uri.trim().to_string());
                }
            }
        }
    }

    let mut seen_uris: HashSet<String> = HashSet::new();
    let mut items: Vec<(String, String, String, bool)> = Vec::new(); // (uri, name, kind, driverless)

    if which_exists("ippfind") {
        if let Ok(out) = run_cmd("ippfind", &["-T", "2"]) {
            let txt = String::from_utf8_lossy(&out.stdout);
            for line in txt.lines() {
                let uri = line.trim();
                if uri.starts_with("ipp://") || uri.starts_with("ipps://") {
                    if seen_uris.insert(uri.to_string()) {
                        items.push((
                            uri.to_string(),
                            friendly_name_from_uri(uri),
                            "IPP Everywhere / AirPrint".to_string(),
                            true,
                        ));
                    }
                }
            }
        }
    }

    if let Ok(out) = run_cmd("lpinfo", &["-v"]) {
        let txt = String::from_utf8_lossy(&out.stdout);
        for line in txt.lines() {
            let Some((kind_tag, uri)) = line.trim().split_once(' ') else {
                continue;
            };
            let uri = uri.trim();
            if !uri.contains(":/") {
                continue;
            }
            if uri == "cups-pdf:/" {
                if seen_uris.insert(uri.to_string()) {
                    items.push((
                        uri.to_string(),
                        "Save as PDF (Virtual)".to_string(),
                        "Virtual PDF".to_string(),
                        false,
                    ));
                }
                continue;
            }
            // Skip generic protocol templates with empty host/device
            if uri.ends_with("://") {
                continue;
            }
            let driverless = uri.starts_with("ipp://")
                || uri.starts_with("ipps://")
                || uri.starts_with("dnssd://");
            if seen_uris.insert(uri.to_string()) {
                let kind_label = if uri.starts_with("usb://") {
                    "USB Printer"
                } else if uri.starts_with("dnssd://") {
                    "Network (mDNS / AirPrint)"
                } else if uri.starts_with("ipps://") {
                    "Network (IPPS Encrypted)"
                } else if uri.starts_with("ipp://") {
                    "Network (IPP)"
                } else {
                    kind_tag
                };
                items.push((
                    uri.to_string(),
                    friendly_name_from_uri(uri),
                    kind_label.to_string(),
                    driverless,
                ));
            }
        }
    }

    let printers_json = items
        .iter()
        .map(|(uri, name, kind, driverless)| {
            let added = configured_uris.contains(uri);
            format!(
                "{{\"uri\":{},\"name\":{},\"suggestedQueue\":{},\"kind\":{},\"driverless\":{},\"alreadyAdded\":{}}}",
                json_escape(uri),
                json_escape(name),
                json_escape(&sanitize_queue_name(name)),
                json_escape(kind),
                driverless,
                added
            )
        })
        .collect::<Vec<_>>()
        .join(",");

    format!("{{\"ok\":true,\"printers\":[{}]}}", printers_json)
}

fn cmd_daemon(start: bool) -> String {
    let res = if start {
        run_privileged("systemctl", &["start", "avahi-daemon.service", "cups.service"])
    } else {
        run_privileged("systemctl", &["stop", "cups.service", "cups.socket"])
    };
    match res {
        Ok(out) if out.status.success() => {
            format!(
                "{{\"ok\":true,\"cupsRunning\":{},\"avahiRunning\":{}}}",
                service_active("cups.service"),
                service_active("avahi-daemon.service")
            )
        }
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            format!("{{\"ok\":false,\"error\":{}}}", json_escape(&err))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
    }
}

fn cmd_add(name: &str, uri: &str) -> String {
    let clean_uri = uri.trim();
    if clean_uri.is_empty() {
        return "{\"ok\":false,\"error\":\"Printer URI is required\"}".to_string();
    }
    let fallback_name = friendly_name_from_uri(clean_uri);
    let queue = sanitize_queue_name(if name.trim().is_empty() {
        &fallback_name
    } else {
        name
    });

    if clean_uri == "cups-pdf:/" {
        let ppd = if Path::new("/usr/share/cups/model/CUPS-PDF_opt.ppd").is_file() {
            "/usr/share/cups/model/CUPS-PDF_opt.ppd"
        } else {
            "/usr/share/cups/model/CUPS-PDF.ppd"
        };
        let args = if Path::new(ppd).is_file() {
            vec!["-p", &queue, "-E", "-v", clean_uri, "-P", ppd]
        } else {
            vec!["-p", &queue, "-E", "-v", clean_uri, "-m", "raw"]
        };
        return match run_privileged("lpadmin", &args) {
            Ok(out) if out.status.success() => format!("{{\"ok\":true,\"queue\":{}}}", json_escape(&queue)),
            Ok(out) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(String::from_utf8_lossy(&out.stderr).trim())),
            Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
        };
    }

    match run_privileged("lpadmin", &["-p", &queue, "-E", "-v", clean_uri, "-m", "everywhere"]) {
        Ok(out) if out.status.success() => {
            format!("{{\"ok\":true,\"queue\":{},\"uri\":{}}}", json_escape(&queue), json_escape(clean_uri))
        }
        Ok(first_err) => {
            // Fallback for non-IPP USB/legacy devices using generic IPP/sample PPD
            if let Ok(fallback) = run_privileged("lpadmin", &["-p", &queue, "-E", "-v", clean_uri, "-m", "drv:///sample.drv/generic.ppd"]) {
                if fallback.status.success() {
                    return format!("{{\"ok\":true,\"queue\":{},\"uri\":{}}}", json_escape(&queue), json_escape(clean_uri));
                }
            }
            let err = String::from_utf8_lossy(&first_err.stderr).trim().to_string();
            format!("{{\"ok\":false,\"error\":{}}}", json_escape(&err))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
    }
}

fn cmd_simple_printer_op(op: &str, printer: &str) -> String {
    let q = printer.trim();
    if q.is_empty() {
        return "{\"ok\":false,\"error\":\"Printer name is required\"}".to_string();
    }
    let res = match op {
        "remove" => run_privileged("lpadmin", &["-x", q]),
        "default" => {
            let _ = run_cmd("lpoptions", &["-d", q]);
            run_privileged("lpadmin", &["-d", q])
        }
        "pause" => run_privileged("cupsdisable", &[q]),
        "resume" => run_privileged("cupsenable", &[q]),
        _ => return "{\"ok\":false,\"error\":\"Invalid printer op\"}".to_string(),
    };
    match res {
        Ok(out) if out.status.success() => format!("{{\"ok\":true,\"printer\":{}}}", json_escape(q)),
        Ok(out) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(String::from_utf8_lossy(&out.stderr).trim())),
        Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
    }
}

fn cmd_set_options(args: &[String]) -> String {
    let Some(printer) = args.first().map(|s| s.trim()) else {
        return "{\"ok\":false,\"error\":\"Printer name is required\"}".to_string();
    };
    let mut lp_args: Vec<String> = vec!["-p".into(), printer.into()];
    for a in &args[1..] {
        if let Some(m) = a.strip_prefix("--media=") {
            lp_args.push("-o".into());
            lp_args.push(format!("media={}", m.trim()));
        } else if let Some(s) = a.strip_prefix("--sides=") {
            lp_args.push("-o".into());
            lp_args.push(format!("sides={}", s.trim()));
        } else if let Some(c) = a.strip_prefix("--color=") {
            lp_args.push("-o".into());
            lp_args.push(format!("print-color-mode={}", c.trim()));
        }
    }
    let ref_args: Vec<&str> = lp_args.iter().map(|s| s.as_str()).collect();
    match run_cmd("lpoptions", &ref_args) {
        Ok(out) if out.status.success() => format!("{{\"ok\":true,\"printer\":{}}}", json_escape(printer)),
        Ok(out) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(String::from_utf8_lossy(&out.stderr).trim())),
        Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
    }
}

fn cmd_test_page(printer: &str) -> String {
    let q = printer.trim();
    if q.is_empty() {
        return "{\"ok\":false,\"error\":\"Printer name is required\"}".to_string();
    }
    let test_file = if Path::new("/usr/share/cups/data/default-testpage.pdf").is_file() {
        "/usr/share/cups/data/default-testpage.pdf".to_string()
    } else if Path::new("/usr/share/cups/data/testprint").is_file() {
        "/usr/share/cups/data/testprint".to_string()
    } else {
        let p = "/tmp/anidos-testpage.txt";
        let _ = fs::write(p, "AnidOS CUPS Print Test\n======================\nStatus: OK\n");
        p.to_string()
    };

    match run_cmd("lp", &["-d", q, "-t", "AnidOS Test Page", &test_file]) {
        Ok(out) if out.status.success() => {
            let msg = String::from_utf8_lossy(&out.stdout).trim().to_string();
            format!("{{\"ok\":true,\"message\":{}}}", json_escape(&msg))
        }
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            format!("{{\"ok\":false,\"error\":{}}}", json_escape(&err))
        }
        Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
    }
}

fn cmd_cancel_job(arg: &str, all: bool) -> String {
    let res = if all {
        if arg.trim().is_empty() {
            run_privileged("cancel", &["-a"])
        } else {
            run_privileged("cancel", &["-a", arg.trim()])
        }
    } else {
        run_privileged("cancel", &[arg.trim()])
    };
    match res {
        Ok(out) if out.status.success() => "{\"ok\":true}".to_string(),
        Ok(out) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(String::from_utf8_lossy(&out.stderr).trim())),
        Err(e) => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&e)),
    }
}

pub fn run(args: &[String]) {
    let sub = args.first().map(|s| s.as_str()).unwrap_or("status");
    let out = match sub {
        "status" => cmd_status(),
        "discover" => cmd_discover(),
        "daemon-start" => cmd_daemon(true),
        "daemon-stop" => cmd_daemon(false),
        "add" => cmd_add(
            args.get(1).map(|s| s.as_str()).unwrap_or(""),
            args.get(2).map(|s| s.as_str()).unwrap_or(""),
        ),
        "remove" => cmd_simple_printer_op("remove", args.get(1).map(|s| s.as_str()).unwrap_or("")),
        "default" => cmd_simple_printer_op("default", args.get(1).map(|s| s.as_str()).unwrap_or("")),
        "pause" => cmd_simple_printer_op("pause", args.get(1).map(|s| s.as_str()).unwrap_or("")),
        "resume" => cmd_simple_printer_op("resume", args.get(1).map(|s| s.as_str()).unwrap_or("")),
        "set-options" => cmd_set_options(&args[1..]),
        "test-page" => cmd_test_page(args.get(1).map(|s| s.as_str()).unwrap_or("")),
        "cancel-job" => cmd_cancel_job(args.get(1).map(|s| s.as_str()).unwrap_or(""), false),
        "cancel-all" => cmd_cancel_job(args.get(1).map(|s| s.as_str()).unwrap_or(""), true),
        _ => format!("{{\"ok\":false,\"error\":{}}}", json_escape(&format!("Unknown print subcommand: {}", sub))),
    };
    println!("{}", out);
}
