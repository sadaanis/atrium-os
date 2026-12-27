// High-speed parallel Disk Treemap scanner (inspired by Omarchy's disktree)
// and safe Trash/Delete helper for AnidOS Task Manager.
// Zero external dependencies; uses std::thread::scope and Unix st_blocks/st_dev.

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Mutex;
use std::thread;

struct TreeNode {
    name: String,
    path: String,
    size: u64,
    is_dir: bool,
    regenerable: bool,
    file_count: u64,
    children: Vec<TreeNode>,
}

fn is_regenerable(name: &str, full_path: &str) -> bool {
    matches!(
        name,
        ".cache"
            | "cache"
            | "Cache"
            | "Code Cache"
            | "GPUCache"
            | "ShaderCache"
            | "node_modules"
            | "target"
            | "__pycache__"
            | ".pytest_cache"
            | ".mypy_cache"
            | ".gradle"
            | ".npm"
            | ".pnpm-store"
            | ".yarn"
            | "Trash"
            | "thumbnails"
            | "pkg"
    ) || full_path.contains("/.cache/")
        || full_path.contains("/.cargo/registry")
        || full_path.contains("/var/cache/")
        || full_path.contains("/.local/share/Trash")
}

fn scan_dir(
    path: &Path,
    root_dev: u64,
    depth: usize,
    max_depth: usize,
    max_children: usize,
    seen_inodes: &Mutex<HashSet<(u64, u64)>>,
) -> Option<TreeNode> {
    let meta = fs::symlink_metadata(path).ok()?;
    let dev = meta.dev();
    if dev != root_dev {
        return None;
    }

    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.to_string_lossy().into_owned());
    let path_str = path.to_string_lossy().into_owned();
    let regen = is_regenerable(&name, &path_str);

    if !meta.is_dir() {
        // Deduplicate hardlinks
        if meta.nlink() > 1 {
            let mut set = seen_inodes.lock().unwrap();
            if !set.insert((dev, meta.ino())) {
                return Some(TreeNode {
                    name,
                    path: path_str,
                    size: 0,
                    is_dir: false,
                    regenerable: regen,
                    file_count: 1,
                    children: Vec::new(),
                });
            }
        }
        let disk_bytes = meta.blocks().saturating_mul(512);
        let size = if disk_bytes > 0 { disk_bytes } else { meta.len() };
        return Some(TreeNode {
            name,
            path: path_str,
            size,
            is_dir: false,
            regenerable: regen,
            file_count: 1,
            children: Vec::new(),
        });
    }

    let entries: Vec<PathBuf> = match fs::read_dir(path) {
        Ok(rd) => rd.filter_map(|e| e.ok().map(|x| x.path())).collect(),
        Err(_) => {
            return Some(TreeNode {
                name,
                path: path_str,
                size: meta.blocks().saturating_mul(512),
                is_dir: true,
                regenerable: regen,
                file_count: 0,
                children: Vec::new(),
            });
        }
    };

    let mut children: Vec<TreeNode> = if depth == 0 && entries.len() > 2 {
        // Fan out top-level subdirectories across CPU cores for sub-250ms scans
        let workers = thread::available_parallelism()
            .map(|n| n.get().min(8))
            .unwrap_or(4);
        let chunks: Vec<Vec<PathBuf>> = (0..workers)
            .map(|w| {
                entries
                    .iter()
                    .skip(w)
                    .step_by(workers)
                    .cloned()
                    .collect()
            })
            .collect();

        thread::scope(|s| {
            let mut handles = Vec::with_capacity(workers);
            for chunk in chunks {
                handles.push(s.spawn(move || {
                    let mut local = Vec::with_capacity(chunk.len());
                    for p in chunk {
                        if let Some(node) = scan_dir(&p, root_dev, depth + 1, max_depth, max_children, seen_inodes) {
                            local.push(node);
                        }
                    }
                    local
                }));
            }
            let mut all = Vec::with_capacity(entries.len());
            for h in handles {
                if let Ok(mut v) = h.join() {
                    all.append(&mut v);
                }
            }
            all
        })
    } else {
        let mut local = Vec::with_capacity(entries.len());
        for p in entries {
            if let Some(node) = scan_dir(&p, root_dev, depth + 1, max_depth, max_children, seen_inodes) {
                local.push(node);
            }
        }
        local
    };

    let mut total_size: u64 = meta.blocks().saturating_mul(512);
    let mut total_files: u64 = 0;
    for ch in &children {
        total_size = total_size.saturating_add(ch.size);
        total_files = total_files.saturating_add(ch.file_count);
    }

    if depth >= max_depth {
        children.clear();
    } else {
        children.sort_by(|a, b| b.size.cmp(&a.size));
        if children.len() > max_children {
            let mut other_size: u64 = 0;
            let mut other_files: u64 = 0;
            let mut other_count: usize = 0;
            for rem in children.drain(max_children..) {
                other_size = other_size.saturating_add(rem.size);
                other_files = other_files.saturating_add(rem.file_count);
                other_count += 1;
            }
            if other_size > 0 {
                children.push(TreeNode {
                    name: format!("({} smaller items)", other_count),
                    path: path_str.clone(),
                    size: other_size,
                    is_dir: false,
                    regenerable: false,
                    file_count: other_files,
                    children: Vec::new(),
                });
            }
        }
    }

    Some(TreeNode {
        name,
        path: path_str,
        size: total_size,
        is_dir: true,
        regenerable: regen,
        file_count: total_files,
        children,
    })
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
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
    out.push('"');
    out
}

fn write_node_json(node: &TreeNode, out: &mut String) {
    out.push_str("{\"name\":");
    out.push_str(&json_escape(&node.name));
    out.push_str(",\"path\":");
    out.push_str(&json_escape(&node.path));
    out.push_str(&format!(
        ",\"size\":{},\"isDir\":{},\"regenerable\":{},\"files\":{},\"children\":[",
        node.size,
        if node.is_dir { "true" } else { "false" },
        if node.regenerable { "true" } else { "false" },
        node.file_count
    ));
    for (i, ch) in node.children.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        write_node_json(ch, out);
    }
    out.push_str("]}");
}

pub fn run(args: &[String]) {
    if args.first().map(|s| s.as_str()) == Some("trash") {
        let mut ok = true;
        let mut errors = Vec::new();
        for p in &args[1..] {
            if p.is_empty() || p == "/" || p == "/home" || p == "/usr" || p == "/etc" {
                ok = false;
                errors.push(format!("Refused protected path: {}", p));
                continue;
            }
            let st = Command::new("gio").args(["trash", p]).status();
            match st {
                Ok(s) if s.success() => {}
                _ => {
                    // Fallback: trash-put
                    let st2 = Command::new("trash-put").arg(p).status();
                    if !matches!(st2, Ok(s) if s.success()) {
                        ok = false;
                        errors.push(format!("Failed to trash {}", p));
                    }
                }
            }
        }
        println!(
            "{{\"ok\":{},\"errors\":[{}]}}",
            if ok { "true" } else { "false" },
            errors.iter().map(|e| json_escape(e)).collect::<Vec<_>>().join(",")
        );
        return;
    }

    let mut target = std::env::var("HOME").unwrap_or_else(|_| "/".to_string());
    let mut max_depth: usize = 3;
    let mut max_children: usize = 24;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--depth" | "-d" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<usize>().ok()) {
                    max_depth = v.clamp(1, 6);
                    i += 1;
                }
            }
            "--max-children" | "-n" => {
                if let Some(v) = args.get(i + 1).and_then(|s| s.parse::<usize>().ok()) {
                    max_children = v.clamp(6, 80);
                    i += 1;
                }
            }
            s if !s.starts_with('-') => {
                target = s.to_string();
            }
            _ => {}
        }
        i += 1;
    }

    let path = PathBuf::from(&target);
    let root_dev = match fs::symlink_metadata(&path) {
        Ok(m) => m.dev(),
        Err(e) => {
            println!("{{\"ok\":false,\"error\":{}}}", json_escape(&e.to_string()));
            return;
        }
    };

    let seen = Mutex::new(HashSet::new());
    match scan_dir(&path, root_dev, 0, max_depth, max_children, &seen) {
        Some(tree) => {
            let mut out = String::with_capacity(8192);
            out.push_str("{\"ok\":true,\"tree\":");
            write_node_json(&tree, &mut out);
            out.push('}');
            println!("{}", out);
        }
        None => {
            println!("{{\"ok\":false,\"error\":\"Unable to scan path\"}}");
        }
    }
}
