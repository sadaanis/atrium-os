# Atrium OS

**A desktop that feels alive.**

Atrium OS is an Arch / CachyOS-based Linux desktop built around a **Dynamic Island**, live **liquid-glass** materials, a **local-first AI assistant**, and unified app compatibility for **Linux, Windows, Android, and macOS** binaries — all driven by Hyprland (Lua config), Quickshell (Qt 6 / QML), and compact native Rust/C daemons.

- **Website:** [https://atrium.sadaani.com](https://atrium.sadaani.com)
- **GitHub Pages mirror:** [https://sadaanis.github.io/atrium-os](https://sadaanis.github.io/atrium-os/)

## Highlights

- **Dynamic Island Navigation & Shell** — Workspaces, clock, music, timers, notifications, launcher, and Atrium AI live inside one springy glass capsule.
- **Four Desktop Presets** — Switch live between **Atrium Signature**, **macOS**, **Windows**, and **Hyprland Classic**.
- **Four Materials** — **Solid**, **Glass**, **Liquid** (optical specular refraction), and dock-only **Transparent** (floating icons only).
- **Local-First Atrium AI** — Built-in assistant with real tool calls (apps, Notes & Tasks reminders, Camera, Store, Settings), voice I/O (Moonshine streaming ASR, Kokoro / ZONOS3 voices), and small local GGUF models (`Ternary Bonsai 2 4B`, `Nanbeige4.3 3B`) or optional cloud providers.
- **Universal App Managers** — `LAM` (Pacman, AUR, Flatpak, AppImage), `WAM` (Wine Staging, Proton-CachyOS, experimental Tiny11 GPU VM), `MAM` (Waydroid + Google Play), and `DAM` (Darling).
- **Twelve First-Party Apps** — Atrium AI, Store, App Manager, Photos (with GIF playback & editing), Camera, Notes & Tasks, Calendar, Clock, Calculator, Weather, Task Manager, and Settings.
- **Customizable Everything** — Live wallpapers (images, videos, HTML, and Wallpaper Engine-format `.zip` packs), separate dark & light backgroundless icon sets, an icon pack browser/importer, and headless `libjamesdsp` audio DSP.
- **Native Qt/QML ISO Installer** — Carbon-obsidian installer with Btrfs subvolumes, Limine bootable snapshots, optional LUKS2 encryption, dual-boot resizing, and 8 curated app categories.

## ISO Status (Early Preview)

Atrium OS v1.0 (`AnidOS-v1.0-x86_64.iso`, ~6.1 GB) targets generic `x86_64-v1` with `linux-lts`, Btrfs, and Limine.

> **Note:** Because GitHub Releases caps single release assets at **2 GB**, the 6.1 GB bootable ISO is distributed outside GitHub Releases. Watch this repository and [atrium.sadaani.com](https://atrium.sadaani.com) for upcoming mirror links and SHA-256 checksums.

## Tech Stack

| Layer | Technology |
| --- | --- |
| Shell & Apps | [Quickshell](https://quickshell.org) · Qt 6 · QML |
| Compositor | [Hyprland](https://hypr.land) (Lua configuration) |
| Native Daemons | Rust (`anid-sysd`) · C (`atrium-jdspd` / `libjamesdsp`) |
| Base System | [CachyOS](https://cachyos.org) / Arch Linux · Btrfs · Limine |
| App Compatibility | Wine Staging · Proton-CachyOS · Waydroid · Darling · QEMU/KVM |
| Installer | Native fullscreen Qt 6 / QML |

## License & Credits

Built on [Impasto](https://github.com/andreumassanet/impasto) (GPL-3.0). See [LICENSE](LICENSE) for details. Not affiliated with Apple, Microsoft, or Google.
