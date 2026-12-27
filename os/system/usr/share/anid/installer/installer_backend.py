#!/usr/bin/env python3
# ╭──────────────────────────────────────────────────────────────────────────╮
# │                                                                          │
# │   A N I D O S   I N S T A L L E R   B A C K E N D                        │
# │   hardware probes · partitioning · unpack · configuration                │
# │                                                                          │
# │   Atrium OS                                                              │
# │                                                                          │
# ╰──────────────────────────────────────────────────────────────────────────╯

import glob
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
import traceback

TARGET = "/target"
MIN_ROOT_MIB = 15360        # 15 GiB minimum Atrium OS root partition
DEFAULT_DUALBOOT_MIB = 30720
FS_SHRINK_CUSHION_MIB = 64  # Keep shrunk filesystem 64 MiB smaller than partition boundary
KEEP_OTHER_OS_BYTES = 15 * 1024**3

SUBVOLS = [
    ("@", ""),
    ("@home", "/home"),
    ("@snapshots", "/.snapshots"),
    ("@var_log", "/var/log"),
    ("@var_cache", "/var/cache"),
    ("@anid-models", "/var/lib/anid-models"),
]

DEFAULT_DOCK_PINNED = [
    "brave-origin.desktop",
    "org.gnome.Nautilus.desktop",
    "anidos-assistant.desktop",
    "kitty.desktop",
    "com.shellyorg.shelly.desktop",
    "anidos-notes.desktop",
    "anidos-calculator.desktop",
    "anidos-calendar.desktop",
    "anidos-camera.desktop",
    "anidos-photos.desktop",
    "anidos-clock.desktop",
    "anidos-weather.desktop",
    "anidos-taskmanager.desktop",
    "anidos-appmanager.desktop",
    "anidos-settings.desktop",
]

PRESET_KEYS = {
    "anidos": dict(
        desktopPreset="anidos", globalTheme="dark",
        surfaceStyle="glass", dockGround="glass", desktopGround="glass", terminalGround="glass",
        barLayout="island", barEdge="top", barStyle="island", barHidden=False, waybarEnabled=False,
        islandSummary=True, islandGlanceDock=True, dockEnabled=False,
        dockEdge="bottom", dockAlignment="center", dockMagnify=True, dockOpacity=100,
        hyprbarsEnabled=False, hyprbarsPreset="anidos", hyprbarsHeight=26,
        allAppsFloating=False, animationPreset="expressive", dockPinned=DEFAULT_DOCK_PINNED,
    ),
    "macos": dict(
        desktopPreset="macos", globalTheme="dark",
        surfaceStyle="classic", dockGround="glass", desktopGround="glass", terminalGround="glass",
        barLayout="island", barEdge="top", barStyle="spread", barHidden=False, waybarEnabled=False,
        islandSummary=True, islandGlanceDock=False, dockEnabled=True,
        dockEdge="bottom", dockAlignment="center", dockMagnify=True, dockOpacity=100,
        hyprbarsEnabled=True, hyprbarsPreset="macos", hyprbarsHeight=26,
        allAppsFloating=True, animationPreset="macos", dockPinned=DEFAULT_DOCK_PINNED,
    ),
    "windows": dict(
        desktopPreset="windows", globalTheme="light",
        surfaceStyle="glass", dockGround="glass", desktopGround="glass", terminalGround="glass",
        barLayout="taskbar", barEdge="bottom", barStyle="grouped", barHidden=False, waybarEnabled=False,
        islandSummary=False, islandGlanceDock=False, dockEnabled=False,
        dockEdge="bottom", dockAlignment="left", dockPinned=DEFAULT_DOCK_PINNED,
        hyprbarsEnabled=True, hyprbarsPreset="windows", hyprbarsHeight=26,
        allAppsFloating=True, animationPreset="snappy",
    ),
    "hyprland-classic": dict(
        desktopPreset="hyprland-classic", globalTheme="dark",
        surfaceStyle="glass", dockGround="glass", desktopGround="glass", terminalGround="glass",
        surfaceOpacity=84, windowOpacity=88,
        barLayout="waybar", barEdge="top", barStyle="island", barHidden=True,
        waybarEnabled=True, waybarPreset="omarchy",
        islandSummary=False, islandGlanceDock=False, dockEnabled=False,
        dockEdge="bottom", dockAlignment="center", dockPinned=DEFAULT_DOCK_PINNED,
        hyprbarsEnabled=False, hyprbarsPreset="anidos", hyprbarsHeight=26,
        allAppsFloating=False, animationPreset="snappy",
    ),
    "omarchy": dict(
        desktopPreset="hyprland-classic", globalTheme="dark",
        surfaceStyle="glass", dockGround="glass", desktopGround="glass", terminalGround="glass",
        surfaceOpacity=84, windowOpacity=88,
        barLayout="waybar", barEdge="top", barStyle="island", barHidden=True,
        waybarEnabled=True, waybarPreset="omarchy",
        islandSummary=False, islandGlanceDock=False, dockEnabled=False,
        dockEdge="bottom", dockAlignment="center", dockPinned=DEFAULT_DOCK_PINNED,
        hyprbarsEnabled=False, hyprbarsPreset="anidos", hyprbarsHeight=26,
        allAppsFloating=False, animationPreset="snappy",
    ),
}


def emit(**kw):
    print(json.dumps(kw), flush=True)


def sh(cmd, inp=None, check=True, timeout=None):
    if isinstance(cmd, str):
        cmd = shlex.split(cmd)
    p = subprocess.Popen(
        cmd,
        stdin=subprocess.PIPE if inp is not None else None,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    out_s, err_s = p.communicate(inp, timeout=timeout)
    if check and p.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd)} failed (code {p.returncode}): {err_s.strip() or out_s.strip()}")
    return out_s.strip()


def out(cmd):
    return sh(cmd, check=True)


def _part_path(disk, num):
    return f"{disk}p{num}" if re.search(r"\d$", disk) else f"{disk}{num}"


def find_sfs():
    for p in ("/run/archiso/bootmnt/arch/x86_64/airootfs.sfs",
              "/run/archiso/airootfs.sfs",
              "/arch/x86_64/airootfs.sfs"):
        if os.path.exists(p):
            return p
    m = glob.glob("/run/archiso/**/airootfs.sfs", recursive=True)
    if m:
        return m[0]
    raise RuntimeError("airootfs.sfs not found on live medium")


def _resolve_live_disks():
    """Return block disk names (/dev/<name> basename) backing the live ISO session."""
    live_disks = set()
    sources = []

    try:
        with open("/proc/mounts", "r") as f:
            for line in f:
                fields = line.split()
                if len(fields) >= 2 and any(m in fields[1] for m in ("/run/archiso", "/run/initramfs")):
                    sources.append(fields[0])
    except Exception:
        pass

    for mp in ("/run/archiso/bootmnt", "/run/archiso/copytoram"):
        try:
            tgt = subprocess.run(["findmnt", "-no", "SOURCE", mp], capture_output=True, text=True, timeout=2).stdout.strip()
            if tgt:
                sources.append(tgt)
        except Exception:
            pass

    for src in sources:
        if not src.startswith("/dev/"):
            continue
        real = os.path.realpath(src)
        for cand in (src, real):
            # Walk up parent kname chain via lsblk (handles partitions, nvme, mmcblk, dm/ventoy)
            cur = cand
            for _ in range(4):
                try:
                    info = json.loads(subprocess.run(
                        ["lsblk", "-J", "-no", "NAME,PKNAME,TYPE", cur],
                        capture_output=True, text=True, timeout=2
                    ).stdout)
                    devs = info.get("blockdevices", [])
                    if not devs:
                        break
                    d = devs[0]
                    if d.get("type") == "disk" and d.get("name"):
                        live_disks.add(d["name"])
                        break
                    pk = d.get("pkname")
                    if not pk:
                        if d.get("name"):
                            live_disks.add(re.sub(r"p?\d+$", "", d["name"]))
                        break
                    cur = f"/dev/{pk}"
                except Exception:
                    base = os.path.basename(cand)
                    live_disks.add(re.sub(r"p?\d+$", "", base))
                    break
    return live_disks


def _probe_partition_free_bytes(ppath, pfs, psize, plab="", ppartlab=""):
    """Measure actual available filesystem bytes safely (ro mount -> fs tools -> None)."""
    free_b = 0

    # 1. Already mounted partition
    try:
        with open("/proc/mounts") as mf:
            for mline in mf:
                mp = mline.split()
                if len(mp) >= 2 and os.path.realpath(mp[0]) == os.path.realpath(ppath):
                    st = os.statvfs(mp[1])
                    return st.f_bavail * st.f_frsize
    except Exception:
        pass

    # 2. Safe read-only temporary probe mount
    probe_dir = "/tmp/anid_fs_probe"
    os.makedirs(probe_dir, exist_ok=True)
    m_opts = "ro"
    if "btrfs" in pfs:
        m_opts = "ro,subvolid=5"
    elif "ext" in pfs:
        m_opts = "ro,noload"
    try:
        m_res = subprocess.run(["mount", "-o", m_opts, ppath, probe_dir],
                               capture_output=True, text=True, timeout=4)
        if m_res.returncode == 0:
            try:
                st = os.statvfs(probe_dir)
                free_b = st.f_bavail * st.f_frsize
            finally:
                subprocess.run(["umount", probe_dir], check=False, capture_output=True)
            if free_b > 0:
                return free_b
    except Exception:
        subprocess.run(["umount", probe_dir], check=False, capture_output=True)

    # 3. Filesystem offline minimum size queries
    if "ntfs" in pfs or "msft" in ppartlab or "windows" in plab:
        try:
            nr = subprocess.run(["ntfsresize", "-m", "-f", ppath],
                                capture_output=True, text=True, timeout=6)
            m_sz = re.search(r"Minsize \(in MB\):\s*(\d+)", nr.stdout)
            if m_sz:
                # ntfsresize reports MB; add modest cushion for accuracy
                min_bytes = int(m_sz.group(1)) * 1024 * 1024
                return max(0, psize - min_bytes)
        except Exception:
            pass
    elif pfs in ("ext4", "ext3", "ext2"):
        try:
            r_out = subprocess.run(["resize2fs", "-P", ppath],
                                   capture_output=True, text=True, timeout=6).stdout
            m_bl = re.search(r"Estimated minimum size.*?:\s*(\d+)", r_out)
            if m_bl:
                min_bytes = int(m_bl.group(1)) * 4096
                return max(0, psize - min_bytes)
        except Exception:
            pass

    return 0


def _inspect_disk_layout(dpath, dsize):
    """Parse parted + lsblk layout for GPT, MBR, or unpartitioned disks."""
    ptable = "none"
    free_blocks = []
    parted_rows = {}  # num -> dict
    esp_part = ""
    esp_size_mb = 0
    has_windows = False
    unallocated_bytes = 0

    try:
        p_out = subprocess.run(["parted", "-s", "-m", dpath, "unit", "B", "print", "free"],
                               capture_output=True, text=True, timeout=5).stdout
        lines = [ln.strip() for ln in p_out.strip().splitlines() if ln.strip()]
        if len(lines) >= 2:
            hdr = lines[1].split(":")
            if len(hdr) >= 6:
                pt = hdr[5].strip().lower()
                if pt in ("gpt", "msdos", "bsd", "loop"):
                    ptable = pt
        for l in lines[2:]:
            parts = l.split(":")
            if len(parts) >= 5 and parts[4].rstrip(";").strip().lower() == "free":
                sb = int(parts[3].rstrip("B"))
                start_b = int(parts[1].rstrip("B"))
                end_b = int(parts[2].rstrip("B"))
                if sb >= 524288000:  # >= 500 MiB
                    unallocated_bytes += sb
                    free_blocks.append({
                        "start_mib": start_b // (1024 * 1024),
                        "end_mib": end_b // (1024 * 1024),
                        "size_mb": sb // (1024 * 1024),
                        "size_gb": round(sb / (1024**3), 1),
                    })
            elif len(parts) >= 6 and parts[0].isdigit():
                num = int(parts[0])
                start_b = int(parts[1].rstrip("B"))
                end_b = int(parts[2].rstrip("B"))
                sz_b = int(parts[3].rstrip("B"))
                fs = parts[4].lower()
                pname = parts[5] if len(parts) > 5 else ""
                flags = parts[6].rstrip(";").lower() if len(parts) > 6 else ""
                ppath = _part_path(dpath, num)
                parted_rows[num] = {
                    "num": num,
                    "path": ppath,
                    "start_mib": start_b // (1024 * 1024),
                    "end_mib": end_b // (1024 * 1024),
                    "size_bytes": sz_b,
                    "fs": fs,
                    "name": pname,
                    "flags": flags,
                }
                if "ntfs" in fs or "msft" in flags:
                    has_windows = True
                if "boot" in flags or "esp" in flags:
                    sz_mb = sz_b // (1024 * 1024)
                    if not esp_part or sz_mb > esp_size_mb:
                        esp_part = ppath
                        esp_size_mb = sz_mb
    except Exception:
        pass

    return ptable, free_blocks, parted_rows, esp_part, esp_size_mb, has_windows, unallocated_bytes


# ── probes ──────────────────────────────────────────────────────────────────
def cmd_info():
    ram_mb = 0
    with open("/proc/meminfo") as f:
        for l in f:
            if l.startswith("MemTotal:"):
                ram_mb = int(l.split()[1]) // 1024
                break
    cpu = "Generic CPU"
    with open("/proc/cpuinfo") as f:
        for l in f:
            if "model name" in l:
                cpu = l.split(":", 1)[1].strip()
                break
    gpus = []
    try:
        lspci = out(["lspci"])
        for l in lspci.splitlines():
            if "VGA" in l or "3D" in l:
                gpus.append(re.sub(r"^.*?:\s*", "", l))
    except Exception:
        pass
    uefi = os.path.isdir("/sys/firmware/efi")
    tz = "UTC"
    try:
        tz = out(["timedatectl", "show", "-p", "Timezone", "--value"]) or "UTC"
    except Exception:
        pass
    tzs = []
    for root, _, files in os.walk("/usr/share/zoneinfo"):
        for fn in files:
            p = os.path.relpath(os.path.join(root, fn), "/usr/share/zoneinfo")
            if not p.startswith(("right", "posix")) and not fn.endswith((".tab", ".list")):
                tzs.append(p)
    tzs = sorted(set(tzs)) or ["UTC"]
    tz_data = []
    tz_json_path = os.path.join(os.path.dirname(__file__), "timezones.json")
    if os.path.exists(tz_json_path):
        try:
            with open(tz_json_path) as f:
                tz_data = json.load(f)
        except Exception:
            pass
    online = False
    try:
        online = subprocess.run(["nmcli", "-t", "-f", "CONNECTIVITY", "g"],
                                capture_output=True, text=True, timeout=2).stdout.strip() == "full"
        if not online:
            online = subprocess.run(["ping", "-c", "1", "-W", "1", "1.1.1.1"],
                                    capture_output=True, timeout=2).returncode == 0
    except Exception:
        pass
    print(json.dumps(dict(
        ram_mb=ram_mb,
        cpu=cpu,
        gpu=" / ".join(gpus) or "Generic Display",
        uefi=uefi,
        timezone=tz,
        timezones=tzs,
        timezones_data=tz_data,
        online=online,
    )))


def cmd_wifi_scan():
    try:
        out_raw = subprocess.run(
            ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY,IN-USE", "dev", "wifi", "list"],
            capture_output=True, text=True, timeout=8
        ).stdout
        networks = []
        seen = set()
        for line in out_raw.strip().splitlines():
            parts = line.split(":")
            if len(parts) >= 4:
                ssid = parts[0].strip()
                if not ssid or ssid in seen:
                    continue
                seen.add(ssid)
                signal = int(parts[1]) if parts[1].isdigit() else 50
                security = parts[2].strip()
                in_use = (parts[3].strip() == "*")
                networks.append({
                    "ssid": ssid,
                    "signal": signal,
                    "security": security,
                    "requires_password": bool(security and security != "--"),
                    "connected": in_use
                })
        networks.sort(key=lambda x: (not x["connected"], -x["signal"]))
        print(json.dumps(networks))
    except Exception:
        print(json.dumps([]))


def cmd_wifi_connect(ssid, password=""):
    try:
        args = ["nmcli", "dev", "wifi", "connect", ssid]
        if password:
            args.extend(["password", password])
        r = subprocess.run(args, capture_output=True, text=True, timeout=20)
        if r.returncode == 0:
            print(json.dumps({"success": True, "ssid": ssid}))
        else:
            err = r.stderr.strip() or r.stdout.strip()
            print(json.dumps({"success": False, "error": err}))
    except Exception as e:
        print(json.dumps({"success": False, "error": str(e)}))


def cmd_net_status():
    online = False
    conn_name = ""
    try:
        c = subprocess.run(["nmcli", "-t", "-f", "CONNECTIVITY", "g"],
                           capture_output=True, text=True, timeout=3).stdout.strip()
        online = (c == "full")
        d = subprocess.run(["nmcli", "-t", "-f", "TYPE,STATE,CONNECTION", "dev"],
                           capture_output=True, text=True, timeout=3).stdout
        for line in d.strip().splitlines():
            parts = line.split(":")
            if len(parts) >= 3 and parts[1] == "connected":
                conn_name = parts[2]
                break
    except Exception:
        pass
    print(json.dumps({"online": online, "connection": conn_name}))


def cmd_disks():
    live_disks = _resolve_live_disks()

    try:
        data = json.loads(out(["lsblk", "-J", "-b", "-d", "-o", "NAME,PATH,SIZE,MODEL,TRAN,TYPE,RM,ROTA"]))
    except Exception:
        data = {"blockdevices": []}

    lsblk_disks = {}
    try:
        detailed = json.loads(out(["lsblk", "-J", "-b", "-o", "NAME,PATH,SIZE,FSTYPE,LABEL,PARTLABEL,PARTTYPENAME,TYPE,PKNAME"]))
        for b in detailed.get("blockdevices", []):
            children = b.get("children", [])
            if b.get("name"):
                lsblk_disks[b["name"]] = children
            if b.get("path"):
                lsblk_disks[b["path"]] = children
    except Exception:
        pass

    res = []
    for d in data.get("blockdevices", []):
        if d.get("type") != "disk" or d["name"].startswith(("loop", "zram", "sr", "ram")) or d["name"] in live_disks:
            continue
        kind = (
            "NVMe" if d["name"].startswith("nvme") else
            "USB" if d.get("tran") == "usb" else
            ("HDD" if str(d.get("rota")) in ("1", "True", "true") else "SSD")
        )
        dpath = d["path"]
        dsize = int(d["size"])
        dsize_gb = max(1, dsize // (1024**3))

        ptable, free_blocks, parted_rows, esp_part, esp_size_mb, has_windows, unallocated_bytes = _inspect_disk_layout(dpath, dsize)

        parts_list = lsblk_disks.get(dpath, []) or lsblk_disks.get(d["name"], [])
        has_partitions = bool(parts_list or parted_rows)
        other_os_name = "Windows" if has_windows else "Other OS"
        other_os_used_bytes = 0
        other_os_total_bytes = 0
        shrinkable_bytes = 0
        ui_partitions = []

        # Map combined parted + lsblk metadata for clean partition display
        for idx, p in enumerate(parts_list):
            ppath = p.get("path") or ""
            pfs = str(p.get("fstype") or "").lower()
            plab = str(p.get("label") or "")
            ppartlab = str(p.get("partlabel") or "")
            ptypename = str(p.get("parttypename") or "")
            psize = int(p.get("size") or 0)

            num_m = re.search(r"(\d+)$", ppath)
            pnum = int(num_m.group(1)) if num_m else (idx + 1)
            prow = parted_rows.get(pnum, {})
            flags = prow.get("flags", "")

            if not pfs and prow.get("fs"):
                pfs = prow["fs"]

            plab_l = plab.lower()
            ppart_l = ppartlab.lower()
            is_esp = (
                pfs in ("vfat", "fat32")
                and ("efi" in plab_l or "efi" in ppart_l or "esp" in flags or "boot" in flags or "efi system" in ptypename.lower())
            )
            if is_esp:
                sz_mb = psize // (1024 * 1024)
                if not esp_part or sz_mb > esp_size_mb:
                    esp_part = ppath
                    esp_size_mb = sz_mb

            if "ntfs" in pfs or "windows" in plab_l or "microsoft" in ppart_l or "msft" in ppart_l:
                has_windows = True
                other_os_name = "Windows"
            elif any(x in pfs for x in ("ext4", "ext3", "btrfs", "xfs")) and not has_windows:
                other_os_name = "Linux"

            # OS role label per partition
            role = "Data"
            if is_esp:
                role = "EFI System"
            elif "bitlocker" in pfs or "bitlocker" in flags:
                role = "BitLocker"
            elif "ntfs" in pfs or "windows" in plab_l:
                role = "Windows / NTFS"
            elif "swap" in pfs:
                role = "Swap"
            elif "crypto_luks" in pfs:
                role = "Encrypted LUKS"
            elif pfs in ("btrfs", "ext4", "ext3", "xfs", "f2fs"):
                role = f"Linux ({pfs})"
            elif "extended" in ptypename.lower() or prow.get("fs") == "extended":
                role = "Extended Container"
            elif "reserved" in ptypename.lower() or "msr" in flags:
                role = "Microsoft Reserved"
            elif "recovery" in ptypename.lower() or "diag" in flags:
                role = "Recovery"

            locked = False
            locked_reason = ""
            shrinkable_p = 0
            used_p = psize
            free_p = 0

            if "bitlocker" in pfs or "bitlocker" in flags:
                locked = True
                locked_reason = "BitLocker encrypted"
            elif "crypto_luks" in pfs:
                locked = True
                locked_reason = "LUKS encrypted (cannot auto-shrink)"
            elif role in ("EFI System", "Microsoft Reserved", "Recovery", "Extended Container", "Swap"):
                locked = True
                locked_reason = f"{role} partition"
            elif pfs not in ("ntfs", "btrfs", "ext4", "ext3", "ext2"):
                locked = True
                locked_reason = f"Unsupported shrink FS ({pfs or 'raw'})"
            elif psize >= 20 * 1024**3 and ppath:
                other_os_total_bytes += psize
                free_p = _probe_partition_free_bytes(ppath, pfs, psize, plab_l, ppart_l)
                if free_p > 0:
                    used_p = max(0, psize - free_p)
                    shrinkable_p = max(0, free_p - KEEP_OTHER_OS_BYTES)
                else:
                    # Unknown used size (dirty NTFS hibernation / unmountable): do not fake huge shrinkable headroom
                    shrinkable_p = 0
                    used_p = psize
                    locked_reason = "Dirty/locked FS — inspect in Windows or wipe partition"
                shrinkable_bytes = max(shrinkable_bytes, shrinkable_p)
                other_os_used_bytes += used_p

            ui_partitions.append({
                "num": pnum,
                "path": ppath,
                "fstype": pfs or "raw",
                "label": plab,
                "partlabel": ppartlab or prow.get("name", ""),
                "role": role,
                "is_esp": is_esp,
                "size_bytes": psize,
                "size_gb": round(psize / (1024**3), 1),
                "size_mb": psize // (1024 * 1024),
                "used_gb": round(used_p / (1024**3), 1),
                "free_gb": round(free_p / (1024**3), 1),
                "shrinkable_gb": shrinkable_p // (1024**3),
                "start_mib": prow.get("start_mib", 0),
                "end_mib": prow.get("end_mib", 0),
                "locked": locked,
                "locked_reason": locked_reason,
                "resizable": (not locked) and (shrinkable_p >= 15 * 1024**3),
                "can_root": (role != "EFI System" and role != "Extended Container" and role != "Microsoft Reserved" and (psize >= 15 * 1024**3)),
            })

        largest_free_gap = max((fb["size_mb"] * 1024 * 1024 for fb in free_blocks), default=0)
        total_available_bytes = max(largest_free_gap, shrinkable_bytes)
        if not has_partitions:
            total_available_bytes = max(0, dsize - 2 * 1024**3)

        available_free_gb = max(0, total_available_bytes // (1024**3))
        unallocated_gb = max(0, unallocated_bytes // (1024**3))
        shrinkable_gb = max(0, shrinkable_bytes // (1024**3))
        other_os_used_gb = max(0, other_os_used_bytes // (1024**3))
        other_os_total_gb = max(0, other_os_total_bytes // (1024**3))

        # Best auto shrink target for Dual-Boot slider
        best_shrink_part = ""
        best_shrink = 0
        for up in ui_partitions:
            if up["resizable"] and up["shrinkable_gb"] > best_shrink:
                best_shrink = up["shrinkable_gb"]
                best_shrink_part = up["path"]

        res.append(dict(
            path=dpath,
            name=(d.get("model") or "Disk").strip(),
            size=dsize,
            size_gb=dsize_gb,
            ptable=ptable,
            free_gb=dsize_gb if not has_partitions else available_free_gb,
            available_free_gb=available_free_gb,
            unallocated_gb=unallocated_gb,
            shrinkable_gb=shrinkable_gb,
            other_os_name=other_os_name,
            other_os_used_gb=other_os_used_gb,
            other_os_total_gb=other_os_total_gb,
            has_partitions=has_partitions,
            has_windows=has_windows,
            esp_part=esp_part,
            esp_size_mb=esp_size_mb,
            best_shrink_part=best_shrink_part,
            partitions=ui_partitions,
            free_blocks=free_blocks,
            kind=kind,
        ))

    priority = {"NVMe": 0, "SSD": 1, "HDD": 2, "USB": 3}
    res.sort(key=lambda x: (priority.get(x["kind"], 9), -x["size"]))
    print(json.dumps(res))


# ── install ─────────────────────────────────────────────────────────────────
class Installer:
    def __init__(self, cfg, dry):
        self.c, self.dry = cfg, dry
        self.root_dev = None
        self.efi_dev = None
        self.luks_dev = None
        self.format_efi = True
        self.uefi = os.path.isdir("/sys/firmware/efi")
        self.esp_mount = "/boot"
        self.mapper = None
        self.win_esp_dev = None
        self.win_esp_partuuid = None

    def step(self, pct, name, fn=None):
        emit(progress=pct, step=name)
        if self.dry:
            time.sleep(0.35)
        elif fn:
            fn()

    def part(self, n):
        return _part_path(self.c["disk"], n)

    def _release_disk_holders(self, target_dev):
        """Unmount, swapoff, and close dm-crypt/LVM holders before modifying disk/partitions."""
        sh(["umount", "-R", "/tmp/anid_shrink"], check=False)
        sh(["umount", "-R", "/tmp/anid_fs_probe"], check=False)
        sh(["umount", "-R", TARGET], check=False)
        sh(["cryptsetup", "close", "anidcrypt"], check=False)

        try:
            ls = json.loads(out(["lsblk", "-J", "-o", "PATH,TYPE,MOUNTPOINT,NAME", target_dev]))
            nodes = []
            def walk(item):
                for ch in item.get("children", []):
                    walk(ch)
                nodes.append(item)
            for b in ls.get("blockdevices", []):
                walk(b)

            for node in nodes:
                p = node.get("path")
                mp = node.get("mountpoint")
                ntype = node.get("type")
                if not p:
                    continue
                if ntype == "crypt" and node.get("name"):
                    if mp:
                        sh(["umount", "-l", p], check=False)
                    sh(["cryptsetup", "close", node["name"]], check=False)
                elif ntype == "lvm" and node.get("name"):
                    if mp:
                        sh(["umount", "-l", p], check=False)
                elif mp == "[SWAP]":
                    sh(["swapoff", p], check=False)
                elif mp:
                    sh(["umount", "-R", p], check=False)
                    sh(["umount", "-l", p], check=False)
        except Exception:
            pass

    def _scan_parted_mib(self, d):
        p_out = out(["parted", "-s", "-m", d, "unit", "MiB", "print", "free"])
        lines = [ln.strip() for ln in p_out.strip().splitlines() if ln.strip()]
        ptable = "gpt"
        if len(lines) >= 2:
            hdr = lines[1].split(":")
            if len(hdr) >= 6 and hdr[5].strip().lower() in ("gpt", "msdos", "unknown"):
                ptable = hdr[5].strip().lower()

        free_blocks = []
        esp_candidates = []
        existing_nums = []
        primary_count = 0
        extended_range = None  # (start_m, end_m)
        partitions = []

        for l in lines[2:]:
            p = l.split(":")
            if len(p) >= 5 and p[4].rstrip(";").strip().lower() == "free":
                start_m = int(float(p[1].rstrip("MiB")))
                end_m = int(float(p[2].rstrip("MiB")))
                sz_m = int(float(p[3].rstrip("MiB")))
                if sz_m >= 512:
                    free_blocks.append((sz_m, start_m, end_m))
            elif len(p) >= 6 and p[0].isdigit():
                num = int(p[0])
                existing_nums.append(num)
                if num <= 4:
                    primary_count += 1
                start_m = int(float(p[1].rstrip("MiB")))
                end_m = int(float(p[2].rstrip("MiB")))
                sz_m = int(float(p[3].rstrip("MiB")))
                fs = p[4].lower()
                flags = p[6].rstrip(";").lower() if len(p) > 6 else ""
                if fs == "extended":
                    extended_range = (start_m, end_m)
                row = {
                    "num": num, "path": _part_path(d, num),
                    "start_m": start_m, "end_m": end_m, "sz_m": sz_m,
                    "fs": fs, "flags": flags,
                }
                partitions.append(row)
                if "boot" in flags or "esp" in flags:
                    esp_candidates.append(row)

        return ptable, free_blocks, esp_candidates, existing_nums, primary_count, extended_range, partitions

    def _mkpart_safe(self, d, ptable, fs_type, start_m, end_m, name, existing_before, primary_count, extended_range, set_esp=False):
        """Create partition cleanly on either GPT or MBR/msdos and return newly allocated path."""
        if ptable == "msdos":
            part_kind = "primary"
            if extended_range and start_m >= extended_range[0] and end_m <= extended_range[1]:
                part_kind = "logical"
            elif primary_count >= 4:
                raise RuntimeError(
                    f"MBR (msdos) disk {d} already has 4 primary partitions (the MBR maximum). "
                    "Please switch to 'Erase Entire Disk' (GPT) or remove a primary partition first."
                )
            sh(["parted", "-s", d, "mkpart", part_kind, fs_type, f"{start_m}MiB", f"{end_m}MiB"])
        else:
            sh(["parted", "-s", d, "mkpart", name, fs_type, f"{start_m}MiB", f"{end_m}MiB"])

        sh(["partprobe", d], check=False)
        sh(["udevadm", "settle", "--timeout=4"], check=False)

        _, _, _, after_nums, _, _, _ = self._scan_parted_mib(d)
        created = sorted(set(after_nums) - set(existing_before))
        new_num = created[0] if created else (max(after_nums, default=0))
        if set_esp:
            flag = "boot" if ptable == "msdos" else "esp"
            sh(["parted", "-s", d, "set", str(new_num), flag, "on"], check=False)
        part_dev = _part_path(d, new_num)
        for _ in range(16):
            if os.path.exists(part_dev):
                return part_dev, new_num
            time.sleep(0.25)
        raise RuntimeError(f"Created partition {part_dev} did not appear in /dev.")

    def _detect_windows_esp(self, esp_candidates):
        """Locate existing Windows EFI partition & PARTUUID without modifying it."""
        probe = "/tmp/anid_esp_probe"
        os.makedirs(probe, exist_ok=True)
        for cand in esp_candidates:
            p = cand["path"]
            if not os.path.exists(p):
                continue
            try:
                res = subprocess.run(["mount", "-o", "ro", p, probe], capture_output=True, text=True, timeout=4)
                if res.returncode == 0:
                    try:
                        if os.path.exists(f"{probe}/EFI/Microsoft/Boot/bootmgfw.efi"):
                            self.win_esp_dev = p
                            self.win_esp_partuuid = out(["blkid", "-s", "PARTUUID", "-o", "value", p]).strip()
                            return
                    finally:
                        subprocess.run(["umount", probe], check=False, capture_output=True)
            except Exception:
                subprocess.run(["umount", probe], check=False, capture_output=True)

    def partition(self):
        c = self.c
        mode = c.get("installMode", "clean")
        d = c.get("disk", "")

        if mode == "custom":
            root_p = (c.get("customRootPart") or "").strip()
            efi_p = (c.get("customEfiPart") or "").strip()
            if not root_p or not os.path.exists(root_p):
                raise RuntimeError("Custom partitioning selected, but no valid Atrium OS root partition was chosen.")
            if efi_p and root_p == efi_p:
                raise RuntimeError("Root partition and EFI partition cannot be the same partition.")
            self._release_disk_holders(root_p)
            if efi_p:
                self._release_disk_holders(efi_p)
            root_sz = int(out(["lsblk", "-bdno", "SIZE", root_p]) or 0)
            if root_sz < MIN_ROOT_MIB * 1024 * 1024:
                raise RuntimeError(f"Selected root partition {root_p} is smaller than 15 GiB.")
            self.root_dev = root_p
            if self.uefi:
                if not efi_p or not os.path.exists(efi_p):
                    raise RuntimeError("UEFI mode requires an EFI partition (fat32) when using Custom Partitioning.")
                efi_sz_mb = int(out(["lsblk", "-bdno", "SIZE", efi_p]) or 0) // (1024 * 1024)
                self.efi_dev = efi_p
                self.format_efi = bool(c.get("formatCustomEfi", False))
                bl = c.get("bootloader", "limine").lower()
                if efi_sz_mb < 512 and not self.format_efi:
                    if bl == "grub":
                        self.esp_mount = "/boot/efi"
                    else:
                        raise RuntimeError(
                            f"EFI partition {efi_p} ({efi_sz_mb} MiB) is too small for {bl} kernel images (need >= 512 MiB). "
                            "Select GRUB or choose/create a larger EFI partition."
                        )
                else:
                    self.esp_mount = "/boot"
            emit(log=f"Custom layout validated: root={self.root_dev}, efi={self.efi_dev or 'BIOS'} (mount={self.esp_mount})")
            return

        self._release_disk_holders(d)
        size_gb = int(c.get("sizeGb") or 0)
        bl = c.get("bootloader", "limine").lower()

        if mode == "alongside":
            ptable, free_blocks, esp_candidates, existing_nums, primary_count, ext_range, parts = self._scan_parted_mib(d)
            if ptable not in ("gpt", "msdos"):
                raise RuntimeError(f"Disk {d} has no GPT/MBR partition table to dual-boot alongside. Use 'Erase Entire Disk'.")

            self._detect_windows_esp(esp_candidates)

            large_free = [b for b in free_blocks if b[0] >= MIN_ROOT_MIB]
            needed_mb = max(MIN_ROOT_MIB, int(size_gb * 1024) if size_gb > 0 else DEFAULT_DUALBOOT_MIB)
            has_adequate_block = any(b[0] >= needed_mb + (1536 if self.uefi else 0) for b in large_free)

            if not has_adequate_block:
                emit(log=f"Free block >= {(needed_mb + 1536)//1024} GiB not found. Inspecting partition to shrink...")
                preferred_shrink = (c.get("shrinkPart") or "").strip()

                candidates = []
                for row in parts:
                    num = row["num"]
                    part_dev = row["path"]
                    fs = row["fs"]
                    flags = row["flags"]
                    sz_m = row["sz_m"]
                    if not fs:
                        try:
                            fs = out(["lsblk", "-no", "FSTYPE", part_dev]).lower()
                        except Exception:
                            fs = ""
                    if "boot" in flags or "esp" in flags or "msr" in flags or "recovery" in flags or fs == "extended":
                        continue
                    if preferred_shrink and part_dev != preferred_shrink:
                        continue
                    if sz_m >= 25600:
                        candidates.append((sz_m, num, row["start_m"], row["end_m"], fs, flags, part_dev))

                if not candidates:
                    raise RuntimeError(
                        "No shrinkable partition found on disk for dual-boot. Select another partition or free >= 20 GiB first."
                    )

                candidates.sort(key=lambda x: x[0], reverse=True)
                sz_m, num, start_m, end_m, fs, flags, part_dev = candidates[0]

                if "bitlocker" in fs or "bitlocker" in flags:
                    raise RuntimeError(f"Partition {part_dev} is BitLocker-encrypted. Disable BitLocker in Windows first.")
                if "crypto_luks" in fs:
                    raise RuntimeError(f"Partition {part_dev} is LUKS-encrypted and cannot be shrunk automatically.")
                if fs not in ("ntfs", "btrfs", "ext4", "ext3", "ext2") and "msft" not in flags:
                    raise RuntimeError(f"Filesystem '{fs or 'unknown'}' on {part_dev} cannot be shrunk automatically safely.")

                # Measure actual minimum size so we NEVER truncate live files
                psize_b = sz_m * 1024 * 1024
                free_b = _probe_partition_free_bytes(part_dev, fs, psize_b)
                if free_b <= 0:
                    raise RuntimeError(
                        f"Could not read free space on {part_dev} (Windows Fast Startup / dirty filesystem or hibernation active). "
                        "Disable Fast Startup in Windows or shrink C: in Windows Disk Management first."
                    )
                need_new_esp = self.uefi and not any(ec["sz_m"] >= 512 or bl == "grub" for ec in esp_candidates)
                max_shrink_mib = max(0, (free_b - KEEP_OTHER_OS_BYTES) // (1024 * 1024))
                # If user picked Dual-Boot + specific size or auto, keep within safe FS limit
                shrink_mb = min(needed_mb + (1600 if need_new_esp else 0), max_shrink_mib)
                min_needed_shrink = MIN_ROOT_MIB + (1536 if need_new_esp else 0)
                if shrink_mb < min_needed_shrink:
                    raise RuntimeError(
                        f"Partition {part_dev} only has {free_b // (1024**3)} GiB free ({max_shrink_mib // 1024} GiB safely shrinkable). Need at least {min_needed_shrink // 1024 + 1} GiB."
                    )

                new_part_size_mib = sz_m - shrink_mb
                new_fs_size_mib = new_part_size_mib - FS_SHRINK_CUSHION_MIB
                new_end_mib = start_m + new_part_size_mib
                emit(log=f"Shrinking {part_dev} ({fs}) by {shrink_mb // 1024} GiB -> new size {new_part_size_mib // 1024} GiB...")

                if "ntfs" in fs or "msft" in flags:
                    sh(["ntfsfix", "-b", "-d", part_dev], check=False)
                    # Exact binary byte count eliminates MB vs MiB mismatch
                    target_bytes = int(new_fs_size_mib) * 1024 * 1024
                    sh(["ntfsresize", "-ff", "-P", "-b", "-s", str(target_bytes), part_dev], inp="y\n")
                elif fs == "btrfs":
                    os.makedirs("/tmp/anid_shrink", exist_ok=True)
                    sh(["mount", part_dev, "/tmp/anid_shrink"])
                    try:
                        sh(["btrfs", "filesystem", "resize", f"-{shrink_mb + FS_SHRINK_CUSHION_MIB}M", "/tmp/anid_shrink"])
                    finally:
                        sh(["umount", "/tmp/anid_shrink"], check=False)
                elif fs in ("ext4", "ext3", "ext2"):
                    e2 = subprocess.run(["e2fsck", "-f", "-y", part_dev], capture_output=True, text=True)
                    if e2.returncode >= 4:
                        raise RuntimeError(f"e2fsck failed on {part_dev} (code {e2.returncode}): {e2.stderr.strip() or e2.stdout.strip()}")
                    sh(["resize2fs", part_dev, f"{new_fs_size_mib}M"])

                # Apply partition table shrink strictly after FS shrink succeeded
                p_res = subprocess.run(
                    ["parted", "---pretend-input-tty", d, "resizepart", str(num), f"{new_end_mib}MiB"],
                    input="Yes\nYes\nFix\nIgnore\n", text=True, capture_output=True
                )
                if p_res.returncode != 0:
                    sh(["parted", "-s", d, "resizepart", str(num), f"{new_end_mib}MiB"])

                sh(["partprobe", d], check=False)
                sh(["udevadm", "settle", "--timeout=4"], check=False)

                ptable, free_blocks, esp_candidates, existing_nums, primary_count, ext_range, parts = self._scan_parted_mib(d)
                large_free = [b for b in free_blocks if b[0] >= MIN_ROOT_MIB]

            if not large_free:
                raise RuntimeError(
                    f"No free space block (>= 15 GiB) available on {d} after partitioning. "
                    "Please check disk space or select 'Erase Entire Disk'."
                )

            large_free.sort(reverse=True)
            _, start_m, end_m = large_free[0]

            if self.uefi:
                usable_esp = None
                for ec in sorted(esp_candidates, key=lambda x: x["sz_m"], reverse=True):
                    if ec["sz_m"] >= 512 or bl == "grub":
                        usable_esp = ec
                        break

                if usable_esp:
                    self.efi_dev = usable_esp["path"]
                    self.format_efi = False
                    self.esp_mount = "/boot" if usable_esp["sz_m"] >= 512 else "/boot/efi"
                    emit(log=f"Reusing existing EFI partition {self.efi_dev} ({usable_esp['sz_m']} MiB) at {self.esp_mount}")
                else:
                    # Existing Windows ESP is < 512 MiB and user selected Limine/systemd-boot:
                    # Create a clean 1536 MiB ESP for AnidOS mounted at /boot; Windows ESP stays untouched!
                    efi_end = start_m + 1536
                    if end_m - efi_end < MIN_ROOT_MIB:
                        efi_end = start_m + 1024
                    if end_m - efi_end < MIN_ROOT_MIB:
                        raise RuntimeError("Insufficient space for dedicated 1 GiB /boot EFI partition + 15 GiB Atrium OS root.")
                    self.efi_dev, _ = self._mkpart_safe(
                        d, ptable, "fat32", start_m, efi_end, "ANIDEFI",
                        existing_nums, primary_count, ext_range, set_esp=True
                    )
                    self.format_efi = True
                    self.esp_mount = "/boot"
                    start_m = efi_end
                    ptable, _, _, existing_nums, primary_count, ext_range, _ = self._scan_parted_mib(d)

            if size_gb > 0:
                alloc_mb = min(end_m - start_m, max(MIN_ROOT_MIB, int(size_gb * 1024)))
                alloc_end = min(end_m, start_m + alloc_mb)
            else:
                alloc_end = end_m

            emit(log=f"Creating Atrium OS root partition on {d} ({start_m} MiB -> {alloc_end} MiB)...")
            self.root_dev, _ = self._mkpart_safe(
                d, ptable, "btrfs", start_m, alloc_end, "ANIDROOT",
                existing_nums, primary_count, ext_range, set_esp=False
            )
            emit(log=f"Atrium OS root partition ready at {self.root_dev}")

        else:
            # Clean / dedicated disk mode (GPT)
            sh(["wipefs", "-af", d])
            sh(["parted", "-s", d, "mklabel", "gpt"])
            if self.uefi:
                sh(["parted", "-s", d, "mkpart", "ANIDEFI", "fat32", "1MiB", "2049MiB"])
                sh(["parted", "-s", d, "set", "1", "esp", "on"])
                if size_gb > 0:
                    end_mb = 2049 + max(MIN_ROOT_MIB, int(size_gb * 1024))
                    sh(["parted", "-s", d, "mkpart", "ANIDROOT", "btrfs", "2049MiB", f"{end_mb}MiB"])
                else:
                    sh(["parted", "-s", d, "mkpart", "ANIDROOT", "btrfs", "2049MiB", "100%"])
                self.efi_dev = self.part(1)
                self.format_efi = True
                self.esp_mount = "/boot"
                self.root_dev = self.part(2)
            else:
                sh(["parted", "-s", d, "mkpart", "bios_boot", "1MiB", "3MiB"])
                sh(["parted", "-s", d, "set", "1", "bios_grub", "on"])
                if size_gb > 0:
                    end_mb = 3 + max(MIN_ROOT_MIB, int(size_gb * 1024))
                    sh(["parted", "-s", d, "mkpart", "ANIDROOT", "btrfs", "3MiB", f"{end_mb}MiB"])
                else:
                    sh(["parted", "-s", d, "mkpart", "ANIDROOT", "btrfs", "3MiB", "100%"])
                self.root_dev = self.part(2)

            sh(["partprobe", d], check=False)
            sh(["udevadm", "settle", "--timeout=4"], check=False)
            for _ in range(16):
                if os.path.exists(self.root_dev):
                    break
                time.sleep(0.25)
            if not os.path.exists(self.root_dev):
                raise RuntimeError(f"Created partition {self.root_dev} not found.")

    def format(self):
        root = self.root_dev
        if not root or not os.path.exists(root):
            raise RuntimeError(f"Target root partition {root} does not exist.")
        if self.uefi and self.format_efi and self.efi_dev:
            if not os.path.exists(self.efi_dev):
                raise RuntimeError(f"Target EFI partition {self.efi_dev} does not exist.")
            sh(["mkfs.fat", "-F32", "-n", "ANIDEFI", self.efi_dev])
        if self.c.get("encrypt") and self.c.get("encPass"):
            sh(["cryptsetup", "luksFormat", "--type", "luks2", "--pbkdf", "pbkdf2", "-q", "--key-file=-", root], inp=self.c["encPass"])
            sh(["cryptsetup", "open", "--key-file=-", root, "anidcrypt"], inp=self.c["encPass"])
            self.luks_dev = root
            self.mapper = "anidcrypt"
            root = "/dev/mapper/anidcrypt"
        self.root_dev = root
        sh(["mkfs.btrfs", "-f", "-L", "AtriumOS", root])

    def mount(self):
        os.makedirs(TARGET, exist_ok=True)
        sh(["mount", self.root_dev, TARGET])
        for sv, _ in SUBVOLS:
            sh(["btrfs", "subvolume", "create", f"{TARGET}/{sv}"])
        sh(["umount", TARGET])

        # Adaptive zstd:1 during initial unpack maximizes write speed (vs compress-force on compressed images)
        opts = "rw,noatime,compress=zstd:1,space_cache=v2"
        for sv, mp in SUBVOLS:
            p = TARGET + mp
            os.makedirs(p, exist_ok=True)
            sh(["mount", "-o", f"{opts},subvol={sv}", self.root_dev, p])
        sh(["chattr", "+C", f"{TARGET}/var/lib/anid-models"], check=False)

        if self.uefi and self.efi_dev:
            mp = f"{TARGET}{self.esp_mount}"
            os.makedirs(mp, exist_ok=True)
            sh(["mount", self.efi_dev, mp])

    def unpack(self):
        sfs = find_sfs()
        procs = str(max(2, os.cpu_count() or 4))
        emit(log=f"unpacking {sfs} using {procs} workers")
        p = subprocess.Popen(
            ["unsquashfs", "-f", "-ignore-errors", "-no-exit-code", "-processors", procs,
             "-percentage", "-d", TARGET, "-excludes", sfs, "home/liveuser"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True
        )
        last = -1
        for line in p.stdout:
            m = re.match(r"^\s*(\d+)\s*$", line)
            if m:
                v = int(m.group(1))
                if v != last:
                    last = v
                    emit(progress=15 + int(v * 0.5), step=f"Installing the system · {v}%")
            elif line.strip():
                emit(log=line.strip())
        rc = p.wait()
        if rc not in (0, 2):
            raise RuntimeError(f"unsquashfs failed with exit code {rc}")

    def chroot(self, cmd, **kw):
        return sh(["chroot", TARGET, "/bin/bash", "-c", cmd], **kw)

    def write(self, path, text, mode=None):
        full = TARGET + path
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8") as f:
            f.write(text)
        if mode is not None:
            os.chmod(full, mode)

    def configure(self):
        c = self.c
        for m in ("dev", "proc", "sys", "run"):
            sh(["mount", "--rbind", f"/{m}", f"{TARGET}/{m}"], check=False)

        loc = c.get("locale", "en_US.UTF-8")
        hostname = c["hostname"]
        keymap = c.get("keymap", "us")
        tz = c.get("timezone", "UTC")
        u = c["username"]

        self.write("/etc/hostname", hostname + "\n")
        self.write("/etc/hosts", f"127.0.0.1 localhost\n::1 localhost\n127.0.1.1 {hostname}\n")
        self.write("/etc/locale.conf", f"LANG={loc}\n")
        self.write("/etc/vconsole.conf", f"KEYMAP={keymap}\n")
        self.write("/etc/X11/xorg.conf.d/00-keyboard.conf",
                   f'Section "InputClass"\n    Identifier "keyboard"\n    MatchIsKeyboard "on"\n    Option "XkbLayout" "{keymap}"\nEndSection\n')

        gen_path = f"{TARGET}/etc/locale.gen"
        if os.path.exists(gen_path):
            gen = open(gen_path, encoding="utf-8", errors="ignore").read()
            gen = re.sub(rf"^#\s*({re.escape(loc)}\s)", r"\1", gen, flags=re.M)
            open(gen_path, "w", encoding="utf-8").write(gen)

        # Complete installer self-deletion from target OS
        for f in ("/etc/sddm.conf.d/99-anidos-live.conf", "/etc/sddm.conf.d/10-impasto.conf",
                  "/usr/share/wayland-sessions/anidos-installer.desktop",
                  "/usr/share/applications/anidos-installer.desktop",
                  "/usr/share/anid/applications/anidos-installer.desktop",
                  "/usr/bin/anidos-installer", "/usr/bin/anidos-installer-session",
                  "/usr/bin/anidos-switch-to-desktop", "/etc/anid/hyprland-installer.lua",
                  "/etc/sudoers.d/g_wheel", "/etc/sudoers.d/10-liveuser",
                  "/etc/polkit-1/rules.d/49-nopasswd_global.rules",
                  "/etc/modules-load.d/zfs.conf",
                  "/etc/skel/.config/gtk-3.0/bookmarks",
                  "/etc/systemd/system/getty@tty1.service.d/autologin.conf",
                  "/etc/mkinitcpio.d/linux.preset", "/etc/mkinitcpio.conf.d/archiso.conf"):
            try:
                os.remove(TARGET + f)
            except OSError:
                pass
        for d in ("/usr/share/anid/installer", "/var/cache/hyprpm/liveuser", "/home/liveuser"):
            shutil.rmtree(TARGET + d, ignore_errors=True)
        self.write("/etc/sudoers.d/10-anidos-wheel", "%wheel ALL=(ALL:ALL) ALL\n", 0o440)

        # Carry over live Wi-Fi connections so first boot is already online
        live_nm = "/etc/NetworkManager/system-connections"
        target_nm = TARGET + live_nm
        if os.path.isdir(live_nm):
            os.makedirs(target_nm, exist_ok=True)
            for fn in os.listdir(live_nm):
                if fn.endswith(".nmconnection"):
                    src_f = os.path.join(live_nm, fn)
                    dst_f = os.path.join(target_nm, fn)
                    try:
                        shutil.copy2(src_f, dst_f)
                        os.chmod(dst_f, 0o600)
                    except OSError:
                        pass

        shell = "/bin/zsh" if os.path.exists(TARGET + "/bin/zsh") and os.path.exists(TARGET + "/etc/skel/.zshrc") else "/bin/bash"
        # Check if locale is already precompiled (e.g. en_US.UTF-8 in airootfs) to save ~3-5s on install
        need_localegen = (loc != "en_US.UTF-8")
        if not need_localegen:
            # verify en_US.utf8 already compiled inside locale-archive
            try:
                chk = subprocess.run(["chroot", TARGET, "locale", "-a"], capture_output=True, text=True, timeout=3)
                need_localegen = ("en_US.utf8" not in chk.stdout)
            except Exception:
                need_localegen = True

        loc_cmd = "locale-gen;" if need_localegen else ""
        setup_script = (
            f"{loc_cmd} "
            f"ln -sf /usr/share/zoneinfo/{shlex.quote(tz)} /etc/localtime; timeout 2 hwclock --systohc || true; "
            "rm -f /etc/machine-id; systemd-machine-id-setup || true; "
            "userdel -rf liveuser 2>/dev/null || true; "
            "for g in wheel audio video input storage network lp optical; do groupadd -f \"$g\" 2>/dev/null || true; done; "
            f"useradd -m -G wheel,audio,video,input,storage,network,lp,optical -s {shell} -c {shlex.quote(c.get('fullName') or u)} {shlex.quote(u)}; "
            "mkdir -p /var/lib/anid; "
            "ln -sf /usr/lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service; "
            "systemctl enable anidos-bootintro.service anidos-f6-boot.service anidos-limine-silent.service NetworkManager bluetooth snapper-timeline.timer snapper-cleanup.timer 2>/dev/null || true; "
            "systemctl disable livecd-alsa-unmuter.service pacman-init.service sshd.service systemd-networkd.service wpa_supplicant.service vboxservice.service vmtoolsd.service 2>/dev/null || true; "
            "umount /.snapshots 2>/dev/null || true; rm -rf /.snapshots; "
            "snapper --no-dbus -c root create-config / 2>/dev/null || true; "
            "btrfs subvolume delete /.snapshots 2>/dev/null || true; mkdir -p /.snapshots"
        )
        self.chroot(setup_script, check=False)
        sh(["chroot", TARGET, "chpasswd"], inp=f"{u}:{c['password']}\nroot:{c['password']}\n")

        # Seed preset in user Quickshell state (only chown state dir; useradd -m already chowned /home/u)
        st = f"/home/{u}/.local/state/quickshell"
        os.makedirs(TARGET + st, exist_ok=True)
        preset = c.get("preset", "anidos")
        keys = dict(desktopPreset=preset, dockEdge="bottom", dockAlignment="center", firstBootCompleted=False)
        keys.update(PRESET_KEYS.get(preset, {}))
        self.write(f"{st}/settings.json", json.dumps(keys, indent=2))
        self.write(f"{st}/all_floating", "true\n" if keys.get("allAppsFloating") else "false\n")
        # Remove any stale skel GTK bookmarks or broken wallpaper symlinks so Files sidebar has zero warnings
        for stale in (f"/home/{u}/.config/gtk-3.0/bookmarks", f"/home/{u}/wallpapers-link"):
            try:
                os.remove(TARGET + stale)
            except OSError:
                pass
        self.chroot(f"chown -R {shlex.quote(u)}:{shlex.quote(u)} {shlex.quote(st)}", check=False)

        # Queue trimmed ISO payloads + user-selected optional apps for automatic
        # background download/install on first internet connect.
        opt_apps = c.get("optionalApps") or {}
        deferred = [
            "@waydroid-gapps",
            "wine::/usr/lib/wine/x86_64-unix",
            "papirus-icon-theme::/usr/share/icons/Papirus/64x64",
            "whitesur-icon-theme::/usr/share/icons/WhiteSur/apps",
            "noto-fonts-cjk::/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
            "bibata-cursor-theme-bin::/usr/share/icons/Bibata-Original-Ice",
        ]
        raw_pkgs = c.get("selectedPackages")
        if isinstance(raw_pkgs, list):
            for p in raw_pkgs:
                s = str(p).strip()
                if s and s not in deferred:
                    deferred.append(s)
        else:
            if opt_apps.get("onlyoffice", False):
                deferred.append("onlyoffice-bin")
            if opt_apps.get("vscodium", False):
                deferred.append("vscodium-bin")
        if deferred:
            self.write("/var/lib/atrium/deferred-apps.list", "\n".join(deferred) + "\n")
            self.write("/var/lib/anid/deferred-apps.list", "\n".join(deferred) + "\n")
            self.chroot("systemctl enable anidos-deferred-apps.service 2>/dev/null || true", check=False)

        self.write(f"/var/lib/AccountsService/users/{u}", "[User]\nSession=hyprland\nXSession=hyprland\n")
        self.write("/var/lib/anid/hydration-queue.json", json.dumps(
            dict(bundles=c.get("bundles", {}), ai=c.get("ai", "none"), preset=preset,
                 bootloader=c.get("bootloader", "limine"), desktopEnv=c.get("desktopEnv", "anidos"))))
        self.write("/etc/sddm.conf.d/20-anidos-session.conf",
                   "[General]\nDisplayServer=wayland\nInputMethod=\n\n[Autologin]\n\n[Theme]\nCurrent=anidos\n\n[Users]\nRememberLastUser=true\n")

        de = c.get("desktopEnv", "anidos").lower()
        if de != "anidos":
            de_map = {
                "kde": ("plasma-meta dolphin konsole sddm", "sddm"),
                "gnome": ("gnome gnome-terminal gdm", "gdm"),
                "xfce": ("xfce4 xfce4-goodies lightdm lightdm-gtk-greeter", "lightdm"),
                "cosmic": ("cosmic-session", "sddm"),
            }
            if de in de_map:
                pkgs, dm = de_map[de]
                emit(log=f"Downloading & installing {de.upper()} desktop packages ({pkgs})...")
                try:
                    self.chroot(f"pacman -Sy --noconfirm --needed {pkgs}")
                    if dm:
                        self.chroot(f"systemctl enable {dm}.service", check=False)
                except Exception as e:
                    emit(log=f"Warning: Failed to install {de} desktop: {e}. Falling back to native AnidOS desktop.")

    def _installed_kernels(self):
        mods = f"{TARGET}/usr/lib/modules"
        found = []
        if os.path.isdir(mods):
            for kv in os.listdir(mods):
                base = f"{mods}/{kv}/pkgbase"
                vm = f"{mods}/{kv}/vmlinuz"
                if os.path.exists(base) and os.path.exists(vm):
                    name = open(base).read().strip()
                    found.append((name, vm))
        # Prioritize LTS first for rock-solid first-boot compatibility, then others
        priority = {"linux-cachyos-lts": 0, "linux-lts": 1, "linux-cachyos": 2, "linux": 3}
        found.sort(key=lambda item: (priority.get(item[0], 9), item[0]))
        return found

    def _detect_kernel_name(self):
        for candidate in ("linux-cachyos-lts", "linux-lts", "linux-cachyos", "linux"):
            if os.path.exists(f"{TARGET}/boot/vmlinuz-{candidate}"):
                return candidate
        for p in sorted(glob.glob(f"{TARGET}/boot/vmlinuz-*")):
            return os.path.basename(p).removeprefix("vmlinuz-")
        return "linux-cachyos-lts"

    def initramfs(self):
        # Universal driver inclusion (no autodetect) prevents hardware lockouts on diverse laptops,
        # while multi-threaded zstd --fast=1 keeps build time ~4-8 seconds total!
        use_encrypt = bool(self.c.get("encrypt"))
        hooks = "base udev microcode modconf kms keyboard plymouth keymap consolefont anid-f6 block "
        hooks += "encrypt " if use_encrypt else ""
        hooks += "filesystems fsck"
        for f in ("/etc/mkinitcpio.conf.d/archiso.conf", "/etc/mkinitcpio.d/linux.preset"):
            try:
                os.remove(TARGET + f)
            except OSError:
                pass
        self.write(
            "/etc/mkinitcpio.conf.d/00-anidos.conf",
            f'HOOKS=({hooks})\nCOMPRESSION="zstd"\nCOMPRESSION_OPTIONS=("-T0" "-1")\n'
        )
        os.makedirs(f"{TARGET}/boot", exist_ok=True)
        for ucode in glob.glob("/run/archiso/bootmnt/arch/boot/*-ucode.img"):
            shutil.copy(ucode, f"{TARGET}/boot/{os.path.basename(ucode)}")

        kernels = self._installed_kernels()
        for name, vm in kernels:
            shutil.copy(vm, f"{TARGET}/boot/vmlinuz-{name}")

        # Fast-path (<0.5s): copy prebuilt universal linux-lts initramfs stamped during ISO build
        # whenever kernel version matches and no custom encrypted non-US keymap requires regeneration.
        keymap = self.c.get("keymap", "us")
        prebuilt_dir = f"{TARGET}/usr/lib/anid/prebuilt"
        prebuilt_img = os.path.join(
            prebuilt_dir,
            "initramfs-linux-lts-luks.img" if use_encrypt else "initramfs-linux-lts.img",
        )
        prebuilt_ver_file = os.path.join(prebuilt_dir, "kernel.version")
        mods_dir = f"{TARGET}/usr/lib/modules"
        installed_lts_vers = []
        if os.path.isdir(mods_dir):
            installed_lts_vers = [d for d in os.listdir(mods_dir) if d.endswith("-lts")]
        prebuilt_ver = open(prebuilt_ver_file).read().strip() if os.path.isfile(prebuilt_ver_file) else ""

        if (
            len(kernels) == 1
            and kernels[0][0] == "linux-lts"
            and os.path.isfile(prebuilt_img)
            and prebuilt_ver in installed_lts_vers
            and (not use_encrypt or keymap == "us")
        ):
            shutil.copy2(prebuilt_img, f"{TARGET}/boot/initramfs-linux-lts.img")
            shutil.rmtree(prebuilt_dir, ignore_errors=True)
            emit(log="Using prebuilt universal AnidOS initramfs (instant fast-path).")
            return

        # Build ONLY primary installed kernel preset if >1, OR build presets using explicit /usr/bin/mkinitcpio
        # (never invoke interactive /usr/local/bin/mkinitcpio wrapper!)
        presets = []
        for name, _ in kernels:
            if os.path.exists(f"{TARGET}/etc/mkinitcpio.d/{name}.preset"):
                presets.append(name)
        if not presets:
            self.chroot("/usr/bin/mkinitcpio -P")
        else:
            for p in presets:
                self.chroot(f"/usr/bin/mkinitcpio -p {shlex.quote(p)}")

    def _kernel_cmdline(self):
        extra_flags = "nvme_load=yes"
        silent_flags = "quiet loglevel=0 rd.udev.log_level=0 udev.log_level=0 systemd.show_status=false rd.systemd.show_status=false vt.global_cursor_default=0 splash nowatchdog"
        if self.c.get("encrypt"):
            luks_uuid = out(["blkid", "-s", "UUID", "-o", "value", self.luks_dev]).strip()
            return f"cryptdevice=UUID={luks_uuid}:anidcrypt root=/dev/mapper/anidcrypt rw rootflags=subvol=@ {extra_flags} {silent_flags}"
        root_uuid = out(["blkid", "-s", "UUID", "-o", "value", self.root_dev]).strip()
        return f"root=UUID={root_uuid} rw rootflags=subvol=@ {extra_flags} {silent_flags}"

    def bootloader_limine(self):
        emit(log="Installing Limine bootloader...")
        kname = self._detect_kernel_name()
        kernels = [k for k, _ in self._installed_kernels() if os.path.exists(f"{TARGET}/boot/vmlinuz-{k}")]
        if not kernels:
            kernels = [kname]
        cmdline = self._kernel_cmdline()

        # When ESP is mounted at /boot (standard UEFI), Limine `boot():/` IS /boot
        prefix = "/" if (not self.uefi or self.esp_mount == "/boot") else "/boot/"

        ucode_line = ""
        for uc in ("amd-ucode.img", "intel-ucode.img"):
            if os.path.exists(f"{TARGET}/boot/{uc}"):
                ucode_line = f"    module_path: boot():{prefix}{uc}\n"
                break

        entries = [
            "timeout: 0",
            "quiet: yes",
            "terse: yes",
            "default_entry: 1",
            "hash_mismatch_panic: no",
            "interface_branding: Atrium OS",
            "term_font_size: 16x32",
            "",
        ]
        for idx, k in enumerate(kernels):
            label = "AnidOS" if idx == 0 else f"AnidOS ({k})"
            initrd_main = f"initramfs-{k}.img"
            entries.extend([
                f"/{label}",
                "    protocol: linux",
                f"    path: boot():{prefix}vmlinuz-{k}",
                f"    cmdline: {cmdline}",
            ])
            if ucode_line:
                entries.append(ucode_line.rstrip("\n"))
            entries.append(f"    module_path: boot():{prefix}{initrd_main}")
            entries.append("")

        fb_initrd = f"initramfs-{kname}-fallback.img" if os.path.exists(f"{TARGET}/boot/initramfs-{kname}-fallback.img") else f"initramfs-{kname}.img"
        fb_cmdline = re.sub(
            r"\b(?:quiet|splash|loglevel=\S+|rd\.udev\.log_level=\S+|udev\.log_level=\S+|systemd\.show_status=\S+|rd\.systemd\.show_status=\S+|vt\.global_cursor_default=\S+)\b",
            "",
            cmdline,
        )
        fb_cmdline = re.sub(r"\s+", " ", fb_cmdline).strip() + " nomodeset"
        entries.extend([
            "/Atrium OS (Safe Mode / nomodeset)",
            "    protocol: linux",
            f"    path: boot():{prefix}vmlinuz-{kname}",
            f"    cmdline: {fb_cmdline}",
        ])
        if ucode_line:
            entries.append(ucode_line.rstrip("\n"))
        entries.append(f"    module_path: boot():{prefix}{fb_initrd}")
        entries.append("")

        # Windows chainload: either on shared ESP (boot():) OR separate Windows ESP (guid(<partuuid>):)
        if os.path.exists(f"{TARGET}{self.esp_mount}/EFI/Microsoft/Boot/bootmgfw.efi"):
            entries.extend([
                "/Windows Boot Manager",
                "    protocol: efi",
                "    path: boot():/EFI/Microsoft/Boot/bootmgfw.efi",
                "",
            ])
        elif self.win_esp_partuuid:
            entries.extend([
                "/Windows Boot Manager",
                "    protocol: efi",
                f"    path: guid({self.win_esp_partuuid}):/EFI/Microsoft/Boot/bootmgfw.efi",
                "",
            ])

        cfg_content = "\n".join(entries)
        self.write("/etc/default/limine",
                   f'ESP_PATH="{self.esp_mount if self.uefi else "/boot"}"\n'
                   f'ENABLE_ENROLL_LIMINE_CONFIG=no\n'
                   f'KERNEL_CMDLINE[default]+="{cmdline}"\n'
                   'BOOT_ORDER="*, *lts, *fallback, Snapshots"\n')

        if self.uefi:
            self.write(f"{self.esp_mount}/limine.conf", cfg_content)
            os.makedirs(f"{TARGET}{self.esp_mount}/EFI/limine", exist_ok=True)
            os.makedirs(f"{TARGET}{self.esp_mount}/EFI/BOOT", exist_ok=True)
            src_efi = "/usr/share/limine/BOOTX64.EFI"
            if not os.path.exists(src_efi):
                src_efi = f"{TARGET}/usr/share/limine/BOOTX64.EFI"
            if os.path.exists(src_efi):
                shutil.copy(src_efi, f"{TARGET}{self.esp_mount}/EFI/limine/BOOTX64.EFI")
                if not os.path.exists(f"{TARGET}{self.esp_mount}/EFI/BOOT/BOOTX64.EFI"):
                    shutil.copy(src_efi, f"{TARGET}{self.esp_mount}/EFI/BOOT/BOOTX64.EFI")
            try:
                esp_disk = out(["lsblk", "-no", "PKNAME", self.efi_dev]).strip()
                esp_disk_dev = f"/dev/{esp_disk}" if esp_disk else self.c["disk"]
                m = re.search(r"(\d+)$", self.efi_dev or "")
                esp_num = m.group(1) if m else "1"
                sh(["efibootmgr", "-c", "-d", esp_disk_dev, "-p", str(esp_num), "-L", "Atrium OS (Limine)", "-l", "\\EFI\\limine\\BOOTX64.EFI"], check=False)
            except Exception as e:
                emit(log=f"efibootmgr registration note: {e}")
        else:
            self.write("/boot/limine.conf", cfg_content)
            d = self.c["disk"]
            sh(["limine", "bios-install", d], check=False)
            src_sys = "/usr/share/limine/limine-bios.sys"
            if not os.path.exists(src_sys):
                src_sys = f"{TARGET}/usr/share/limine/limine-bios.sys"
            if os.path.exists(src_sys):
                os.makedirs(f"{TARGET}/boot/limine", exist_ok=True)
                shutil.copy(src_sys, f"{TARGET}/boot/limine/limine-bios.sys")

        self.chroot("systemctl enable limine-snapper-sync.service 2>/dev/null || true", check=False)

    def bootloader_systemd_boot(self):
        emit(log="Installing systemd-boot...")
        if not self.uefi:
            emit(log="systemd-boot requires UEFI. Installing Limine instead.")
            return self.bootloader_limine()
        self.chroot(f"bootctl install --esp-path={shlex.quote(self.esp_mount)}", check=False)
        kname = self._detect_kernel_name()
        cmdline = self._kernel_cmdline()
        uc_line = ""
        for uc in ("amd-ucode.img", "intel-ucode.img"):
            if os.path.exists(f"{TARGET}{self.esp_mount}/{uc}"):
                uc_line = f"initrd /{uc}\n"
                break
        entry = f"title Atrium OS\nlinux /vmlinuz-{kname}\n{uc_line}initrd /initramfs-{kname}.img\noptions {cmdline}\n"
        os.makedirs(f"{TARGET}{self.esp_mount}/loader/entries", exist_ok=True)
        self.write(f"{self.esp_mount}/loader/entries/anidos.conf", entry)
        self.write(f"{self.esp_mount}/loader/loader.conf", "default anidos.conf\ntimeout 0\nconsole-mode max\n")

    def bootloader_grub(self):
        emit(log="Installing GRUB bootloader...")
        extra_flags = "nvme_load=yes"
        cmd = f"rootflags=subvol=@ {extra_flags} quiet loglevel=0 rd.udev.log_level=0 udev.log_level=0 systemd.show_status=false rd.systemd.show_status=false vt.global_cursor_default=0 splash nowatchdog"
        if self.c.get("encrypt"):
            uuid = out(["blkid", "-s", "UUID", "-o", "value", self.luks_dev]).strip()
            cmd += f" cryptdevice=UUID={uuid}:anidcrypt root=/dev/mapper/anidcrypt"
        g_path = f"{TARGET}/etc/default/grub"
        g = open(g_path, encoding="utf-8").read()
        g = re.sub(r'^GRUB_CMDLINE_LINUX_DEFAULT=.*$', f'GRUB_CMDLINE_LINUX_DEFAULT="{cmd}"', g, flags=re.M)
        g = re.sub(r'^GRUB_DISTRIBUTOR=.*$', 'GRUB_DISTRIBUTOR="Atrium OS"', g, flags=re.M)
        if self.c.get("encrypt") and "GRUB_ENABLE_CRYPTODISK=y" not in g:
            g += "\nGRUB_ENABLE_CRYPTODISK=y\n"
        if "GRUB_DISABLE_OS_PROBER=false" not in g:
            g += "\nGRUB_DISABLE_OS_PROBER=false\n"
        open(g_path, "w", encoding="utf-8").write(g)

        if self.uefi:
            esp = shlex.quote(self.esp_mount)
            self.chroot(f"grub-install --target=x86_64-efi --efi-directory={esp} --bootloader-id=AtriumOS --recheck", check=False)
            self.chroot(f"grub-install --target=x86_64-efi --efi-directory={esp} --removable --recheck")
        else:
            self.chroot(f"grub-install --target=i386-pc --recheck {shlex.quote(self.c['disk'])}")
        self.chroot("grub-mkconfig -o /boot/grub/grub.cfg")

    def bootloader(self):
        bl = self.c.get("bootloader", "limine").lower()
        if bl == "grub":
            self.bootloader_grub()
        elif bl == "systemd-boot":
            self.bootloader_systemd_boot()
        else:
            self.bootloader_limine()

    def fstab(self):
        lines = ["# Atrium OS · generated by the installer"]
        uuid = out(["blkid", "-s", "UUID", "-o", "value", self.root_dev]).strip()
        for sv, mp in SUBVOLS:
            o = "rw,noatime,compress=zstd:1,space_cache=v2,subvol=" + sv
            lines.append(f"UUID={uuid} {mp} btrfs {o} 0 0")
        if self.uefi and self.efi_dev:
            eu = out(["blkid", "-s", "UUID", "-o", "value", self.efi_dev]).strip()
            lines.append(f"UUID={eu} {self.esp_mount} vfat rw,noatime,umask=0077 0 2")
        lines.append("tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0")
        self.write("/etc/fstab", "\n".join(lines) + "\n")

    def cleanup(self):
        sh(["sync"], check=False)
        sh(["umount", "-R", TARGET], check=False)
        if self.mapper or self.c.get("encrypt"):
            sh(["cryptsetup", "close", "anidcrypt"], check=False)

    def run(self):
        t0 = time.monotonic()
        c = self.c
        mode = c.get("installMode", "clean")
        if not self.dry and mode != "custom" and not c.get("disk", "").startswith("/dev/"):
            raise RuntimeError("no target disk selected")
        self.step(2, "Preparing the disk", None if self.dry else self.partition)
        self.step(8, "Formatting · Btrfs" + (" · LUKS2" if c.get("encrypt") else ""), None if self.dry else self.format)
        self.step(12, "Creating subvolumes", None if self.dry else self.mount)
        if self.dry:
            for p in range(15, 66, 10):
                emit(progress=p, step=f"Installing the system · {int((p-15)*2)}%")
                time.sleep(0.18)
        else:
            emit(progress=15, step="Installing the system · 0%")
            self.unpack()
        self.step(68, "Configuring your account", None if self.dry else lambda: (self.fstab(), self.configure()))
        self.step(78, "Building the boot image", None if self.dry else self.initramfs)
        self.step(90, "Installing the bootloader", None if self.dry else self.bootloader)
        self.step(97, "Finishing up", None if self.dry else self.cleanup)
        elapsed = round(time.monotonic() - t0, 1)
        emit(progress=100, step="Done", elapsed_sec=elapsed, log=f"Installation completed cleanly in {elapsed}s.")
        emit(done=True, elapsed_sec=elapsed)


def cmd_install(path, dry):
    try:
        with open(path, "r", encoding="utf-8") as f:
            content = f.read().strip()
            if not content:
                raise ValueError("configuration file is empty")
            cfg = json.loads(content)
    except Exception as e:
        emit(error=f"Invalid installer configuration: {e}")
        sys.exit(1)

    inst = Installer(cfg, dry)
    try:
        inst.run()
    except Exception as e:
        tb = traceback.format_exc()
        emit(error=str(e), log=f"CRITICAL ERROR: {e}\n{tb}")
        if not dry:
            try:
                inst.cleanup()
            except Exception:
                pass
        sys.exit(1)


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        sys.exit("usage: installer_backend.py info|disks|wifi-scan|wifi-connect|net-status|install CONFIG [--dry-run]")
    if a[0] == "info":
        cmd_info()
    elif a[0] == "disks":
        cmd_disks()
    elif a[0] == "wifi-scan":
        cmd_wifi_scan()
    elif a[0] == "wifi-connect":
        cmd_wifi_connect(a[1], a[2] if len(a) > 2 else "")
    elif a[0] == "net-status":
        cmd_net_status()
    elif a[0] == "install":
        cmd_install(a[1], "--dry-run" in a)
