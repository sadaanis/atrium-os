mod ascii;
mod bt_agent;
mod camera_serve;
mod clicky;
mod clipboard;
mod crypto;
mod desktop_files;
mod dsp;
mod fast_route;
mod json;
mod lan_share;
mod media;
mod plugins;
mod previewer;
mod print;
mod privacy;
mod screentime;
mod shelly_store;
mod spicetify;
mod stats;
mod store_tx;
mod sys_tools;
mod treemap;
mod wave1_tools;
mod wave2_tools;

use std::env;
use std::path::Path;

fn main() {
    let args: Vec<String> = env::args().collect();
    let argv0 = args
        .first()
        .and_then(|s| Path::new(s).file_name())
        .and_then(|n| n.to_str())
        .unwrap_or("anid-sysd");

    match argv0 {
        "stats.py" | "anid-stats" => {
            stats::run(&args[1..]);
            return;
        }
        "desktop_files.py" | "anid-desktop-files" => {
            desktop_files::run(&args[1..]);
            return;
        }
        "privacy.py" | "anid-privacy" => {
            privacy::run();
            return;
        }
        "clipboard.py" | "anid-clipboard" => {
            clipboard::run(&args[1..]);
            return;
        }
        "screentime.py" | "anid-screentime" => {
            screentime::run(&args[1..]);
            return;
        }
        "anid-previewer" => {
            previewer::run();
            return;
        }
        "anid-ascii" => {
            ascii::run(&args[1..]);
            return;
        }
        "plugins_watch.py" | "anid-plugins-watch" => {
            plugins::run_watch();
            return;
        }
        "anid-mamd" => {
            sys_tools::run_mamd();
            return;
        }
        "fonts.py" => {
            sys_tools::run_fonts();
            return;
        }
        "system.py" => {
            sys_tools::run_system(&args[1..]);
            return;
        }
        "machine.py" => {
            sys_tools::run_machine();
            return;
        }
        "vpn.py" => {
            sys_tools::run_vpn(&args[1..]);
            return;
        }
        "waybar_manager.py" => {
            sys_tools::run_waybar(&args[1..]);
            return;
        }
        "applications.py" => {
            sys_tools::run_applications();
            return;
        }
        "account.py" => {
            wave1_tools::run_account(&args[1..]);
            return;
        }
        "arch_news.py" => {
            wave1_tools::run_arch_news();
            return;
        }
        "plugins_scan.py" => {
            wave1_tools::run_plugins_scan();
            return;
        }
        "quicklook_info.py" => {
            wave1_tools::run_quicklook_info(&args[1..]);
            return;
        }
        "version.py" => {
            wave1_tools::run_version(&args[1..]);
            return;
        }
        "updates.py" => {
            wave1_tools::run_updates();
            return;
        }
        "snapshots_limine.py" => {
            wave1_tools::run_snapshots_limine(&args[1..]);
            return;
        }
        "kernel_scx.py" => {
            wave1_tools::run_kernel_scx();
            return;
        }
        "servers.py" => {
            wave2_tools::run_servers(&args[1..]);
            return;
        }
        "screentime_guard.py" => {
            wave2_tools::run_screentime_guard(&args[1..]);
            return;
        }
        "monitors.py" => {
            wave2_tools::run_monitors(&args[1..]);
            return;
        }
        "codex_usage.py" => {
            wave2_tools::run_codex_usage();
            return;
        }
        "github.py" => {
            wave2_tools::run_github(&args[1..]);
            return;
        }
        "markets.py" => {
            wave2_tools::run_markets(&args[1..]);
            return;
        }
        "weather.py" => {
            wave2_tools::run_weather(&args[1..]);
            return;
        }
        _ => {}
    }

    let Some(sub) = args.get(1).map(|s| s.as_str()) else {
        eprintln!(
            "Usage: anid-sysd <stats|desktop-files|privacy|clipboard|screentime|previewer|print|bt-agent|camera-serve|spicetify-bridge|spicetify-mcp|shelly-store|ascii|disk-treemap|ptt-rpc|clicky-capture|plugins-watch|lan-share> [args...]"
        );
        std::process::exit(1);
    };

    let rest = if args.len() > 2 { &args[2..] } else { &[] };
    match sub {
        "stats" => stats::run(rest),
        "desktop-files" | "desktop_files" => desktop_files::run(rest),
        "privacy" => privacy::run(),
        "clipboard" => clipboard::run(rest),
        "screentime" => screentime::run(rest),
        "previewer" => previewer::run(),
        "print" => print::run(rest),
        "bt-agent" => bt_agent::run(),
        "camera-serve" => camera_serve::run(),
        "spicetify-bridge" => spicetify::run_blocking(),
        "spicetify-mcp" => spicetify::run_mcp_stdio(),
        "spicetify-call" => spicetify::run_cli_call(rest),
        "shelly-store" | "store" => shelly_store::run(rest),
        "dsp" => dsp::run(rest),
        "fast-route" => fast_route::run(rest),
        "pointer-move" => clicky::run_pointer_move(rest),
        "media" => media::run(rest),
        "ascii" => ascii::run(rest),
        "disk-treemap" => treemap::run(rest),
        "ptt-rpc" => clicky::run_ptt_rpc(rest),
        "clicky-capture" => clicky::run_capture(rest),
        "plugins-watch" => plugins::run_watch(),
        "lan-share" => lan_share::run(rest),
        "fonts" => sys_tools::run_fonts(),
        "system" => sys_tools::run_system(rest),
        "machine" => sys_tools::run_machine(),
        "vpn" => sys_tools::run_vpn(rest),
        "waybar" => sys_tools::run_waybar(rest),
        "applications" => sys_tools::run_applications(),
        "mamd" => sys_tools::run_mamd(),
        "account" => wave1_tools::run_account(rest),
        "arch-news" => wave1_tools::run_arch_news(),
        "plugins-scan" => wave1_tools::run_plugins_scan(),
        "quicklook-info" => wave1_tools::run_quicklook_info(rest),
        "version" => wave1_tools::run_version(rest),
        "updates" => wave1_tools::run_updates(),
        "snapshots-limine" => wave1_tools::run_snapshots_limine(rest),
        "kernel-scx" => wave1_tools::run_kernel_scx(),
        "servers" => wave2_tools::run_servers(rest),
        "screentime-guard" => wave2_tools::run_screentime_guard(rest),
        "monitors" => wave2_tools::run_monitors(rest),
        "codex-usage" => wave2_tools::run_codex_usage(),
        "github" => wave2_tools::run_github(rest),
        "markets" => wave2_tools::run_markets(rest),
        "weather" => wave2_tools::run_weather(rest),
        _ => {
            eprintln!("anid-sysd: unknown subcommand '{}'", sub);
            std::process::exit(1);
        }
    }
}
