// Native `org.bluez.Agent1` D-Bus System Bus Agent using `libsystemd` (`sd-bus`).
// Replaces the 21.4 MiB Python + PyGObject `bluetooth.py agent` process.

use std::ffi::CString;
use std::os::raw::{c_char, c_int, c_void};
use std::process::Command;
use std::ptr;

#[repr(C)]
struct sd_bus {
    _private: [u8; 0],
}
#[repr(C)]
struct sd_bus_message {
    _private: [u8; 0],
}
#[repr(C)]
struct sd_bus_slot {
    _private: [u8; 0],
}
#[repr(C)]
struct sd_bus_error {
    name: *const c_char,
    message: *const c_char,
    _need_free: c_int,
}

type SdBusMessageHandler = unsafe extern "C" fn(
    m: *mut sd_bus_message,
    userdata: *mut c_void,
    ret_error: *mut sd_bus_error,
) -> c_int;

#[link(name = "systemd")]
extern "C" {
    fn sd_bus_open_system(ret: *mut *mut sd_bus) -> c_int;
    fn sd_bus_add_object(
        bus: *mut sd_bus,
        slot: *mut *mut sd_bus_slot,
        path: *const c_char,
        callback: SdBusMessageHandler,
        userdata: *mut c_void,
    ) -> c_int;
    fn sd_bus_call_method(
        bus: *mut sd_bus,
        destination: *const c_char,
        path: *const c_char,
        interface: *const c_char,
        member: *const c_char,
        ret_error: *mut sd_bus_error,
        reply: *mut *mut sd_bus_message,
        types: *const c_char,
        ...
    ) -> c_int;
    fn sd_bus_process(bus: *mut sd_bus, ret: *mut *mut sd_bus_message) -> c_int;
    fn sd_bus_wait(bus: *mut sd_bus, timeout_usec: u64) -> c_int;
    fn sd_bus_message_is_method_call(
        m: *mut sd_bus_message,
        interface: *const c_char,
        member: *const c_char,
    ) -> c_int;
    fn sd_bus_reply_method_return(
        call: *mut sd_bus_message,
        types: *const c_char,
        ...
    ) -> c_int;
}

const AGENT_PATH: &str = "/org/anidos/bluetooth/agent";

unsafe extern "C" fn handle_agent_msg(
    m: *mut sd_bus_message,
    _userdata: *mut c_void,
    _ret_error: *mut sd_bus_error,
) -> c_int {
    let iface = b"org.bluez.Agent1\0".as_ptr() as *const c_char;
    let empty_sig = b"\0".as_ptr() as *const c_char;
    let str_sig = b"s\0".as_ptr() as *const c_char;
    let u32_sig = b"u\0".as_ptr() as *const c_char;

    if sd_bus_message_is_method_call(m, iface, b"RequestPinCode\0".as_ptr() as *const c_char) > 0 {
        let pin = b"0000\0".as_ptr() as *const c_char;
        return sd_bus_reply_method_return(m, str_sig, pin);
    }
    if sd_bus_message_is_method_call(m, iface, b"RequestPasskey\0".as_ptr() as *const c_char) > 0 {
        return sd_bus_reply_method_return(m, u32_sig, 0u32);
    }
    for member in [
        &b"Release\0"[..],
        &b"DisplayPinCode\0"[..],
        &b"DisplayPasskey\0"[..],
        &b"RequestConfirmation\0"[..],
        &b"AuthorizeService\0"[..],
        &b"RequestAuthorization\0"[..],
        &b"Cancel\0"[..],
    ] {
        if sd_bus_message_is_method_call(m, iface, member.as_ptr() as *const c_char) > 0 {
            return sd_bus_reply_method_return(m, empty_sig);
        }
    }
    0
}

pub fn run() {
    let _ = Command::new("bluetoothctl").args(["pairable", "on"]).output();
    unsafe {
        let mut bus: *mut sd_bus = ptr::null_mut();
        if sd_bus_open_system(&mut bus) < 0 || bus.is_null() {
            return;
        }
        let mut slot: *mut sd_bus_slot = ptr::null_mut();
        let obj_path = CString::new(AGENT_PATH).unwrap();
        if sd_bus_add_object(
            bus,
            &mut slot,
            obj_path.as_ptr(),
            handle_agent_msg,
            ptr::null_mut(),
        ) < 0
        {
            return;
        }

        let dest = CString::new("org.bluez").unwrap();
        let mgr_path = CString::new("/org/bluez").unwrap();
        let mgr_iface = CString::new("org.bluez.AgentManager1").unwrap();
        let m_reg = CString::new("RegisterAgent").unwrap();
        let m_def = CString::new("RequestDefaultAgent").unwrap();
        let cap = CString::new("DisplayYesNo").unwrap();
        let sig_os = CString::new("os").unwrap();
        let sig_o = CString::new("o").unwrap();

        let mut err = sd_bus_error {
            name: ptr::null(),
            message: ptr::null(),
            _need_free: 0,
        };
        let _ = sd_bus_call_method(
            bus,
            dest.as_ptr(),
            mgr_path.as_ptr(),
            mgr_iface.as_ptr(),
            m_reg.as_ptr(),
            &mut err,
            ptr::null_mut(),
            sig_os.as_ptr(),
            obj_path.as_ptr(),
            cap.as_ptr(),
        );
        let _ = sd_bus_call_method(
            bus,
            dest.as_ptr(),
            mgr_path.as_ptr(),
            mgr_iface.as_ptr(),
            m_def.as_ptr(),
            &mut err,
            ptr::null_mut(),
            sig_o.as_ptr(),
            obj_path.as_ptr(),
        );

        loop {
            let r = sd_bus_process(bus, ptr::null_mut());
            if r < 0 {
                break;
            }
            if r > 0 {
                continue;
            }
            if sd_bus_wait(bus, u64::MAX) < 0 {
                break;
            }
        }
    }
}
