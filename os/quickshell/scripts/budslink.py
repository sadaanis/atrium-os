#!/usr/bin/env python3
"""
BudsLink Integration Helper for AnidOS
Real-time protocol bridge for wireless earbuds & headphones (AirPods/Beats AAP L2CAP,
Nothing/CMF RFCOMM, and standard BlueZ Battery1) with zero hardcoded defaults.
"""

import sys
import json
import os
import time
import socket
import dbus

STATE_DIR = os.path.expanduser(os.environ.get("XDG_STATE_HOME", "~/.local/state") + "/quickshell")
STATE_FILE = os.path.join(STATE_DIR, "budslink.json")
BUDSLINK_REPO_DIR = os.path.expanduser("~/.local/share/budslink")

AAP_UUID = "74ec2172-0bad-4d01-8f77-997b2be0722a"
NOTHING_UUID = "aeac4a03-dff5-498f-843a-34487cf133eb"
AUDIO_SINK_UUID = "0000110b-0000-1000-8000-00805f9b34fb"

# Apple AAP Protocol Constants (from ~/.local/share/budslink/src/lib/devices/airpods/airpodsConfig.js)
AAP_HANDSHAKE = bytes([0x00, 0x00, 0x04, 0x00, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
AAP_SET_FEATURES = bytes([0x04, 0x00, 0x04, 0x00, 0x4d, 0x00, 0xd7, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
AAP_REQ_NOTIFICATIONS = bytes([0x04, 0x00, 0x04, 0x00, 0x0f, 0x00, 0xff, 0xff, 0xff, 0xff])
AAP_BATTERY_HEADER = bytes([0x04, 0x00, 0x04, 0x00, 0x04, 0x00])
AAP_ANC_HEADER = bytes([0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x0d])
AAP_CONV_HEADER = bytes([0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x18])

# Apple Continuity Model IDs (from airpodsConfig.js)
APPLE_MODELS = {
    0x0220: "AirPods (1st Gen)",
    0x0F20: "AirPods (2nd Gen)",
    0x1320: "AirPods (3rd Gen)",
    0x1920: "AirPods (4th Gen)",
    0x1B20: "AirPods (4th Gen ANC)",
    0x0E20: "AirPods Pro",
    0x1420: "AirPods Pro (2nd Gen)",
    0x2420: "AirPods Pro (2nd Gen USB-C)",
    0x0A20: "AirPods Max",
    0x1F20: "AirPods Max (USB-C)",
    0x1220: "Beats Fit Pro",
    0x1120: "Beats Studio Buds",
    0x1620: "Beats Studio Buds+",
    0x1720: "Beats Studio Pro",
}

DEFAULT_STATE = {
    "activeDevice": {
        "name": "",
        "address": "",
        "connected": False,
        "type": "none",
        "icon": "audio-headset"
    },
    "battery": {
        "left": -1,
        "right": -1,
        "case": -1,
        "single": -1,
        "leftCharging": False,
        "rightCharging": False,
        "caseCharging": False
    },
    "anc": {
        "mode": "off",
        "level": "high",
        "supported": False
    },
    "features": {
        "inEarDetection": True,
        "conversationalAwareness": False,
        "gameMode": False,
        "spatialAudio": False,
        "bassBoost": 0,
        "equalizer": "balanced"
    }
}


def load_state():
    os.makedirs(STATE_DIR, exist_ok=True)
    if not os.path.exists(STATE_FILE):
        return json.loads(json.dumps(DEFAULT_STATE))
    try:
        with open(STATE_FILE, "r") as f:
            data = json.load(f)
            merged = json.loads(json.dumps(DEFAULT_STATE))
            for k in ("activeDevice", "battery", "anc", "features"):
                if isinstance(data.get(k), dict):
                    merged[k].update(data[k])
            return merged
    except Exception:
        return json.loads(json.dumps(DEFAULT_STATE))


def save_state(state):
    os.makedirs(STATE_DIR, exist_ok=True)
    try:
        with open(STATE_FILE, "w") as f:
            json.dump(state, f, indent=2)
    except Exception as e:
        sys.stderr.write(f"Failed to save state: {e}\n")


def query_aap_device(address):
    """Query live battery & ANC state from Apple/Beats headphones via L2CAP PSM 0x1001."""
    result = {
        "battery": {},
        "anc_mode": None,
        "anc_level": None,
        "conversational_awareness": None
    }
    s = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP)
    s.settimeout(0.8)
    try:
        s.connect((address, 0x1001))
        s.send(AAP_HANDSHAKE)
        time.sleep(0.06)
        s.send(AAP_SET_FEATURES)
        time.sleep(0.06)
        s.send(AAP_REQ_NOTIFICATIONS)

        deadline = time.time() + 0.65
        while time.time() < deadline:
            try:
                pkt = s.recv(1024)
            except Exception:
                break
            if not pkt:
                break

            if pkt.startswith(AAP_BATTERY_HEADER) and len(pkt) >= 7:
                count = pkt[6]
                pos = 7
                for _ in range(count):
                    if pos + 5 > len(pkt):
                        break
                    comp_type = pkt[pos]
                    level = pkt[pos + 2]
                    status = pkt[pos + 3]
                    charging = (status == 0x02)
                    if 0 <= level <= 100:
                        if comp_type == 0x04:
                            result["battery"]["left"] = int(level)
                            result["battery"]["leftCharging"] = charging
                        elif comp_type == 0x02:
                            result["battery"]["right"] = int(level)
                            result["battery"]["rightCharging"] = charging
                        elif comp_type == 0x08:
                            result["battery"]["case"] = int(level)
                            result["battery"]["caseCharging"] = charging
                        elif comp_type == 0x01:
                            result["battery"]["single"] = int(level)
                            result["battery"]["left"] = int(level)
                            result["battery"]["right"] = int(level)
                            result["battery"]["leftCharging"] = charging
                            result["battery"]["rightCharging"] = charging
                    pos += 5

            elif pkt.startswith(AAP_ANC_HEADER) and len(pkt) >= 8:
                val = pkt[7]
                if val == 0x01:
                    result["anc_mode"] = "off"
                elif val == 0x02:
                    result["anc_mode"] = "anc"
                    result["anc_level"] = "high"
                elif val == 0x03:
                    result["anc_mode"] = "transparency"
                elif val == 0x04:
                    result["anc_mode"] = "anc"
                    result["anc_level"] = "adaptive"

            elif pkt.startswith(AAP_CONV_HEADER) and len(pkt) >= 8:
                result["conversational_awareness"] = (pkt[7] == 0x01)

            if result["battery"] and result["anc_mode"] is not None:
                break
    except Exception:
        pass
    finally:
        try:
            s.close()
        except Exception:
            pass
    return result


def send_aap_command(address, packet_bytes):
    """Send an AAP control packet over L2CAP PSM 0x1001."""
    s = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP)
    s.settimeout(1.5)
    try:
        s.connect((address, 0x1001))
        s.send(AAP_HANDSHAKE)
        time.sleep(0.06)
        s.send(AAP_SET_FEATURES)
        time.sleep(0.06)
        s.send(packet_bytes)
        time.sleep(0.08)
        return True
    except Exception:
        return False
    finally:
        try:
            s.close()
        except Exception:
            pass


def classify_device(name, uuids, icon):
    name_low = (name or "").lower()
    uuid_set = {str(u).lower() for u in (uuids or [])}
    if AAP_UUID in uuid_set or "airpod" in name_low or "beats" in name_low:
        return "airpods"
    if NOTHING_UUID in uuid_set or "cmf" in name_low or "nothing" in name_low:
        return "nothing"
    if any(k in name_low for k in ["buds", "ear", "wh-", "wf-", "headphone", "earphone", "freebuds", "headset"]):
        return "generic"
    if AUDIO_SINK_UUID in uuid_set or "audio" in (icon or "").lower():
        return "generic"
    return None


def get_connected_earbuds():
    """Return ONLY currently connected wireless earbuds / headphones via BlueZ."""
    try:
        bus = dbus.SystemBus()
        om = dbus.Interface(bus.get_object("org.bluez", "/"), "org.freedesktop.DBus.ObjectManager")
        objs = om.GetManagedObjects()

        earbuds = []
        for path, ifaces in objs.items():
            if "org.bluez.Device1" not in ifaces:
                continue
            d = ifaces["org.bluez.Device1"]
            connected = bool(d.get("Connected", False))
            if not connected:
                continue

            addr = str(d.get("Address", ""))
            name = str(d.get("Name", d.get("Alias", "")))
            icon = str(d.get("Icon", ""))
            uuids = [str(u) for u in d.get("UUIDs", [])]
            dev_type = classify_device(name, uuids, icon)
            if not dev_type:
                continue

            battery_pct = -1
            if "org.bluez.Battery1" in ifaces:
                try:
                    battery_pct = int(ifaces["org.bluez.Battery1"].get("Percentage", -1))
                except Exception:
                    battery_pct = -1

            earbuds.append({
                "name": name or "Wireless Audio",
                "address": addr,
                "connected": True,
                "paired": bool(d.get("Paired", False)),
                "type": dev_type,
                "icon": icon or "audio-headset",
                "battery": battery_pct,
                "path": path
            })

        return earbuds
    except Exception:
        return []


def query_status():
    prev_state = load_state()
    detected = get_connected_earbuds()

    if not detected:
        # Clean empty state when no earbuds/headphones are actually connected
        empty = json.loads(json.dumps(DEFAULT_STATE))
        save_state(empty)
        return empty

    active = detected[0]
    state = json.loads(json.dumps(DEFAULT_STATE))
    state["features"].update(prev_state.get("features", {}))
    state["anc"].update(prev_state.get("anc", {}))

    state["activeDevice"] = {
        "name": active["name"],
        "address": active["address"],
        "connected": True,
        "type": active["type"],
        "icon": active["icon"]
    }

    if active["type"] == "airpods":
        state["anc"]["supported"] = True
        aap = query_aap_device(active["address"])
        bat = aap.get("battery", {})
        if bat:
            state["battery"]["left"] = bat.get("left", -1)
            state["battery"]["right"] = bat.get("right", -1)
            state["battery"]["case"] = bat.get("case", -1)
            state["battery"]["single"] = bat.get("single", -1)
            state["battery"]["leftCharging"] = bat.get("leftCharging", False)
            state["battery"]["rightCharging"] = bat.get("rightCharging", False)
            state["battery"]["caseCharging"] = bat.get("caseCharging", False)
        elif prev_state.get("activeDevice", {}).get("address") == active["address"]:
            state["battery"] = prev_state.get("battery", state["battery"])

        if aap.get("anc_mode"):
            state["anc"]["mode"] = aap["anc_mode"]
        if aap.get("anc_level"):
            state["anc"]["level"] = aap["anc_level"]
        if aap.get("conversational_awareness") is not None:
            state["features"]["conversationalAwareness"] = aap["conversational_awareness"]

    else:
        state["anc"]["supported"] = (active["type"] in ("nothing", "generic"))
        pct = active.get("battery", -1)
        if pct >= 0:
            state["battery"]["left"] = pct
            state["battery"]["right"] = pct
            state["battery"]["single"] = pct
            state["battery"]["case"] = -1

    save_state(state)
    return state


def set_anc(mode, level="high"):
    state = load_state()
    valid_modes = ["anc", "off", "transparency"]
    if mode in valid_modes:
        state["anc"]["mode"] = mode
    valid_levels = ["low", "mid", "high", "adaptive"]
    if level in valid_levels:
        state["anc"]["level"] = level

    addr = state.get("activeDevice", {}).get("address", "")
    dev_type = state.get("activeDevice", {}).get("type", "")
    connected = state.get("activeDevice", {}).get("connected", False)

    if connected and addr and dev_type == "airpods":
        if mode == "off":
            cmd_byte = 0x01
        elif mode == "transparency":
            cmd_byte = 0x03
        elif mode == "anc" and level == "adaptive":
            cmd_byte = 0x04
        else:
            cmd_byte = 0x02
        pkt = bytes([0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x0d, cmd_byte, 0x00, 0x00, 0x00])
        send_aap_command(addr, pkt)

    save_state(state)
    return {"ok": True, "anc": state["anc"]}


def set_feature(name, val):
    state = load_state()
    if name in state["features"]:
        if isinstance(state["features"][name], bool):
            parsed = str(val).lower() in ("true", "1", "yes", "on")
            state["features"][name] = parsed
            addr = state.get("activeDevice", {}).get("address", "")
            dev_type = state.get("activeDevice", {}).get("type", "")
            connected = state.get("activeDevice", {}).get("connected", False)
            if connected and addr and dev_type == "airpods":
                if name == "conversationalAwareness":
                    pkt = bytes([0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x18, 0x01 if parsed else 0x02, 0x00, 0x00, 0x00])
                    send_aap_command(addr, pkt)
                elif name == "inEarDetection":
                    pkt = bytes([0x04, 0x00, 0x04, 0x00, 0x09, 0x00, 0x0a, 0x01 if parsed else 0x02, 0x00, 0x00, 0x00])
                    send_aap_command(addr, pkt)
        elif isinstance(state["features"][name], int):
            try:
                state["features"][name] = int(val)
            except ValueError:
                pass
        else:
            state["features"][name] = str(val)
        save_state(state)
        return {"ok": True, "feature": name, "value": state["features"][name]}
    return {"ok": False, "error": f"Unknown feature: {name}"}


def main():
    if len(sys.argv) < 2:
        print(json.dumps(query_status(), indent=2))
        return

    cmd = sys.argv[1]

    if cmd == "status":
        print(json.dumps(query_status(), indent=2))
    elif cmd == "set-anc":
        mode = sys.argv[2] if len(sys.argv) >= 3 else "anc"
        level = sys.argv[3] if len(sys.argv) >= 4 else "high"
        print(json.dumps(set_anc(mode, level)))
    elif cmd == "set-feature":
        if len(sys.argv) >= 4:
            feature = sys.argv[2]
            val = sys.argv[3]
            print(json.dumps(set_feature(feature, val)))
        else:
            print(json.dumps({"ok": False, "error": "Missing feature name or value"}))
    elif cmd == "devices":
        earbuds = get_connected_earbuds()
        print(json.dumps(earbuds, indent=2))
    elif cmd == "popup":
        state = query_status()
        state["showPopup"] = True
        save_state(state)
        print(json.dumps(state, indent=2))
    else:
        print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))


if __name__ == "__main__":
    main()
