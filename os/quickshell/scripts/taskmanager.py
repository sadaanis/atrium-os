#!/usr/bin/env python3
"""AnidOS Windows-Style Task Manager backend (/proc, /sys, autostart, systemd)."""

import argparse
import configparser
import glob
import json
import os
import pwd
import shutil
import signal
import subprocess
import sys
import time

CLK_TCK = os.sysconf("SC_CLK_TCK")
PAGE_SIZE = os.sysconf("SC_PAGE_SIZE")


def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def uid_map():
    out = {}
    for line in read_text("/etc/passwd").splitlines():
        parts = line.split(":")
        if len(parts) >= 3 and parts[2].isdigit():
            out[int(parts[2])] = parts[0]
    return out


def cpu_info_static():
    model = ""
    cores = 0
    freqs = []
    for line in read_text("/proc/cpuinfo").splitlines():
        if line.startswith("model name") and not model:
            model = line.partition(":")[2].strip()
        elif line.startswith("processor"):
            cores += 1
        elif line.startswith("cpu MHz"):
            try:
                freqs.append(float(line.partition(":")[2].strip()))
            except ValueError:
                pass
    avg_ghz = round((sum(freqs) / len(freqs)) / 1000.0, 2) if freqs else 0.0
    return {"model": model, "logicalCores": cores, "freqGhz": avg_ghz}


def gpu_info():
    # Try NVIDIA first, then AMD/Intel DRM sysfs
    if shutil.which("nvidia-smi"):
        try:
            res = subprocess.run(
                [
                    "nvidia-smi",
                    "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu",
                    "--format=csv,noheader,nounits",
                ],
                capture_output=True, text=True, timeout=2,
            )
            if res.returncode == 0 and res.stdout.strip():
                parts = [p.strip() for p in res.stdout.strip().splitlines()[0].split(",")]
                if len(parts) >= 5:
                    return {
                        "available": True,
                        "name": parts[0],
                        "util": float(parts[1]),
                        "vramUsedMb": float(parts[2]),
                        "vramTotalMb": float(parts[3]),
                        "temp": float(parts[4]),
                    }
        except (OSError, subprocess.SubprocessError, ValueError):
            pass

    for card in sorted(glob.glob("/sys/class/drm/card[0-9]")):
        dev = os.path.join(card, "device")
        vendor = read_text(os.path.join(dev, "vendor")).strip()
        busy = read_text(os.path.join(dev, "gpu_busy_percent")).strip()
        vram_used = read_text(os.path.join(dev, "mem_info_vram_used")).strip()
        vram_tot = read_text(os.path.join(dev, "mem_info_vram_total")).strip()
        gt_cur = read_text(os.path.join(card, "gt_cur_freq_mhz")).strip()
        gt_max = read_text(os.path.join(card, "gt_max_freq_mhz")).strip()
        if not vendor:
            continue
        name = "Intel Graphics" if vendor == "0x8086" else (
            "AMD Radeon Graphics" if vendor == "0x1002" else f"GPU ({vendor})"
        )
        util = float(busy) if busy.isdigit() else (
            round(int(gt_cur) / int(gt_max) * 100.0, 1)
            if gt_cur.isdigit() and gt_max.isdigit() and int(gt_max) > 0 else 0.0
        )
        return {
            "available": True,
            "name": name,
            "util": util,
            "vramUsedMb": round(int(vram_used) / (1024 ** 2), 0) if vram_used.isdigit() else 0,
            "vramTotalMb": round(int(vram_tot) / (1024 ** 2), 0) if vram_tot.isdigit() else 0,
            "temp": 0,
        }
    return {"available": False, "name": "", "util": 0, "vramUsedMb": 0, "vramTotalMb": 0, "temp": 0}


def mem_detail():
    kv = {}
    for line in read_text("/proc/meminfo").splitlines():
        k, _, rest = line.partition(":")
        vals = rest.split()
        if vals and vals[0].isdigit():
            kv[k] = int(vals[0]) * 1024
    tot = kv.get("MemTotal", 0)
    avail = kv.get("MemAvailable", 0)
    return {
        "total": tot,
        "used": max(0, tot - avail),
        "available": avail,
        "cached": kv.get("Cached", 0) + kv.get("SReclaimable", 0),
        "buffers": kv.get("Buffers", 0),
        "swapTotal": kv.get("SwapTotal", 0),
        "swapUsed": max(0, kv.get("SwapTotal", 0) - kv.get("SwapFree", 0)),
    }


def total_cpu_jiffies():
    line = read_text("/proc/stat").splitlines()[0]
    vals = [int(x) for x in line.split()[1:]]
    return sum(vals)


def read_disk_counters():
    out = {}
    for line in read_text("/proc/diskstats").splitlines():
        parts = line.split()
        if len(parts) < 14:
            continue
        dev = parts[2]
        if dev.startswith(("loop", "ram", "zram")) or (
            dev[-1].isdigit() and not dev.startswith("nvme") and not dev.startswith("mmcblk")
        ):
            continue
        if dev.startswith("nvme") and "p" in dev.split("n", 1)[-1]:
            continue
        out[dev] = (int(parts[5]) * 512, int(parts[9]) * 512, int(parts[12]))
    return out


def read_net_counters():
    out = {}
    for line in read_text("/proc/net/dev").splitlines()[2:]:
        iface, _, rest = line.partition(":")
        iface = iface.strip()
        if iface == "lo":
            continue
        fields = rest.split()
        if len(fields) >= 9:
            out[iface] = (int(fields[0]), int(fields[8]))
    return out


STATE_LABELS = {
    "R": "Running",
    "S": "Sleeping",
    "D": "Disk Sleep",
    "Z": "Zombie",
    "T": "Stopped",
    "t": "Tracing",
    "I": "Idle",
}

PRETTY_APPS = {
    "qs": "Quickshell Desktop",
    "quickshell": "Quickshell Desktop",
    "hyprland": "Hyprland Compositor",
    "antigravity": "Antigravity IDE",
    "floorp": "Ablaze Floorp Browser",
    "firefox": "Firefox Browser",
    "brave": "Brave Browser",
    "chromium": "Chromium Browser",
    "chrome": "Google Chrome",
    "nautilus": "Files (Nautilus)",
    "org.gnome.nautilus": "Files (Nautilus)",
    "kitty": "Kitty Terminal",
    "shelly": "Shelly AUR Helper",
    "desktopeditors": "ONLYOFFICE Editors",
    "pipewire": "PipeWire Audio",
    "wireplumber": "WirePlumber Session",
    "xdg-desktop-portal-hyprland": "Hyprland Desktop Portal",
    "systemd": "systemd Service Manager",
}


def describe_process(pid, comm, raw_args, ppid):
    cmdline = " ".join(raw_args).strip()
    exe = ""
    try:
        exe = os.readlink(f"/proc/{pid}/exe")
    except OSError:
        exe = ""

    if not raw_args:
        if ppid in (0, 2):
            return f"Kernel · {comm}", f"Linux kernel thread ({comm})", comm, exe, True
        return comm, comm, comm, exe, False

    bin_name = os.path.basename(raw_args[0])
    if len(bin_name) < 2 or bin_name.startswith("-"):
        bin_name = comm
    low = bin_name.lower()

    # Friendly script / runtime annotation
    if low in ("python3", "python", "python3.12", "python3.13", "node", "bash", "sh", "zsh", "fish"):
        script = ""
        for a in raw_args[1:]:
            if not a.startswith("-"):
                script = os.path.basename(a)
                break
        if script:
            return f"{bin_name} ({script})", f"{bin_name} running {script}", cmdline, exe, False

    if low in ("qs", "quickshell"):
        return "Quickshell Desktop", "AnidOS Desktop Shell & Island", cmdline, exe, False

    base_label = PRETTY_APPS.get(low)
    if base_label:
        role = ""
        for a in raw_args[1:]:
            if a.startswith("--type="):
                t = a.split("=", 1)[1]
                role = {
                    "renderer": "Web / Tab Renderer",
                    "gpu-process": "GPU Compositor",
                    "utility": "Utility Helper",
                    "zygote": "Process Zygote",
                    "plugin": "Plugin Host",
                }.get(t, t.replace("-", " ").title())
                break
            if a == "-contentproc":
                role = "Web Content"
                break
            if "extensionHost" in a:
                role = "Extension Host"
                break
            if "language_server" in a:
                role = "Language Server"
                break
        if role:
            return f"{base_label} · {role}", cmdline, cmdline, exe, False
        return base_label, (exe or cmdline), cmdline, exe, False

    return bin_name, (exe or cmdline), cmdline, exe, False


def scan_processes():
    users = uid_map()
    procs = {}
    total_threads = 0
    for entry in os.scandir("/proc"):
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        stat = read_text(f"/proc/{pid}/stat")
        if not stat:
            continue
        rparen = stat.rfind(")")
        lparen = stat.find("(")
        if lparen < 0 or rparen < 0:
            continue
        name = stat[lparen + 1:rparen]
        fields = stat[rparen + 2:].split()
        if len(fields) < 22:
            continue
        state = fields[0]
        ppid = int(fields[1])
        utime = int(fields[11])
        stime = int(fields[12])
        nice = int(fields[16])
        threads = int(fields[17])
        vms_bytes = int(fields[20])
        rss_pages = int(fields[21])
        total_threads += threads

        uid = -1
        try:
            uid = os.stat(f"/proc/{pid}").st_uid
        except OSError:
            pass
        raw_bytes = b""
        try:
            with open(f"/proc/{pid}/cmdline", "rb") as cf:
                raw_bytes = cf.read()
        except OSError:
            pass
        raw_args = [a.decode("utf-8", errors="replace") for a in raw_bytes.split(b"\x00") if a]
        display_name, detail_sub, cmdline, exe, is_kernel = describe_process(pid, name, raw_args, ppid)

        fd_count = 0
        try:
            fd_count = len(os.listdir(f"/proc/{pid}/fd"))
        except OSError:
            pass

        procs[pid] = {
            "pid": pid,
            "ppid": ppid,
            "user": users.get(uid, str(uid)),
            "name": display_name,
            "comm": name,
            "detail": detail_sub[:180],
            "exe": exe,
            "cmdline": (cmdline or name)[:400],
            "state": state,
            "stateLabel": STATE_LABELS.get(state, state),
            "cpuTicks": utime + stime,
            "cpuTimeSec": round((utime + stime) / max(1, CLK_TCK), 1),
            "memBytes": rss_pages * PAGE_SIZE,
            "vmsBytes": vms_bytes,
            "threads": threads,
            "fdCount": fd_count,
            "nice": nice,
            "isKernel": is_kernel,
        }
    return procs, total_threads


def collect_sample(prev=None):
    now = time.monotonic()
    tot_jiffies = total_cpu_jiffies()
    procs, tot_threads = scan_processes()
    disks_c = read_disk_counters()
    nets_c = read_net_counters()
    mem = mem_detail()
    cpu_stat = cpu_info_static()
    num_cpus = max(1, cpu_stat["logicalCores"])

    proc_rows = []
    disk_rows = []
    net_rows = []

    if prev is not None:
        dt = max(0.05, now - prev["t"])
        dj = max(1, tot_jiffies - prev["jiffies"])
        prev_procs = prev["procs"]
        for pid, p in procs.items():
            pp = prev_procs.get(pid)
            cpu_pct = 0.0
            if pp is not None:
                dticks = max(0, p["cpuTicks"] - pp["cpuTicks"])
                cpu_pct = round((dticks / dj) * num_cpus * 100.0, 1)
            mem_pct = round(p["memBytes"] / mem["total"] * 100.0, 1) if mem["total"] > 0 else 0.0
            proc_rows.append({
                "pid": pid,
                "ppid": p["ppid"],
                "user": p["user"],
                "name": p["name"],
                "comm": p["comm"],
                "detail": p["detail"],
                "exe": p["exe"],
                "cmdline": p["cmdline"],
                "state": p["state"],
                "stateLabel": p["stateLabel"],
                "cpu": min(cpu_pct, num_cpus * 100.0),
                "cpuTimeSec": p["cpuTimeSec"],
                "memBytes": p["memBytes"],
                "vmsBytes": p["vmsBytes"],
                "memPct": mem_pct,
                "threads": p["threads"],
                "fdCount": p["fdCount"],
                "nice": p["nice"],
            })

        for dev, (r, w, io_ms) in sorted(disks_c.items()):
            pr, pw, pio = prev["disks"].get(dev, (r, w, io_ms))
            model = read_text(f"/sys/block/{dev}/device/model").strip()
            disk_rows.append({
                "device": dev,
                "model": model or ("NVMe SSD" if dev.startswith("nvme") else "Block Disk"),
                "readBps": max(0, int((r - pr) / dt)),
                "writeBps": max(0, int((w - pw) / dt)),
                "activePct": min(100.0, round(max(0, io_ms - pio) / (dt * 1000.0) * 100.0, 1)),
            })

        for iface, (rx, tx) in sorted(nets_c.items()):
            prx, ptx = prev["nets"].get(iface, (rx, tx))
            oper = read_text(f"/sys/class/net/{iface}/operstate").strip()
            speed = read_text(f"/sys/class/net/{iface}/speed").strip()
            net_rows.append({
                "iface": iface,
                "state": oper or "unknown",
                "speedMbps": int(speed) if speed.isdigit() and int(speed) > 0 else 0,
                "rxBps": max(0, int((rx - prx) / dt)),
                "txBps": max(0, int((tx - ptx) / dt)),
                "rxTotal": rx,
                "txTotal": tx,
            })

    state = {"t": now, "jiffies": tot_jiffies, "procs": procs, "disks": disks_c, "nets": nets_c}
    payload = {
        "cpuInfo": cpu_stat,
        "memory": mem,
        "gpu": gpu_info(),
        "processCount": len(procs),
        "threadCount": tot_threads,
        "processes": sorted(proc_rows, key=lambda x: (-x["cpu"], -x["memBytes"]))[:250],
        "diskIo": disk_rows,
        "netIo": net_rows,
    }
    return state, payload


def list_startup_apps():
    user_dir = os.path.expanduser("~/.config/autostart")
    sys_dir = "/etc/xdg/autostart"
    entries = {}
    for folder, is_user in ((sys_dir, False), (user_dir, True)):
        if not os.path.isdir(folder):
            continue
        for fname in sorted(os.listdir(folder)):
            if not fname.endswith(".desktop"):
                continue
            path = os.path.join(folder, fname)
            cp = configparser.ConfigParser(interpolation=None)
            try:
                cp.read(path, encoding="utf-8")
                de = cp["Desktop Entry"]
            except Exception:
                continue
            name = de.get("Name", "").strip() or fname
            exe = de.get("Exec", "").strip()
            hidden = de.getboolean("Hidden", fallback=False)
            nodisp = de.getboolean("NoDisplay", fallback=False)
            prev = entries.get(fname, {})
            entries[fname] = {
                "id": fname,
                "name": name if name != fname else prev.get("name", fname),
                "exec": exe or prev.get("exec", ""),
                "comment": de.get("Comment", "").strip() or prev.get("comment", ""),
                "enabled": not hidden,
                "scope": "user" if is_user else "system",
                "hiddenSystemOnly": nodisp and not is_user and not prev,
            }
    return sorted(entries.values(), key=lambda x: x["name"].lower())


def toggle_startup(desktop_id, enable):
    user_dir = os.path.expanduser("~/.config/autostart")
    os.makedirs(user_dir, exist_ok=True)
    user_path = os.path.join(user_dir, desktop_id)
    sys_path = os.path.join("/etc/xdg/autostart", desktop_id)

    src = user_path if os.path.exists(user_path) else (sys_path if os.path.exists(sys_path) else None)
    cp = configparser.ConfigParser(interpolation=None)
    cp.optionxform = str
    if src:
        cp.read(src, encoding="utf-8")
    if "Desktop Entry" not in cp:
        cp["Desktop Entry"] = {"Type": "Application", "Name": desktop_id}
    cp["Desktop Entry"]["Hidden"] = "false" if enable else "true"
    with open(user_path, "w", encoding="utf-8") as f:
        cp.write(f, space_around_delimiters=False)
    return {"ok": True}


def list_services():
    out = {"user": [], "system": []}
    for scope, flag in (("user", "--user"), ("system", "--system")):
        try:
            res = subprocess.run(
                ["systemctl", flag, "list-units", "--type=service", "--all", "--output=json", "--no-pager"],
                capture_output=True, text=True, timeout=5,
            )
            if res.returncode == 0 and res.stdout.strip():
                rows = json.loads(res.stdout)
                out[scope] = [
                    {
                        "unit": r.get("unit", ""),
                        "load": r.get("load", ""),
                        "active": r.get("active", ""),
                        "sub": r.get("sub", ""),
                        "description": r.get("description", ""),
                        "scope": scope,
                    }
                    for r in rows if r.get("unit")
                ]
        except Exception:
            pass
    return out


def kill_tree(root_pid, sig):
    procs, _ = scan_processes()
    children = {}
    for pid, p in procs.items():
        children.setdefault(p["ppid"], []).append(pid)

    victims = []
    stack = [root_pid]
    while stack:
        cur = stack.pop()
        victims.append(cur)
        stack.extend(children.get(cur, []))
    for pid in reversed(victims):
        try:
            os.kill(pid, sig)
        except OSError:
            pass


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_watch = sub.add_parser("watch")
    p_watch.add_argument("interval", type=float, default=2.0, nargs="?")

    sub.add_parser("snapshot")
    sub.add_parser("units")

    p_kill = sub.add_parser("kill")
    p_kill.add_argument("pid", type=int)
    p_kill.add_argument("--force", action="store_true")
    p_kill.add_argument("--tree", action="store_true")

    p_renice = sub.add_parser("renice")
    p_renice.add_argument("pid", type=int)
    p_renice.add_argument("nice", type=int)

    p_start = sub.add_parser("startup")
    p_start.add_argument("id")
    p_start.add_argument("enable", choices=["0", "1"])

    p_svc = sub.add_parser("service")
    p_svc.add_argument("scope", choices=["user", "system"])
    p_svc.add_argument("unit")
    p_svc.add_argument("action", choices=["start", "stop", "restart", "enable", "disable"])

    args = parser.parse_args()

    if args.cmd == "snapshot":
        s1, _ = collect_sample()
        time.sleep(0.3)
        _, payload = collect_sample(s1)
        print(json.dumps(payload))
    elif args.cmd == "watch":
        s1, _ = collect_sample()
        time.sleep(0.25)
        s1, payload = collect_sample(s1)
        print(json.dumps(payload), flush=True)
        time.sleep(0.35)
        s1, payload = collect_sample(s1)
        print(json.dumps(payload), flush=True)
        while True:
            time.sleep(args.interval)
            s1, payload = collect_sample(s1)
            print(json.dumps(payload), flush=True)
    elif args.cmd == "units":
        print(json.dumps({"startup": list_startup_apps(), "services": list_services()}))
    elif args.cmd == "kill":
        sig = signal.SIGKILL if args.force else signal.SIGTERM
        sig_name = "KILL" if args.force else "TERM"
        try:
            if args.tree:
                kill_tree(args.pid, sig)
            else:
                os.kill(args.pid, sig)
        except PermissionError:
            subprocess.run(["pkexec", "/usr/bin/kill", f"-{sig_name}", str(args.pid)], check=True, capture_output=True)
        print(json.dumps({"ok": True}))
    elif args.cmd == "renice":
        subprocess.run(["renice", "-n", str(args.nice), "-p", str(args.pid)], check=True, capture_output=True)
        print(json.dumps({"ok": True}))
    elif args.cmd == "startup":
        print(json.dumps(toggle_startup(args.id, args.enable == "1")))
    elif args.cmd == "service":
        if args.scope == "user":
            subprocess.run(["systemctl", "--user", args.action, args.unit], check=True, capture_output=True)
        else:
            subprocess.run(["pkexec", "systemctl", args.action, args.unit], check=True, capture_output=True)
        print(json.dumps({"ok": True}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        sys.exit(1)
