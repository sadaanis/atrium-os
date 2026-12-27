# AnidOS System Modifications & Feature Changelog

This document provides a comprehensive record of all changes, bug fixes, architecture improvements, and new features implemented in **Atrium OS** during this session.

---

## 1. Appearance, Nautilus (Files) & Dynamic Theming
* **Dynamic Accent Synchronization for Files (Nautilus)**:
  - Resolved the issue where Files stayed in a static brown tone. Injected dynamic CSS injection into `~/.config/gtk-4.0/gtk.css` and `~/.config/gtk-3.0/gtk.css` driven by `theme_manager.py` to continuously reflect active wallpaper and terminal palette accents.
  - Theme updates now apply instantly without requiring session restarts.
* **Files Appearance Customizer**:
  - Created `anidos-files-settings` GUI utility and application launcher (`anidos-files-settings.desktop`).
  - Added support for custom accent palette overrides and custom background image rendering in the file manager.
* **Nautilus Context Menu Integration**:
  - Implemented a Python extension in `~/.local/share/nautilus-python/extensions/impasto.py` adding an entry to the 3-dots / context menu to open the Files Appearance Customizer directly from the file manager.
  - Tagged customization options clearly as experimental.
* **Menu Borders & Styling**:
  - Fixed selection menus and dropdown menus having unexpected double borders or opaque artifacts by updating GTK and Qt CSS popover rules.

---

## 2. Window Management & Hyprland Rules
* **Window Minimization (Super+M & Window Buttons)**:
  - Fixed an issue where the green window button, dock activation, and `Super+M` shortcut overlaid windows on top of all desktops instead of minimizing them.
  - Implemented true minimization logic in `~/.local/bin/anidos-window`, `services/HyprlandService.qml`, and `services/DockService.qml` using Hyprland's `special:minimized` scratchpad workspace.
  - Added an unbreakable invisibility and untouchability defense in `~/.config/hypr/modules/windowrules.lua`: windows matching `workspace = "special:minimized"` are enforced with `opacity = 0.0`, `no_focus = true`, and `no_blur = true`.
  - Added monitor checks across `anidos-window`, `HyprlandService`, and `DockService` to automatically close the `special:minimized` overlay via `toggle_special("minimized")` whenever a window is minimized or restored.
  - Restoring windows via clicking an app in the dock or `Super+M` (`anidos-window restore`) dynamically moves the window to the current workspace (`m+0`), focuses it, and immediately restores full opacity and interaction.
* **Dynamic Island Click-Through & Top Bar Margin**:
  - Fixed an issue where windows moving under the top bar / Dynamic Island became unclickable.
  - Configured proper exclusive zones on Quickshell surfaces, adjusted Hyprland monitor reserved areas, and defined accurate input regions so clicks pass through transparent space around the capsule.
* **Invisible Borders & Shadows Fixes (OnlyOffice & Spotify)**:
  - Removed erroneous blur, invisible borders, and decoration clipping from OnlyOffice and Spotify windows in `windowrules.lua`.
* **Hyprbars Per-App Exclusion**:
  - Implemented `~/.config/quickshell/scripts/hyprbars_manager.py` and `services/HyprbarsService.qml` to allow users to selectively exclude apps from rendering window titlebars (hyprbars).

---

## 3. Top Bar, Dynamic Island & User Profile
* **User Profile Module in Bar**:
  - Replaced the static Impasto branding logo in the top bar with `UserModule.qml`.
  - Displays user avatar, initials, and display name (`SadMan`).
  - Clicking the user module immediately opens Settings directly to the User Profile (`account`) page.

---

## 4. Settings App Architecture & UI Scaling
* **Proportional Scaling & Zoom**:
  - Increased font sizes, icon sizes, row padding, and interactive touch targets across `SettingsWindow.qml`, `SettingsPanel.qml`, `SettingRow.qml`, `NetworkSection.qml`, `BluetoothSection.qml`, and related components to resolve the "too zoomed out" feel.
* **Consolidated "SYSTEM" Category**:
  - Merged `CONNECTIVITY` and `SOUND & POWER` into a single, cohesive **`SYSTEM`** section.
* **Decoupled Standalone Pages**:
  - **Updates Page** (`UpdatesSection.qml`): Standalone page under `SYSTEM` displaying both pending system packages (official Arch repos and AUR) and desktop shell Git commit logs and changed files.
  - **This Machine Page** (`MachineSection.qml`): Standalone page under `SYSTEM` displaying system language switching, processor threads, memory usage, uptime, OS version, and branding.
  - **VPN Page** (`VpnSection.qml`): Dedicated page under `SYSTEM` for WireGuard and OpenVPN tunnels.
* **Session Reorganization**:
  - Removed the old redundant System page from `THE SESSION`.
  - Moved Profiles management (`ProfilesPart.qml`) and Profile Reset into a dedicated `Profiles` tab inside `AppearanceSection.qml`.

---

## 5. Wi-Fi & Network Settings
* **Network Ordering & Range Separation**:
  - Separated available networks from out-of-range saved networks.
  - Networks in range appear on top (with saved in-range networks highlighted).
  - Saved out-of-range networks appear in a separate group below.
* **UI Symmetry & Row Uniformity**:
  - Perfectly aligned network names, signal icons, and security badges.
  - Standardized button widths and positions so Connect and Join buttons are in a uniform column, and Settings and Delete buttons are in a uniform column.
* **Password Modal & Network Join Dialog**:
  - Added an interactive password prompt modal with reveal toggle and cancellation support when joining protected Wi-Fi networks.
* **Dedicated Network Specifications & Advanced Editor Page**:
  - Added a dedicated network details sub-page showing SSID, BSSID, Signal %, Frequency, Channel, Security Protocol, IPv4 Address, Gateway, DNS, MAC address, Autoconnect toggle, and a shortcut to launch the NetworkManager GUI editor.
* **Backend Script**:
  - Enhanced `~/.config/quickshell/scripts/network.py` with `scan`, `details`, `join`, and `delete` commands.

---

## 6. Bluetooth Settings & Pairing Engine
* **Bluetooth Pairing Fix**:
  - Resolved the issue where clicking "Pair" in Bluetooth settings did nothing.
  - Root cause: Quickshell previously lacked a BlueZ pairing agent and called `connectDevice` instead of an actual pairing pipeline; furthermore, the Bluetooth adapter lacked persistent `Pairable = true` mode.
  - Created `~/.config/quickshell/scripts/bluetooth.py` with BlueZ D-Bus Agent and dedicated pairing pipeline: enforces `Pairable = on`, negotiates pairing via `bluetoothctl pair`, automatically trusts devices upon pairing (`bluetoothctl trust`) for seamless future reconnection, and immediately connects (`bluetoothctl connect`).
  - Created and enabled `anidos-bluetooth-agent.service` systemd user daemon so the system always has an active default BlueZ Agent for auto-authorizing standard profiles (A2DP, AudioSink, AVRCP, HID).
  - Updated `BluetoothService.qml` with `pairDevice()` dispatch, `pairingAddress` tracking, and real-time error propagation.
  - Updated `BluetoothSection.qml` to display interactive `"Pairing…"` state with disabled loading pill, accented `"Disconnect"` pill for connected devices, and a dismissible error banner reporting exact BlueZ failure reasons if a remote device rejects authentication or is out of range.
  - Updated Dynamic Island `BluetoothDetail.qml` so clicking available peripherals in the quick island panel triggers device pairing directly.
* **Button Jitter Elimination**:
  - Fixed layout shift where action buttons moved horizontally based on device name length.
  - Implemented a fixed-width action column with dedicated slots for Connect/Disconnect, status spacer, and Forget device.
* **Device Management**:
  - Added device forgetting via `bluetoothctl remove`.
  - Added dedicated connected devices section and unnamed peripherals toggle list.

---

## 7. Audio Settings & Audio Enhancements (Powered by JamesDSP)
* **Settings Page & Tab Renaming**:
  - Renamed the settings section from **Audio & DSP** to **Audio**.
  - Renamed the second tab from **JamesDSP Suite** to **Audio Enhancements**.
  - Added subtle `󰓃 Powered by JamesDSP` branding and attribution footer at the bottom of the enhancements tab.
* **Headless Background Audio Processing**:
  - JamesDSP is now permanently integrated into the AnidOS audio backend via PipeWire filter chains.
  - Hidden from the system tray; its settings are managed completely within AnidOS Settings.
* **App Launcher Entry**:
  - Created `~/.local/share/applications/jamesdsp.desktop` executing `anidos-settings audio/dsp`. JamesDSP is launchable from the App Launcher and opens directly into the settings suite.
* **Audio Presets & Calibration**:
  - Built-in one-click profiles: *Flat / Neutral*, *Bass Master*, *Warm Tube Acoustic*, *Vocal & Clarity*, *Immersive Cinema*, and *Club & EDM*.
  - Ability to save custom tuned configurations as new presets.
* **Live Frequency Response Curve Graph**:
  - Real-time QML Canvas drawing the 15-band EQ curve from 25Hz to 16kHz with dynamic dB markings, frequency guidelines, and subtle gradient fill.
  - 5-band macro controls (*Sub-Bass*, *Bass*, *Midrange*, *Presence*, *Treble & Air*) plus a *Flat Reset* button.
* **Convolver & Impulse Response (IR) Loader**:
  - Convolution engine toggle and active IR display.
  - Built-in selector for installed impulse response files (*Church*, *CorredHRTF*, *SwapChannels*, etc.).
  - File upload/import input field to import custom `.irs` or `.wav` profiles directly into `~/.config/jamesdsp/irs/`.
* **Dynamics, Limiter & Spatial Stage**:
  - Brickwall limiter threshold and release time sliders.
  - Master output post-gain slider.
  - Analog vacuum tube saturation drive.
  - Bauer BS2B binaural crossfeed and dynamic compander.
  - Acoustic reverb chamber with wet level and decay controls.
* **Backend Helper**:
  - Created `~/.config/quickshell/scripts/jamesdsp_helper.py` and `services/JamesdspService.qml` handling real-time D-Bus communication with `me.timschneeberger.jdsp4linux`.
* **BudsLink Wireless Earbuds Integration (in Audio)**:
  - Added native **BudsLink** integration directly into the **Audio** settings page (`AudioSection.qml`), featuring its own dedicated top-level tab (`[ BudsLink ]`) as well as a quick-launcher row under General Audio Output.
  - Implemented `services/BudslinkService.qml` singleton and `~/.config/quickshell/scripts/budslink.py` backend.
  - Cloned upstream repository to `~/.local/share/budslink` (strictly Git clone, zero Flatpak packages).
  - **Connected Accessory Detection**: Automatically identifies connected wireless earbuds (`CMF Buds 2`, `AirPods Pro`, `Galaxy Buds`, `Sony`, etc.) via BlueZ and `BluetoothService`.
  - **Three-Way Battery Monitoring**: Displays real-time battery percentages and charging indicators for Left Earbud, Right Earbud, and Charging Case.
  - **Active Noise Cancellation (ANC)**: 3-way noise control mode selector (`[ Noise Cancellation ]`, `[ Off / Normal ]`, `[ Transparency ]`) with 4-level ANC intensity adjustment (`Low`, `Mid`, `High`, `Adaptive`).
  - **Smart Earbud Features**: Added toggles for In-Ear Wear Detection (auto-pause/resume), Low Latency Gaming Mode (~40ms delay), Spatial Audio 3D surround sound, and Bass Enhance level slider (1 to 5).
  - **Hardware Sound Profile / EQ**: Added quick-switch tuning presets (`Balanced`, `Bass Boost`, `Vocal Enhance`, `Clear Treble`).

---

## 8. VPN Management & Airplane Mode
* **Dedicated VPN Page (`VpnSection.qml` & `services/VpnService.qml`)**:
  - Real-time tunnel status display.
  - Listing of configured WireGuard and OpenVPN connections with Connect, Disconnect, and Delete actions.
  - Import input field to import `.conf` or `.ovpn` configuration files.
  - Shortcut to launch the NetworkManager Connection Editor GUI (`nm-connection-editor`).
* **Airplane Mode Integration**:
  - Added interactive Airplane Mode toggle row directly under the **`SYSTEM`** category in the settings sidebar with live status indicator and toggle switch.
  - Added Airplane Mode toggle row to the top of the Wi-Fi settings page (`NetworkSection.qml`).

---

## 9. Bluetooth Stack & Accessory Pairing
* **AirPods Pro & Bluetooth Audio Discovery**:
  - Fixed `isNamed(device)` filter in `BluetoothService.qml` which previously checked only `deviceName`. AirPods and modern Bluetooth accessories advertise initially with `name` (Alias) while `deviceName` remains blank until bonded, which previously caused them to be completely hidden from the available devices list.
  - Added smart icon matching in `deviceIcon(device)` recognizing `"airpod"`, `"buds"`, `"headphone"`, `"headset"`, `"earphone"`, and `"audio"` to render the headphone icon `󰋋`.
  - Added an "Other Nearby Signals" section in `BluetoothSection.qml` rendering nearby raw BLE beacons and unadvertised accessories so any signal can be paired immediately.
* **Autonomous Auto-Pairing Agent Daemon**:
  - Created and activated `anidos-bluetooth-agent.service` systemd user service running `bluetooth.py agent`.
  - Implemented full `org.bluez.Agent1` D-Bus interface (handling PIN codes, passkeys, numeric comparison confirmations, and service authorization) eliminating `AuthenticationCanceled` errors during pairing.
* **Discovery Collision & Pairing Synchronization**:
  - Resolved `org.bluez.Error.InProgress` and `org.bluez.Error.ConnectionAttemptFailed` race conditions by introducing a synchronized state transition timer (`pairLaunchTimer`) in `BluetoothService.qml` and `wait_for_discovery_idle()` in `bluetooth.py`.
  - Added an automatic controller flush and retry loop: if a concurrent background process triggers `InProgress`, locks are immediately cleared and pairing retried without throwing unhandled UI errors.
  - Implemented D-Bus `NameOwnerChanged` monitoring in `anidos-bluetooth-agent.service` to auto-re-register the agent whenever BlueZ restarts.
  - Upon successful pairing, automatically registers device trust and initiates audio endpoint connection.
* **Pairing Timeout & Watchdog Hardening**:
  - Eliminated stacked 90-second timeout loops in `bluetooth.py` with a single 7-second hard limit, ensuring pairing operations never hang indefinitely.
  - Implemented an active 9-second `pairingWatchdog` in `BluetoothService.qml` guaranteeing UI buttons automatically unlock and report clear feedback if a device does not respond.
  - Added instant Cancel capability: clicking the button while in the `Pairing…` state immediately aborts the operation and resets the UI.
  - Added `is_apple_le_stale()` to automatically purge stale Apple BLE Continuity cache entries before pairing, forcing clean Classic Bluetooth (BR/EDR) negotiation.
* **Persistent Device Registry & Real Hardware Address Rectification**:
  - Identified and purged a hardcoded dummy/ghost MAC address (`00:C5:85:86:2B:07`) that was previously saved into `bluetooth_devices.json` and default `savedDevices` array, which was causing pairing attempts to target a non-existent radio and throw `org.bluez.Error.ConnectionAttemptFailed` and `org.bluez.Error.InProgress`.
  - Replaced it with the user's verified physical AirPods Pro hardware address (`70:AE:D5:D8:2D:BF`).
  - `BluetoothService.qml` default `savedDevices` is now initialized to an empty array (`[]`) to prevent any synthetic MAC addresses from re-entering the device registry.
  - Cleaned font token references across `AudioSection.qml` (`Theme.iconFont`, `Theme.bodyFont`, `Theme.fontSize`, `Theme.subtext` -> standard `Theme.fontMono`, `Theme.fontFamily`, `Theme.fontSizeSmall`, `Theme.textMuted`), eliminating console warnings during shell reload.
* **Instant, Dedicated Cancel Button & Active Pairing Banner**:
  - Created a top-level **Active Pairing Banner** in `BluetoothSection.qml` that slides in whenever pairing is in progress, showing the target device and an prominent `[ 󰅖 Cancel ]` pill button.
  - Added a dedicated `[ 󰅖 Cancel ]` button directly inside each device row beside `[ Pairing… ]`.
  - Configured `[ Pairing… ]` to also trigger `cancelPairing()` on click, providing double protection against unresponsive connection hangs.
  - Clicking Cancel immediately terminates the background process, stops the watchdog timer, sends `bluetoothctl cancel-pairing`, and instantly resets the UI state.
* **Human-Friendly Error Messaging & Pairing Disclaimer**:
  - Replaced cryptic low-level D-Bus errors (`org.bluez.Error.ConnectionAttemptFailed` and `org.bluez.Error.InProgress`) with contextual, polite, and actionable feedback in `bluetooth.py`.
  - For AirPods / audio accessories, the error banner now clearly explains: `"AirPods case lid must be open to pair. Place both AirPods in the case, open the lid, and hold the button on the back until the light pulses white."`
  - Removed the temporary buds pairing disclaimer card from `BluetoothSection.qml` as requested, keeping Bluetooth settings purely focused on adapter and connection management while routing earbud management into Audio.
* **UI Polish & Warnings Cleanup**:
  - Cleaned up font size and color tokens in `BluetoothSection.qml` (resolving `Theme.fontSize` and `Theme.subtext` warnings in `qs log`).
  - Synced all modifications with `~/impasto/home/`.
* **AirPods / Dual-Mode Audio BR/EDR L2CAP Paging & `ConnectProfile` Fix**:
  - Resolved BlueZ's LE bearer deadlock (`org.bluez.Error.AuthenticationCanceled` after a 20s freeze) when pairing or connecting AirPods Pro and dual-mode audio devices that broadcast non-connectable BLE proximity beacons (`ADV_SCAN_IND`).
  - `bluetooth.py` now stops active LE discovery, clears stale LE-only device objects, pages the device over Classic Bluetooth (`AF_BLUETOOTH`, `BTPROTO_L2CAP`, PSM 1) to force `org.bluez.Bearer.BREDR1` registration before calling `Pair()`, and connects audio profiles explicitly via `Device1.ConnectProfile()` (`0000110b` A2DP Sink and `0000111e` HFP Handsfree).
* **Real Apple AAP Protocol (`0x1001`) & Zero Hardcoded Defaults in BudsLink**:
  - Removed all hardcoded MAC addresses, default device names, and placeholder battery percentages from `budslink.py`, `BudslinkService.qml`, `BluetoothService.qml`, and `AudioSection.qml`.
  - Implemented live Apple AAP L2CAP (`PSM 0x1001`) packet negotiation in `budslink.py` to read real-time Left, Right, and Charging Case battery levels, charging state flags, ANC mode (`Off`, `ANC`, `Transparency`, `Adaptive`), and Conversational Awareness directly from connected AirPods/Beats hardware.
  - Added a clean "No Wireless Earbuds Connected" empty state in `AudioSection.qml` when no wireless audio device is active.
* **Animated Headphone Connection & Lid-Open Popup (`HeadphonePopup.qml`)**:
  - Created `components/HeadphonePopup.qml` and integrated it into `shell.qml`, presenting a smooth spring-animated floating card with a custom 3D headphone illustration, live battery indicator pill with charging bolt, L/R/Case battery breakdown, close button, and action button whenever wireless headphones connect or their case lid opens nearby.

---

## 10. Synchronization & Packaging
* All changes across `~/.config/quickshell/`, `~/.config/hypr/`, and `~/.local/` are fully synchronized with the distribution source tree in `~/impasto/home/`.

---

## 11. Desktop Wallpaper Settings, Custom Image Picker & Portability
* **Desktop Settings Wallpaper Gallery & Controls (`WidgetsSection.qml`)**:
  - Transformed Desktop Settings into a clean multi-tab layout ("Wallpaper" and "Widgets").
  - Added a Current Wallpaper Hero card showing a live preview frame, capitalized title, clean path (`~` substituted for user home), and quick actions ("Pick Image…", "Random", and "Island Appearance").
  - Built a responsive 4-column Wallpaper Gallery Grid featuring live thumbnail previews, video indicator badges (`󰕧`), active selection badges (`󰄬`), and single-click application with the active transition.
  - Added an interactive "Add Image…" / "Import" tile and header buttons triggering the native file chooser dialog.
  - Preserved all existing desktop widget controls (arrange widgets, ground, notes on edges, shadow, opacity, spectrum) under the "Widgets" tab.
* **Dynamic Symlink Resolution & Auto-Import (`theme_manager.py`)**:
  - Implemented `get_wallpapers_destination_dir()` to dynamically follow `~/wallpapers` (resolving through the symlink to `~/.local/share/wallpapers` for any user).
  - Implemented `add_wallpaper_file()` and `pick_and_add_wallpaper()` with Zenity file dialog integration (`--file-selection` with format filters).
  - Selected images are copied to the wallpapers directory (animated formats routed to `animated/` with ffmpeg poster generation), applied instantly with user-chosen transition effects, and trigger dynamic palette regeneration.
* **Persistent "Connect" State Across Reconnects & BlueZ Bond Protection**:
  - Fixed an issue where disconnected AirPods / dual-mode headphones reverted to a "Pair" button and wiped existing Bluetooth pairing keys upon reconnect.
  - Enhanced `BluetoothService.qml` with `isDevicePaired(device)` checking `device.paired`, `device.trusted`, and local cache.
  - Added persistent state storage in `~/.local/state/quickshell/bluetooth_devices.json` so paired devices remain visible with a blue "Connect" button across disconnects and reboots.
  - Updated `bluetooth.py pair` to detect bonded devices and route them through audio profile connections (`ConnectProfile`) rather than calling `Device1.Pair()`.
  - Added WirePlumber 0.5 override `wireplumber.settings = { bluetooth.autoswitch-to-headset-profile = false }` in `~/.config/wireplumber/wireplumber.conf.d/51-bluetooth.conf` to eliminate HFP socket disconnections that severed AirPods connections.
* **Distro Generalization & Universal Portability (Zero Hardcoded Usernames)**:
  - Audited and purged all hardcoded occurrences of `/home/sadman` or `"sadman"` across the entire operating system, scripts, systemd user services, and desktop launchers.
  - Replaced hardcoded paths with `%h` in systemd services, `os.path.expanduser("~")`, `os.environ.get("USER")`, and `getpass.getuser()` in Python daemons, and relative/home-agnostic paths in desktop files, ensuring the distribution builds and runs cleanly for any username.
