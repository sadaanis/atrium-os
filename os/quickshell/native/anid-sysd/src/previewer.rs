// Native `org.gnome.NautilusPreviewer` D-Bus daemon using `libsystemd` (`sd-bus`).
// Replaces the 15.4 MiB Python + PyGObject `anid-previewer` process with ~1.8 MiB RSS.

use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_int, c_void};
use std::process::{Command, Stdio};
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
    fn sd_bus_open_user(ret: *mut *mut sd_bus) -> c_int;
    fn sd_bus_add_object(
        bus: *mut sd_bus,
        slot: *mut *mut sd_bus_slot,
        path: *const c_char,
        callback: SdBusMessageHandler,
        userdata: *mut c_void,
    ) -> c_int;
    fn sd_bus_request_name(bus: *mut sd_bus, name: *const c_char, flags: u64) -> c_int;
    fn sd_bus_process(bus: *mut sd_bus, ret: *mut *mut sd_bus_message) -> c_int;
    fn sd_bus_wait(bus: *mut sd_bus, timeout_usec: u64) -> c_int;
    fn sd_bus_message_is_method_call(
        m: *mut sd_bus_message,
        interface: *const c_char,
        member: *const c_char,
    ) -> c_int;
    fn sd_bus_message_read_basic(
        m: *mut sd_bus_message,
        type_: c_char,
        p: *mut c_void,
    ) -> c_int;
    fn sd_bus_reply_method_return(
        call: *mut sd_bus_message,
        types: *const c_char,
        ...
    ) -> c_int;
}

const INTROSPECT_XML: &str = "\
<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\" \
\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\
<node>\
  <interface name=\"org.freedesktop.DBus.Introspectable\">\
    <method name=\"Introspect\">\
      <arg type=\"s\" name=\"xml_data\" direction=\"out\"/>\
    </method>\
  </interface>\
  <interface name=\"org.gnome.NautilusPreviewer\">\
    <method name=\"ShowFile\">\
      <arg type=\"s\" name=\"uri\" direction=\"in\"/>\
      <arg type=\"u\" name=\"window_id\" direction=\"in\"/>\
      <arg type=\"b\" name=\"close_on_unfocus\" direction=\"in\"/>\
    </method>\
    <method name=\"Close\"/>\
  </interface>\
</node>\0";

fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = (
                (bytes[i + 1] as char).to_digit(16),
                (bytes[i + 2] as char).to_digit(16),
            ) {
                out.push(((hi << 4) | lo) as u8);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

unsafe extern "C" fn handle_dbus_msg(
    m: *mut sd_bus_message,
    _userdata: *mut c_void,
    _ret_error: *mut sd_bus_error,
) -> c_int {
    let iface_preview = b"org.gnome.NautilusPreviewer\0".as_ptr() as *const c_char;
    let m_show = b"ShowFile\0".as_ptr() as *const c_char;
    let m_close = b"Close\0".as_ptr() as *const c_char;
    let iface_intro = b"org.freedesktop.DBus.Introspectable\0".as_ptr() as *const c_char;
    let m_intro = b"Introspect\0".as_ptr() as *const c_char;
    let empty_sig = b"\0".as_ptr() as *const c_char;
    let str_sig = b"s\0".as_ptr() as *const c_char;

    if sd_bus_message_is_method_call(m, iface_preview, m_show) > 0 {
        let mut raw_uri: *const c_char = ptr::null();
        if sd_bus_message_read_basic(m, b's' as c_char, &mut raw_uri as *mut _ as *mut c_void) >= 0
            && !raw_uri.is_null()
        {
            let uri_str = CStr::from_ptr(raw_uri).to_string_lossy();
            let filepath = if let Some(rest) = uri_str.strip_prefix("file://") {
                percent_decode(rest)
            } else {
                uri_str.to_string()
            };
            let _ = Command::new("qs")
                .args(["ipc", "call", "quicklook", "toggle", &filepath])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn();
        }
        return sd_bus_reply_method_return(m, empty_sig);
    }

    if sd_bus_message_is_method_call(m, iface_preview, m_close) > 0 {
        let _ = Command::new("qs")
            .args(["ipc", "call", "quicklook", "close"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
        return sd_bus_reply_method_return(m, empty_sig);
    }

    if sd_bus_message_is_method_call(m, iface_intro, m_intro) > 0 {
        let xml_ptr = INTROSPECT_XML.as_ptr() as *const c_char;
        return sd_bus_reply_method_return(m, str_sig, xml_ptr);
    }

    0
}

pub fn run() {
    unsafe {
        let mut bus: *mut sd_bus = ptr::null_mut();
        if sd_bus_open_user(&mut bus) < 0 || bus.is_null() {
            return;
        }
        let mut slot: *mut sd_bus_slot = ptr::null_mut();
        let obj_path = CString::new("/org/gnome/NautilusPreviewer").unwrap();
        if sd_bus_add_object(
            bus,
            &mut slot,
            obj_path.as_ptr(),
            handle_dbus_msg,
            ptr::null_mut(),
        ) < 0
        {
            return;
        }
        let bus_name = CString::new("org.gnome.NautilusPreviewer").unwrap();
        if sd_bus_request_name(bus, bus_name.as_ptr(), 0) < 0 {
            return;
        }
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
