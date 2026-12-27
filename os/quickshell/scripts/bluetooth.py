#!/usr/bin/env python3
# ╭──────────────────────────────────────────────────────────────────────────╮
# │                                                                          │
# │   B L U E T O O T H   H E L P E R   &   A G E N T                        │
# │   device pairing, auto-trusting, authorization & bluez agent             │
# │                                                                          │
# │   AnidOS                                                                 │
# │                                                                          │
# ╰──────────────────────────────────────────────────────────────────────────╯

"""Bluetooth helper for AnidOS Quickshell.

Provides:
  - BlueZ D-Bus Agent (`bluetooth.py agent`) for auto-authorizing & pairing devices
  - Pairing runner (`bluetooth.py pair <mac>`) with BR/EDR L2CAP paging for dual-mode
    audio devices (AirPods, Beats, wireless earbuds) that advertise non-connectable
    BLE beacons (`ADV_SCAN_IND`), preventing BlueZ LE bearer deadlocks
  - Disconnect / connect / trust / forget wrappers returning JSON
"""

import sys
import os
import json
import time
import socket
import subprocess
import signal

AGENT_PATH = "/org/anidos/bluetooth/agent"


def run_cmd(cmd, timeout=15):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip(), p.stderr.strip()
    except subprocess.TimeoutExpired:
        return -1, "", "Command timed out"
    except Exception as e:
        return -1, "", str(e)


def clear_device_locks(address):
    """Cancel any pending pairing on the device."""
    run_cmd(["bluetoothctl", "cancel-pairing", address], timeout=2)
    time.sleep(0.15)


def stop_discovery_and_wait(bus, max_wait=2.0):
    """Stop active BlueZ discovery so LE scans do not hijack BR/EDR bearer selection."""
    try:
        adapter_obj = bus.get_object("org.bluez", "/org/bluez/hci0")
        adapter = dbus.Interface(adapter_obj, "org.bluez.Adapter1")
        props = dbus.Interface(adapter_obj, "org.freedesktop.DBus.Properties")
        if bool(props.Get("org.bluez.Adapter1", "Discovering")):
            try:
                adapter.StopDiscovery()
            except Exception:
                pass
        start = time.time()
        while time.time() - start < max_wait:
            if not bool(props.Get("org.bluez.Adapter1", "Discovering")):
                return True
            time.sleep(0.1)
    except Exception:
        pass
    return False


def find_device_obj(bus, address):
    try:
        import dbus
        om = dbus.Interface(bus.get_object("org.bluez", "/"), "org.freedesktop.DBus.ObjectManager")
        objs = om.GetManagedObjects()
        target_addr = address.strip().upper()
        for path, ifaces in objs.items():
            if "org.bluez.Device1" in ifaces:
                dev_addr = str(ifaces["org.bluez.Device1"].get("Address", "")).upper()
                if dev_addr == target_addr:
                    return path, ifaces["org.bluez.Device1"], list(ifaces.keys())
    except Exception:
        pass
    return None, None, []


def page_bredr_l2cap(address, psm=1, timeout=6.0):
    """Open a Classic Bluetooth (BR/EDR) L2CAP socket to force HCI_Create_Connection."""
    s = socket.socket(socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP)
    s.settimeout(timeout)
    try:
        s.connect((address, psm))
        return s
    except Exception:
        try:
            s.close()
        except Exception:
            pass
        return None


def connect_profiles_with_retry(bus, dev_path, address, retries=3):
    """Connect BR/EDR A2DP audio sink explicitly via ConnectProfile() first to bypass BlueZ LE bearer bug."""
    import dbus
    audio_profiles = [
        "0000110b-0000-1000-8000-00805f9b34fb",  # A2DP Audio Sink (never force HFP which collides on AirPods)
    ]
    for i in range(retries):
        try:
            dev_obj = bus.get_object("org.bluez", dev_path)
            dev = dbus.Interface(dev_obj, "org.bluez.Device1")
            props = dbus.Interface(dev_obj, "org.freedesktop.DBus.Properties")
            props.Set("org.bluez.Device1", "Trusted", dbus.Boolean(True))

            uuids = [str(u).lower() for u in props.Get("org.bluez.Device1", "UUIDs")]
            matched_audio = [u for u in audio_profiles if u in uuids]

            if matched_audio:
                connected_any = False
                for prof_uuid in matched_audio:
                    try:
                        dev.ConnectProfile(prof_uuid)
                        connected_any = True
                    except Exception as pe:
                        if "AlreadyConnected" in str(pe):
                            connected_any = True
                if connected_any or bool(props.Get("org.bluez.Device1", "Connected")):
                    return True

            dev.Connect()
            return True
        except Exception as e:
            err_s = str(e)
            if "AlreadyConnected" in err_s:
                return True
            time.sleep(0.5)
    return False


def pair_device(address, timeout=15):
    import dbus
    import dbus.mainloop.glib
    from gi.repository import GLib

    address = address.strip().upper()
    if not address:
        return {"ok": False, "error": "No address provided"}

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    # 1. Stop any LE discovery so BlueZ doesn't select LE bearer on dual-mode audio devices
    stop_discovery_and_wait(bus, max_wait=2.0)

    # 2. Ensure adapter is pairable
    try:
        adapter_obj = bus.get_object("org.bluez", "/org/bluez/hci0")
        adapter = dbus.Interface(adapter_obj, "org.bluez.Adapter1")
        adapter_props = dbus.Interface(adapter_obj, "org.freedesktop.DBus.Properties")
        adapter_props.Set("org.bluez.Adapter1", "Pairable", dbus.Boolean(True))
    except Exception:
        run_cmd(["bluetoothctl", "pairable", "on"], timeout=3)

    # 3. Check if device is truly paired & bonded (NEVER skip Pair() just because Trusted=True!)
    dev_path, dev_props, ifaces = find_device_obj(bus, address)
    if not dev_path:
        dev_path = f"/org/bluez/hci0/dev_{address.replace(':', '_')}"
        dev_props = {}

    is_paired = bool(dev_props.get("Paired", False))

    if is_paired:
        # Device is already genuinely paired/bonded in BlueZ with a valid LinkKey.
        if connect_profiles_with_retry(bus, dev_path, address, retries=3):
            return {
                "ok": True,
                "address": address,
                "action": "pair",
                "message": "Device is already paired and connected."
            }
        return {
            "ok": False,
            "address": address,
            "error": "Failed to connect to device. Make sure it is powered on and nearby.",
            "action": "pair"
        }

    dev_name = str(dev_props.get("Name", dev_props.get("Alias", "")))
    has_le = "org.bluez.Bearer.LE1" in ifaces
    has_bredr = "org.bluez.Bearer.BREDR1" in ifaces
    mfg_data = dev_props.get("ManufacturerData", {})
    is_apple = (76 in mfg_data) or ("airpod" in dev_name.lower()) or ("beats" in dev_name.lower())

    # 4. If device was discovered as LE-only (or Apple Continuity ADV_SCAN_IND),
    # clear the stale LE-only object and page it over Classic Bluetooth (BR/EDR L2CAP PSM 1)
    bredr_sock = None
    if (has_le and not has_bredr) or is_apple or not ifaces:
        if has_le and not has_bredr:
            try:
                adapter.RemoveDevice(dev_path)
                time.sleep(0.25)
            except Exception:
                pass
        bredr_sock = page_bredr_l2cap(address, psm=1, timeout=7.0)
        if bredr_sock:
            time.sleep(0.35)
            dev_path, dev_props, ifaces = find_device_obj(bus, address)
            if not dev_path:
                dev_path = f"/org/bluez/hci0/dev_{address.replace(':', '_')}"

    # 5. Perform D-Bus Pair() while BR/EDR bearer is active
    pair_success = False
    pair_error = ""

    try:
        dev = bus.get_object("org.bluez", dev_path)
        intf = dbus.Interface(dev, "org.bluez.Device1")
        props = dbus.Interface(dev, "org.freedesktop.DBus.Properties")

        loop = GLib.MainLoop()

        def on_ok():
            nonlocal pair_success
            pair_success = True
            loop.quit()

        def on_err(e):
            nonlocal pair_error
            pair_error = f"{e.get_dbus_name()}: {e.get_dbus_message()}"
            loop.quit()

        intf.Pair(reply_handler=on_ok, error_handler=on_err, timeout=timeout)
        GLib.timeout_add_seconds(timeout + 1, loop.quit)
        loop.run()
    except Exception as ex:
        pair_error = str(ex)
    finally:
        # Close temporary SDP socket so BlueZ can use PSM 1 to resolve audio UUIDs
        if bredr_sock:
            try:
                bredr_sock.close()
            except Exception:
                pass

    # Check if Paired flag became True even if callback reported an error
    try:
        _, latest_props, _ = find_device_obj(bus, address)
        if latest_props and bool(latest_props.get("Paired", False)):
            pair_success = True
    except Exception:
        pass

    if pair_success:
        try:
            dev_obj = bus.get_object("org.bluez", dev_path)
            dbus.Interface(dev_obj, "org.freedesktop.DBus.Properties").Set(
                "org.bluez.Device1", "Trusted", dbus.Boolean(True)
            )
        except Exception:
            pass
        time.sleep(0.4)
        connect_profiles_with_retry(bus, dev_path, address, retries=4)
        return {
            "ok": True,
            "address": address,
            "action": "pair",
            "message": "Device paired, trusted and connected successfully."
        }

    # 6. Clean up on failure
    clear_device_locks(address)

    err_msg = pair_error or ""
    if "AuthenticationFailed" in err_msg or "AuthenticationCanceled" in err_msg:
        err_msg = "Pairing was rejected or timed out. Make sure the device is in pairing mode and try again."
    elif any(k in err_msg for k in ["ConnectionAttemptFailed", "not available", "UnknownObject", "timed out", "Command timed out", "Page Timeout"]):
        err_msg = "Device did not respond. Check that the device is powered on, in pairing mode, and nearby."
    elif "InProgress" in err_msg:
        err_msg = "Bluetooth adapter is busy. Please wait a moment and try again."
    elif not err_msg:
        err_msg = "Device did not respond. Check that the device is powered on and in pairing mode."

    return {
        "ok": False,
        "address": address,
        "error": err_msg,
        "action": "pair"
    }


def connect_device(address):
    import dbus
    address = address.strip().upper()
    bus = dbus.SystemBus()

    # Stop LE discovery so it doesn't interfere with BR/EDR page
    stop_discovery_and_wait(bus, max_wait=1.5)

    dev_path, dev_props, ifaces = find_device_obj(bus, address)
    if not dev_path:
        dev_path = f"/org/bluez/hci0/dev_{address.replace(':', '_')}"
        dev_props = {}

    # If the device is not actually bonded (Paired=False), run full Pair() so BlueZ
    # creates a permanent LinkKey instead of hitting EACCES (Permission denied 13)!
    if not bool((dev_props or {}).get("Paired", False)):
        return pair_device(address)

    # Try standard D-Bus / bluetoothctl connect first
    if connect_profiles_with_retry(bus, dev_path, address, retries=2):
        return {"ok": True, "address": address, "action": "connect"}

    # Fallback: Page over BR/EDR L2CAP PSM 1 to bring up Classic ACL link, then connect profiles
    s = page_bredr_l2cap(address, psm=1, timeout=6.0)
    if s:
        try:
            s.close()
        except Exception:
            pass
        time.sleep(0.3)
        if connect_profiles_with_retry(bus, dev_path, address, retries=3):
            return {"ok": True, "address": address, "action": "connect"}

    return {
        "ok": False,
        "address": address,
        "error": "Failed to connect to device. Make sure it is powered on and in range.",
        "action": "connect"
    }


def disconnect_device(address):
    address = address.strip()
    run_cmd(["bluetoothctl", "disconnect", address], timeout=10)
    return {"ok": True, "address": address, "action": "disconnect"}


def forget_device(address):
    address = address.strip()
    run_cmd(["bluetoothctl", "remove", address], timeout=10)
    return {"ok": True, "address": address, "action": "remove"}


def run_agent():
    """Run standing BlueZ Agent daemon to handle authentication, passkeys & PIN codes."""
    import dbus
    import dbus.service
    import dbus.mainloop.glib
    from gi.repository import GLib

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()

    class BluezAgent(dbus.service.Object):
        @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
        def Release(self):
            pass

        @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="s")
        def RequestPinCode(self, device):
            return "0000"

        @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
        def DisplayPinCode(self, device, pincode):
            return

        @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="u")
        def RequestPasskey(self, device):
            return dbus.UInt32(0)

        @dbus.service.method("org.bluez.Agent1", in_signature="ouq", out_signature="")
        def DisplayPasskey(self, device, passkey, entered):
            return

        @dbus.service.method("org.bluez.Agent1", in_signature="ou", out_signature="")
        def RequestConfirmation(self, device, passkey):
            return

        @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
        def AuthorizeService(self, device, uuid):
            return

        @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="")
        def RequestAuthorization(self, device):
            return

        @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
        def Cancel(self):
            pass

    try:
        adapter = bus.get_object("org.bluez", "/org/bluez/hci0")
        props = dbus.Interface(adapter, "org.freedesktop.DBus.Properties")
        props.Set("org.bluez.Adapter1", "Pairable", dbus.Boolean(True))
    except Exception:
        pass

    agent = BluezAgent(bus, AGENT_PATH)
    agent_mgr = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.AgentManager1")

    try:
        agent_mgr.RegisterAgent(AGENT_PATH, "DisplayYesNo")
        agent_mgr.RequestDefaultAgent(AGENT_PATH)
        print("BlueZ Agent registered successfully", flush=True)
    except Exception as e:
        print(f"Error registering agent: {e}", file=sys.stderr, flush=True)

    def on_name_owner_changed(name, old_owner, new_owner):
        if name == "org.bluez" and new_owner != "":
            print("BlueZ service reloaded, re-registering agent...", flush=True)
            time.sleep(1.0)
            try:
                try:
                    p = dbus.Interface(bus.get_object("org.bluez", "/org/bluez/hci0"), "org.freedesktop.DBus.Properties")
                    p.Set("org.bluez.Adapter1", "Pairable", dbus.Boolean(True))
                except Exception:
                    pass
                am = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.AgentManager1")
                am.RegisterAgent(AGENT_PATH, "DisplayYesNo")
                am.RequestDefaultAgent(AGENT_PATH)
                print("BlueZ Agent re-registered successfully after restart", flush=True)
            except Exception as ex:
                print(f"Failed to re-register agent: {ex}", file=sys.stderr, flush=True)

    try:
        bus.add_signal_receiver(
            on_name_owner_changed,
            signal_name="NameOwnerChanged",
            dbus_interface="org.freedesktop.DBus"
        )
    except Exception:
        pass

    loop = GLib.MainLoop()

    def handle_signal(sig, frame):
        try:
            agent_mgr.UnregisterAgent(AGENT_PATH)
        except Exception:
            pass
        loop.quit()

    signal.signal(signal.SIGINT, handle_signal)
    signal.signal(signal.SIGTERM, handle_signal)

    try:
        loop.run()
    except Exception:
        pass


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No command provided"}))
        sys.exit(1)

    cmd = sys.argv[1].lower()

    if cmd == "agent":
        run_agent()
    elif cmd == "pair" and len(sys.argv) >= 3:
        res = pair_device(sys.argv[2])
        print(json.dumps(res))
    elif cmd == "connect" and len(sys.argv) >= 3:
        res = connect_device(sys.argv[2])
        print(json.dumps(res))
    elif cmd == "disconnect" and len(sys.argv) >= 3:
        res = disconnect_device(sys.argv[2])
        print(json.dumps(res))
    elif cmd == "remove" and len(sys.argv) >= 3:
        res = forget_device(sys.argv[2])
        print(json.dumps(res))
    elif cmd == "pairable":
        run_cmd(["bluetoothctl", "pairable", "on"], timeout=5)
        print(json.dumps({"ok": True, "pairable": True}))
    else:
        print(json.dumps({"error": f"Unknown command: {cmd}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
