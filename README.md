<div align="center">

<a href="https://atrium.sadaani.com">
  <img src=".github/assets/banner.svg" alt="Atrium OS — A desktop with superpowers." width="100%" />
</a>

<br /><br />

<a href="https://atrium.sadaani.com"><img src="https://img.shields.io/badge/Website-atrium.sadaani.com-0a84ff?style=for-the-badge&labelColor=0b0d12" alt="Website" /></a>
<a href="https://sadaanis.github.io/atrium-os/"><img src="https://img.shields.io/badge/Pages-Mirror-818cf8?style=for-the-badge&labelColor=0b0d12" alt="GitHub Pages" /></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-30d158?style=for-the-badge&labelColor=0b0d12" alt="GPL-3.0" /></a>
<img src="https://img.shields.io/badge/Base-Arch%20%2F%20CachyOS-38bdf8?style=for-the-badge&labelColor=0b0d12" alt="Arch / CachyOS" />
<img src="https://img.shields.io/badge/Shell-Quickshell%20%C2%B7%20Qt%206-c084fc?style=for-the-badge&labelColor=0b0d12" alt="Quickshell" />

<br />

<p>
  <strong>Atrium OS</strong> wraps Arch / CachyOS &amp; Hyprland in a springy <strong>Dynamic Island</strong>,
  live <strong>liquid-glass</strong> materials, a <strong>local-first AI assistant</strong>, and one place to run
  Linux, Windows, Android, and macOS binaries.
</p>

<a href="https://atrium.sadaani.com"><strong>Explore the site →</strong></a>
&nbsp;&nbsp;·&nbsp;&nbsp;
<a href="#download-v01">Download v0.1 ISO</a>
&nbsp;&nbsp;·&nbsp;&nbsp;
<a href="#source-code">Source Code</a>
&nbsp;&nbsp;·&nbsp;&nbsp;
<a href="#desktop-presets">Desktop Presets</a>
&nbsp;&nbsp;·&nbsp;&nbsp;
<a href="#twelve-first-party-apps">Built-In Apps</a>

</div>

---

## Core Experience

<table>
  <tr>
    <td width="33%" valign="top">
      <h3>Dynamic Island</h3>
      <p>Workspaces, clock, media, timers, notifications, launcher, and Atrium AI share one morphing glass capsule — no clutter, no separate panels to hunt for.</p>
    </td>
    <td width="33%" valign="top">
      <h3>Materials &amp; Light</h3>
      <p>Switch every surface live between <strong>Solid</strong>, <strong>Glass</strong>, optical <strong>Liquid</strong> refraction, and dock-only <strong>Transparent</strong> (floating icons only). Real dark &amp; light modes.</p>
    </td>
    <td width="33%" valign="top">
      <h3>Local-First AI</h3>
      <p>Real tool calls for apps, Notes &amp; Tasks reminders, Camera, Store, and Settings. Runs <code>Ternary Bonsai 2 4B</code> or <code>Nanbeige4.3 3B</code> locally, with Moonshine ASR &amp; Kokoro/ZONOS3 voices.</p>
    </td>
  </tr>
</table>

---

## Desktop Presets

One click in Settings — or on the [interactive preview site](https://atrium.sadaani.com/#desktop) — switches bar, dock, titlebars, tiling, and physics:

| Preset | Top / Bottom | Windows | Vibe |
| :--- | :--- | :--- | :--- |
| **Atrium Signature** | Unified Dynamic Island · no bottom dock | Adaptive tiling &amp; floating | Dark frosted glass, signature layout |
| **macOS** | Top notch bar · magnifying glass dock | Floating, left traffic lights | Balanced, tactile, spacious |
| **Windows** | Full-width bottom taskbar · Start grid | Floating with snap layouts | Familiar layout, Atrium polish |
| **Hyprland Classic** | Minimal top Waybar · keyboard launcher | Sharp tiling, crisp borders | Fast, distraction-free workflow |

---

## Universal App Managers

| Engine | Platform | Stack | Status |
| :---: | :--- | :--- | :---: |
| **`LAM`** | Linux | Pacman, AUR, Flatpak &amp; auto-integrated AppImages | `Stable` |
| **`WAM`** | Windows | Wine Staging, Proton-CachyOS &amp; headless Tiny11 GPU VM | `VM · Experimental` |
| **`MAM`** | Android | Waydroid + Google Play integration as native desktop windows | `Beta` |
| **`DAM`** | macOS | Darling-based runtime for CLI &amp; select macOS binaries | `Experimental` |

---

## Twelve First-Party Apps

Every first-party app is native Qt Quick / QML, shares the active material, ships matching dark &amp; light backgroundless vector icons, and can be hidden or removed anytime.

<div align="center">

| | | | | | |
| :---: | :---: | :---: | :---: | :---: | :---: |
| <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-assistant.svg"><img src="site/assets/img/icons/dark/atrium-assistant.svg" width="44" alt="Atrium AI"></picture><br>**Atrium AI** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-store.svg"><img src="site/assets/img/icons/dark/atrium-store.svg" width="44" alt="Store"></picture><br>**Store** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-appmanager.svg"><img src="site/assets/img/icons/dark/atrium-appmanager.svg" width="44" alt="App Manager"></picture><br>**App Manager** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-photos.svg"><img src="site/assets/img/icons/dark/atrium-photos.svg" width="44" alt="Photos"></picture><br>**Photos** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-camera.svg"><img src="site/assets/img/icons/dark/atrium-camera.svg" width="44" alt="Camera"></picture><br>**Camera** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-notes.svg"><img src="site/assets/img/icons/dark/atrium-notes.svg" width="44" alt="Notes"></picture><br>**Notes &amp; Tasks** |
| <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-calendar.svg"><img src="site/assets/img/icons/dark/atrium-calendar.svg" width="44" alt="Calendar"></picture><br>**Calendar** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-clock.svg"><img src="site/assets/img/icons/dark/atrium-clock.svg" width="44" alt="Clock"></picture><br>**Clock** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-calculator.svg"><img src="site/assets/img/icons/dark/atrium-calculator.svg" width="44" alt="Calculator"></picture><br>**Calculator** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-weather.svg"><img src="site/assets/img/icons/dark/atrium-weather.svg" width="44" alt="Weather"></picture><br>**Weather** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-taskmanager.svg"><img src="site/assets/img/icons/dark/atrium-taskmanager.svg" width="44" alt="Task Manager"></picture><br>**Task Manager** | <picture><source media="(prefers-color-scheme: light)" srcset="site/assets/img/icons/light/atrium-settings.svg"><img src="site/assets/img/icons/dark/atrium-settings.svg" width="44" alt="Settings"></picture><br>**Settings** |

</div>

---

## Personalization &amp; Extras

- **Live Wallpapers** — Static images, looping videos, interactive HTML pages, and Wallpaper Engine-format `.zip` archives with click-through desktop interaction.
- **Icon Pack Browser** — Switch installed icon themes live or import `.tar.gz`, `.tar.xz`, and `.zip` packs right from Settings.
- **Studio Audio DSP** — Headless `libjamesdsp` (`atrium-jdspd`) runs system-wide EQ &amp; effects with a ~17 MB footprint, controlled inside Settings.
- **Native Qt/QML Installer** — Carbon-obsidian installer supporting dual-boot resizing, LUKS2 encryption, Btrfs subvolumes, Limine bootable snapshots, and 8 curated app categories (30+ apps).

---

## Under the Hood

| Layer | Technology |
| :--- | :--- |
| **Shell &amp; Apps** | [Quickshell](https://quickshell.org) · Qt 6 · QML |
| **Compositor** | [Hyprland](https://hypr.land) (Lua configuration) |
| **Native Daemons** | Rust (`anid-sysd`) · C (`atrium-jdspd` / `libjamesdsp`) |
| **Base System** | [CachyOS](https://cachyos.org) / Arch Linux · `linux-lts` · Btrfs · Limine |
| **Compatibility** | Wine Staging · Proton-CachyOS · Waydroid · Darling · QEMU/KVM |
| **Installer** | Fullscreen native Qt 6 / QML |

---

## Source Code

The Atrium OS v0.1 source tree lives right in [`os/`](os/):

| Directory | Contents |
| :--- | :--- |
| [`os/quickshell/`](os/quickshell/) | Native Qt 6 / QML shell, Dynamic Island, 12 first-party apps &amp; Rust `anid-sysd` daemon source |
| [`os/hypr/`](os/hypr/) | Hyprland Lua compositor configuration, presets &amp; window rules |
| [`os/system/`](os/system/) | Native Qt/QML installer, systemd units, branding, modprobe &amp; boot configs |
| [`os/bin/`](os/bin/) | Helper scripts and compatibility wrappers (LAM / WAM / MAM / DAM) |
| [`os/applications/`](os/applications/) | `.desktop` entries for first-party apps |
| [`os/icons/`](os/icons/) &amp; [`os/configs/`](os/configs/) | Icon assets &amp; GTK / btop / cava / libjamesdsp configs |

---

## Download v0.1

> **Atrium OS v0.1** (`x86_64` · UEFI · Live + Native Qt/QML Installer · Btrfs + Limine)
>
> - **ISO:** [`AtriumOS-v0.1-x86_64.iso`](https://atrium-iso.sadaani.com/AtriumOS-v0.1-x86_64.iso) (`4.46 GiB` / `4,783,435,776` bytes, served over **Cloudflare R2** with HTTP Range resume support)
> - **SHA-256:** `cf75097052402db9439813f5555ddd546b2a93b2c16b01af4f334a744f7b12d0` ([`.sha256`](https://atrium-iso.sadaani.com/AtriumOS-v0.1-x86_64.iso.sha256))
>
> To keep the ISO lean, heavy optional payloads (Waydroid GAPPS images, Wine, Papirus/WhiteSur icon themes, extra Bibata cursor variants, and Noto CJK fonts) are excluded from `airootfs.sfs` and automatically downloaded on first internet connection after install via `anidos-deferred-apps`.

---

<div align="center">

<sub>Built on <a href="https://github.com/andreumassanet/impasto">Impasto</a> (GPL-3.0) · <a href="https://hypr.land">Hyprland</a> · <a href="https://quickshell.org">Quickshell</a> · <a href="https://cachyos.org">CachyOS</a> / Arch Linux</sub><br />
<sub>Not affiliated with Apple, Microsoft, or Google · © 2026 Atrium OS</sub>

</div>
