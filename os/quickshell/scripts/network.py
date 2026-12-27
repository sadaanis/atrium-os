#!/usr/bin/env python3

# ╭──────────────────────────────────────────────────────────────────────────╮
# │                                                                          │
# │   N E T W O R K                                                          │
# │   wifi listing, saved networks, details and connection through nmcli     │
# │                                                                          │
# │   github.com/andreumassanet/impasto                                      │
# │                                                                          │
# ╰──────────────────────────────────────────────────────────────────────────╯

"""Wi-Fi networks in range, saved networks, details and connections via nmcli.
"""

import json
import shutil
import subprocess
import sys
import ipaddress


def nmcli(*arguments, timeout=30):
    if not shutil.which("nmcli"):
        return None
    try:
        result = subprocess.run(
            ["nmcli", *arguments], capture_output=True, text=True, timeout=timeout,
        )
    except (OSError, subprocess.SubprocessError) as error:
        sys.stderr.write(f"nmcli failed: {error}\n")
        return None
    return result


def split_terse(line):
    """Split a terse row on unescaped colons."""
    fields, current, escaped = [], "", False
    for character in line:
        if escaped:
            current += character
            escaped = False
        elif character == "\\":
            escaped = True
        elif character == ":":
            fields.append(current)
            current = ""
        else:
            current += character
    fields.append(current)
    return fields


def get_saved():
    result = nmcli("-t", "-f", "NAME,TYPE,UUID,AUTOCONNECT", "connection", "show")
    if result is None or result.returncode != 0:
        return []
    items = []
    for line in result.stdout.splitlines():
        parts = split_terse(line)
        if len(parts) >= 2 and ("wireless" in parts[1] or "ethernet" in parts[1] or "802-3" in parts[1]):
            items.append({
                "name": parts[0],
                "ssid": parts[0],
                "type": "wifi" if "wireless" in parts[1] else "ethernet",
                "uuid": parts[2] if len(parts) > 2 else "",
                "autoconnect": parts[3].lower() == "yes" if len(parts) > 3 else True,
            })
    return items


def networks():
    result = nmcli("-t", "-f", "IN-USE,SSID,BSSID,SIGNAL,SECURITY,CHAN,FREQ,RATE", "device", "wifi", "list")
    if result is None or result.returncode != 0:
        return []

    saved_items = get_saved()
    saved_map = {item["name"]: item for item in saved_items if item["type"] == "wifi"}
    best = {}

    for line in result.stdout.splitlines():
        parts = split_terse(line)
        if len(parts) < 8:
            continue
        in_use, ssid, bssid, signal_str, sec_str, chan, freq, rate = parts[0:8]
        if not ssid:
            continue
        try:
            signal = int(signal_str)
        except ValueError:
            signal = 0

        sec_clean = sec_str.strip()
        if not sec_clean or sec_clean == "--":
            sec_display = "Open"
            is_secure = False
        else:
            sec_display = sec_clean
            is_secure = True

        band = "2.4 GHz"
        if "MHz" in freq:
            try:
                mhz = int(freq.split()[0])
                if mhz >= 5900:
                    band = "6 GHz"
                elif mhz >= 5000:
                    band = "5 GHz"
                else:
                    band = "2.4 GHz"
            except Exception:
                pass

        is_active = in_use.strip() == "*"
        is_known = ssid in saved_map

        entry = {
            "ssid": ssid,
            "bssid": bssid,
            "signal": signal,
            "security": sec_display,
            "secure": is_secure,
            "active": is_active,
            "known": is_known,
            "saved": is_known,
            "channel": chan,
            "frequency": freq,
            "band": band,
            "rate": rate,
            "uuid": saved_map.get(ssid, {}).get("uuid", ""),
        }

        if ssid not in best:
            best[ssid] = entry
        else:
            prev = best[ssid]
            prev["signal"] = max(prev["signal"], signal)
            prev["active"] = prev["active"] or is_active
            if is_active:
                prev["bssid"] = bssid
                prev["channel"] = chan
                prev["frequency"] = freq
                prev["band"] = band
                prev["rate"] = rate

    return sorted(best.values(), key=lambda n: (not n["active"], not n["known"], -n["signal"]))


def saved_full():
    saved_list = get_saved()
    wifi_list = {w["ssid"]: w for w in networks()}
    res_list = []
    for s in saved_list:
        name = s["name"]
        w = wifi_list.get(name)
        in_range = w is not None
        signal = w["signal"] if w else 0
        active = w["active"] if w else False
        sec = w["security"] if w else "Saved"
        res_list.append({
            "name": name,
            "ssid": name,
            "type": s["type"],
            "uuid": s["uuid"],
            "autoconnect": s["autoconnect"],
            "in_range": in_range,
            "signal": signal,
            "active": active,
            "security": sec,
            "secure": True,
        })
    return sorted(res_list, key=lambda x: (not x["active"], not x["in_range"], -x["signal"], x["name"].lower()))


def get_details(target=None):
    res = nmcli("-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device")
    active_wifi = None
    active_eth = None
    all_devs = {}
    if res and res.returncode == 0:
        for line in res.stdout.splitlines():
            parts = line.split(":")
            if len(parts) >= 4:
                d, t, s, c = parts[0], parts[1], parts[2], parts[3]
                all_devs[d] = {"type": t, "state": s, "connection": c}
                if t == "wifi" and "connected" in s:
                    active_wifi = d
                elif t == "ethernet" and "connected" in s:
                    active_eth = d

    chosen_dev = None
    chosen_con = None
    uuid = ""
    autoconnect = True

    if target:
        if target in all_devs:
            chosen_dev = target
        else:
            chosen_con = target
            for d, info in all_devs.items():
                if info["connection"] == target:
                    chosen_dev = d
                    break
            res_c = nmcli("-g", "connection.uuid,connection.autoconnect", "connection", "show", chosen_con)
            if res_c and res_c.returncode == 0:
                lines = res_c.stdout.splitlines()
                if len(lines) >= 1 and lines[0]:
                    uuid = lines[0]
                if len(lines) >= 2 and lines[1]:
                    autoconnect = lines[1].lower() == "yes"
    if not chosen_dev:
        chosen_dev = active_wifi or active_eth or "wlan0"

    res_dev = nmcli("-t", "-f", "GENERAL,IP4,IP6", "device", "show", chosen_dev)
    fields = {}
    if res_dev and res_dev.returncode == 0:
        for line in res_dev.stdout.splitlines():
            idx = line.find(":")
            if idx != -1:
                k = line[:idx].strip()
                v = line[idx + 1:].strip()
                if k in fields:
                    if isinstance(fields[k], list):
                        fields[k].append(v)
                    else:
                        fields[k] = [fields[k], v]
                else:
                    fields[k] = v

    con_name = chosen_con or fields.get("GENERAL.CONNECTION", "")
    if not uuid:
        uuid = fields.get("GENERAL.CON-UUID", "")
        autoconnect = fields.get("GENERAL.AUTOCONNECT", "yes") == "yes"

    # Wi-Fi specific metadata
    wifi_meta = {}
    if fields.get("GENERAL.TYPE", "") == "wifi":
        res_w = nmcli("-t", "-f", "IN-USE,SSID,BSSID,CHAN,FREQ,RATE,SIGNAL,SECURITY", "device", "wifi", "list")
        if res_w and res_w.returncode == 0:
            for line in res_w.stdout.splitlines():
                parts = split_terse(line)
                if len(parts) >= 8:
                    if (parts[0] == "*" and not chosen_con) or (chosen_con and parts[1] == chosen_con):
                        wifi_meta = {
                            "ssid": parts[1],
                            "bssid": parts[2],
                            "channel": parts[3],
                            "frequency": parts[4],
                            "rate": parts[5],
                            "signal": parts[6],
                            "security": parts[7],
                        }
                        break

    ip4_with_prefix = fields.get("IP4.ADDRESS[1]", fields.get("IP4.ADDRESS", ""))
    ip4_addr = ""
    ip4_mask = ""
    if ip4_with_prefix and "/" in ip4_with_prefix:
        try:
            iface = ipaddress.IPv4Interface(ip4_with_prefix)
            ip4_addr = str(iface.ip)
            ip4_mask = f"{iface.netmask} (/{iface.network.prefixlen})"
        except Exception:
            ip4_addr = ip4_with_prefix

    freq_val = wifi_meta.get("frequency", "")
    band = ""
    if "MHz" in freq_val:
        try:
            mhz = int(freq_val.split()[0])
            if mhz >= 5900:
                band = "6 GHz"
            elif mhz >= 5000:
                band = "5 GHz"
            else:
                band = "2.4 GHz"
        except Exception:
            pass

    dns_val = fields.get("IP4.DNS[1]", fields.get("IP4.DNS", ""))
    if isinstance(dns_val, list):
        dns_str = ", ".join(dns_val)
    else:
        dns_str = str(dns_val)

    details = {
        "device": chosen_dev,
        "type": fields.get("GENERAL.TYPE", "wifi"),
        "connection": con_name or wifi_meta.get("ssid", "Disconnected"),
        "uuid": uuid,
        "autoconnect": autoconnect,
        "state": fields.get("GENERAL.STATE", "disconnected"),
        "hwaddr": fields.get("GENERAL.HWADDR", ""),
        "vendor": fields.get("GENERAL.VENDOR", ""),
        "product": fields.get("GENERAL.PRODUCT", ""),
        "driver": fields.get("GENERAL.DRIVER", ""),
        "ip4": ip4_with_prefix,
        "ip4_addr": ip4_addr,
        "ip4_subnet": ip4_mask,
        "gateway": fields.get("IP4.GATEWAY", ""),
        "dns": dns_str,
        "ip6": fields.get("IP6.ADDRESS[1]", fields.get("IP6.ADDRESS", "")),
        "ip6_gateway": fields.get("IP6.GATEWAY", ""),
        "bssid": wifi_meta.get("bssid", ""),
        "channel": wifi_meta.get("channel", ""),
        "frequency": freq_val,
        "band": band,
        "rate": wifi_meta.get("rate", ""),
        "signal": wifi_meta.get("signal", ""),
        "security": wifi_meta.get("security", ""),
    }
    return details


def connect(ssid, password=None):
    saved = get_saved()
    is_saved = any(s["name"] == ssid for s in saved)
    if is_saved and not password:
        res = nmcli("connection", "up", "id", ssid, timeout=40)
    else:
        args = ["device", "wifi", "connect", ssid]
        if password:
            args += ["password", password]
        res = nmcli(*args, timeout=60)

    if res and res.returncode == 0:
        return {"success": True, "message": "Connected"}
    else:
        err = ""
        if res:
            err = res.stderr.strip() or res.stdout.strip()
        if not err:
            err = "Failed to connect to network"
        return {"success": False, "error": err}


def forget(ssid_or_uuid):
    res = nmcli("connection", "delete", "id", ssid_or_uuid)
    if not res or res.returncode != 0:
        res = nmcli("connection", "delete", "uuid", ssid_or_uuid)
    return res is not None and res.returncode == 0


def autoconnect(ssid, state):
    val = "yes" if state in (True, "yes", "true", "1", "on") else "no"
    res = nmcli("connection", "modify", ssid, "connection.autoconnect", val)
    return res is not None and res.returncode == 0


def get_profile(target):
    fields = [
        "connection.id", "connection.uuid", "connection.type", "connection.autoconnect",
        "802-11-wireless-security.key-mgmt", "802-11-wireless-security.psk",
        "ipv4.method", "ipv4.addresses", "ipv4.gateway", "ipv4.dns",
        "ipv6.method",
    ]
    res = nmcli("-s", "-t", "-f", ",".join(fields), "connection", "show", target)
    if not res or res.returncode != 0:
        return {
            "success": True,
            "saved": False,
            "id": target,
            "uuid": "",
            "type": "802-11-wireless",
            "autoconnect": True,
            "psk": "",
            "ipv4_method": "auto",
            "ipv4_addresses": "",
            "ipv4_gateway": "",
            "ipv4_dns": "",
            "ipv6_method": "auto",
        }
    data = {}
    for line in res.stdout.splitlines():
        idx = line.find(":")
        if idx != -1:
            data[line[:idx].strip()] = line[idx + 1:].strip()
    return {
        "success": True,
        "saved": True,
        "id": data.get("connection.id", target),
        "uuid": data.get("connection.uuid", ""),
        "type": data.get("connection.type", "802-11-wireless"),
        "autoconnect": data.get("connection.autoconnect", "yes").lower() == "yes",
        "key_mgmt": data.get("802-11-wireless-security.key-mgmt", ""),
        "psk": data.get("802-11-wireless-security.psk", ""),
        "ipv4_method": data.get("ipv4.method", "auto"),
        "ipv4_addresses": data.get("ipv4.addresses", ""),
        "ipv4_gateway": data.get("ipv4.gateway", ""),
        "ipv4_dns": data.get("ipv4.dns", ""),
        "ipv6_method": data.get("ipv6.method", "auto"),
    }


def update_profile(target, config_str):
    try:
        config = json.loads(config_str) if isinstance(config_str, str) else config_str
    except Exception as e:
        return {"success": False, "error": f"Invalid config: {e}"}

    args = ["connection", "modify", target]
    if "autoconnect" in config:
        args += ["connection.autoconnect", "yes" if config["autoconnect"] else "no"]
    if "psk" in config and config["psk"] is not None:
        args += ["802-11-wireless-security.psk", str(config["psk"])]
    if "ipv4_method" in config:
        method = config["ipv4_method"]
        args += ["ipv4.method", method]
        if method == "manual":
            if config.get("ipv4_addresses"):
                args += ["ipv4.addresses", config["ipv4_addresses"]]
            if config.get("ipv4_gateway"):
                args += ["ipv4.gateway", config["ipv4_gateway"]]
            if config.get("ipv4_dns"):
                args += ["ipv4.dns", config["ipv4_dns"]]
        elif method == "auto":
            args += ["ipv4.addresses", "", "ipv4.gateway", ""]
            if config.get("ipv4_dns"):
                args += ["ipv4.dns", config["ipv4_dns"], "ipv4.ignore-auto-dns", "yes"]
            else:
                args += ["ipv4.dns", "", "ipv4.ignore-auto-dns", "no"]
    if "ipv6_method" in config:
        args += ["ipv6.method", config["ipv6_method"]]

    res = nmcli(*args)
    if res and res.returncode == 0:
        return {"success": True, "message": "Updated"}
    else:
        err = ""
        if res:
            err = res.stderr.strip() or res.stdout.strip()
        if not err:
            err = "Failed to update profile"
        return {"success": False, "error": err}


def editor(uuid=None):
    cmd = ["nm-connection-editor"]
    if uuid:
        cmd += [f"--edit={uuid}"]
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return True


def main():
    if len(sys.argv) < 2:
        sys.stderr.write("Usage: network.py list | saved | details [target] | profile <target> | update <target> <config_json> | connect <ssid> [password] | disconnect <ssid> | forget <ssid> | autoconnect <ssid> <yes|no> | editor [uuid]\n")
        sys.exit(1)

    action = sys.argv[1]
    argument = sys.argv[2] if len(sys.argv) >= 3 else None

    if action == "list":
        print(json.dumps(networks()))
    elif action == "saved":
        print(json.dumps(saved_full()))
    elif action == "rescan":
        nmcli("device", "wifi", "rescan")
        print(json.dumps(networks()))
    elif action == "details":
        print(json.dumps(get_details(argument)))
    elif action == "profile" and argument:
        print(json.dumps(get_profile(argument)))
    elif action == "update" and argument:
        config_data = sys.argv[3] if len(sys.argv) >= 4 else "{}"
        result = update_profile(argument, config_data)
        print(json.dumps(result))
        sys.exit(0 if result["success"] else 1)
    elif action == "connect" and argument:
        password = sys.argv[3] if len(sys.argv) >= 4 else None
        result = connect(argument, password)
        print(json.dumps(result))
        sys.exit(0 if result["success"] else 1)
    elif action == "disconnect" and argument:
        res = nmcli("connection", "down", "id", argument)
        sys.exit(0 if res is not None and res.returncode == 0 else 1)
    elif action == "forget" and argument:
        sys.exit(0 if forget(argument) else 1)
    elif action == "autoconnect" and argument:
        val = sys.argv[3] if len(sys.argv) >= 4 else "yes"
        sys.exit(0 if autoconnect(argument, val) else 1)
    elif action == "editor":
        editor(argument)
        sys.exit(0)
    else:
        sys.stderr.write(f"Unknown action: {action}\n")
        sys.exit(1)


if __name__ == "__main__":
    main()
