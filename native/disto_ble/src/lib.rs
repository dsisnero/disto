//! C ABI bridge between the `disto` Crystal client and `btleplug`.
//!
//! Why a bridge at all: Crystal has no cross-platform BLE library, and the
//! Rust ecosystem's `btleplug` covers Linux (BlueZ), macOS (CoreBluetooth) and
//! Windows (WinRT). This crate exposes a small, blocking C ABI so Crystal can
//! call it like any other native library.
//!
//! Threading model:
//!
//! * a private multi-thread Tokio runtime owns every BLE future;
//! * each open channel spawns one task that drains `Peripheral::notifications`
//!   into a `std::sync::mpsc` queue;
//! * the C ABI is blocking: `disto_ble_next_notification` waits on that queue,
//!   and control calls `block_on` the runtime.
//!
//! Crystal must never call into this library from a callback and never sees a
//! Rust thread, so there is no FFI re-entrancy.

use btleplug::api::{
    Central, CharPropFlags, Characteristic, Manager as _, Peripheral as _, PeripheralProperties,
    RetrievePeripheralsOptions, ScanFilter, WriteType,
};
use btleplug::platform::{Adapter, Manager, Peripheral};
use futures::StreamExt;
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::ffi::{c_char, CStr, CString};
use std::ptr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};
use tokio::runtime::Runtime;
use uuid::Uuid;

/// Status codes are negative so `0` always means success.
const OK: i32 = 0;
const ERR_ARG: i32 = -2;
const ERR_TIMEOUT: i32 = -4;
const ERR_DISCONNECTED: i32 = -5;
const ERR_TOO_SMALL: i32 = -6;
const ERR_IO: i32 = -9;
const ERR_NOT_FOUND: i32 = -10;

const ABI_VERSION: u32 = 1;

thread_local! {
    static LAST_ERROR: RefCell<CString> = RefCell::new(CString::default());
}

fn set_error(message: impl Into<String>) {
    let text = message.into().replace('\0', " ");
    LAST_ERROR.with(|slot| *slot.borrow_mut() = CString::new(text).unwrap_or_default());
}

fn fail(code: i32, message: impl Into<String>) -> i32 {
    set_error(message);
    code
}

fn runtime() -> &'static Runtime {
    static RUNTIME: OnceLock<Runtime> = OnceLock::new();
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .thread_name("disto-ble")
            .build()
            .expect("build tokio runtime")
    })
}

struct Stack {
    manager: Option<Manager>,
    adapter: Option<Adapter>,
}

fn stack() -> &'static Mutex<Stack> {
    static STACK: OnceLock<Mutex<Stack>> = OnceLock::new();
    STACK.get_or_init(|| {
        Mutex::new(Stack {
            manager: None,
            adapter: None,
        })
    })
}

/// The first available adapter, created on demand.
fn adapter() -> Result<Adapter, String> {
    let mut guard = stack().lock().unwrap();
    if let Some(adapter) = guard.adapter.clone() {
        return Ok(adapter);
    }

    let rt = runtime();
    let (manager, adapter) = rt.block_on(async {
        let manager = Manager::new().await.map_err(|e| e.to_string())?;
        let mut adapters = manager.adapters().await.map_err(|e| e.to_string())?;
        if adapters.is_empty() {
            return Err(no_adapter_hint().to_string());
        }
        Ok::<_, String>((manager, adapters.remove(0)))
    })?;

    guard.manager = Some(manager);
    guard.adapter = Some(adapter.clone());
    Ok(adapter)
}

/// Distinguish "Bluetooth is off / access denied" from "no hardware". macOS
/// gates CoreBluetooth behind a per-host-app privacy prompt, so an empty
/// adapter list almost always means the terminal was never granted access.
fn no_adapter_hint() -> &'static str {
    if cfg!(target_os = "macos") {
        "no Bluetooth adapter found: turn Bluetooth on and allow this terminal in \
         System Settings > Privacy & Security > Bluetooth"
    } else {
        "no Bluetooth adapter found"
    }
}

fn registry() -> &'static Mutex<HashMap<String, Peripheral>> {
    static REGISTRY: OnceLock<Mutex<HashMap<String, Peripheral>>> = OnceLock::new();
    REGISTRY.get_or_init(|| Mutex::new(HashMap::new()))
}

/// The Leica vendor service every DISTO advertises.
const DISTO_SERVICE: &str = "3ab10100-f831-4395-b29d-570977d5bf94";
/// Bluetooth SIG HID service. macOS bonds the DISTO as a Bluetooth keyboard and
/// keeps that link open, which stops the device from advertising at all. The
/// second selector lets us find it in the OS's connected-peripheral list.
const HID_SERVICE: &str = "00001812-0000-1000-8000-00805f9b34fb";

/// Peripherals the operating system is already connected to (macOS
/// `retrieveConnectedPeripheralsWithServices`; not supported elsewhere, where
/// this returns an empty list).
fn retrieve_connected(adapter: &Adapter, rt: &Runtime) -> Vec<Peripheral> {
    let mut found = Vec::new();
    for service in [DISTO_SERVICE, HID_SERVICE] {
        let Ok(uuid) = Uuid::parse_str(service) else {
            continue;
        };
        let options = RetrievePeripheralsOptions {
            identifiers: None,
            services: Some(vec![uuid]),
        };
        if let Ok(peripherals) = rt.block_on(adapter.retrieve_peripherals(options)) {
            found.extend(peripherals);
        }
    }
    found
}

/// Whether a peripheral looks like a DISTO: a "DISTO" name or the Leica
/// vendor service. Used to filter retrieved devices so a HID selector does not
/// drag in the user's mouse and keyboard.
fn looks_like_disto(properties: Option<&PeripheralProperties>) -> bool {
    let Some(properties) = properties else {
        return false;
    };
    let name = properties
        .local_name
        .as_deref()
        .or(properties.advertisement_name.as_deref())
        .unwrap_or_default();
    name.to_ascii_uppercase().contains("DISTO")
        || properties
            .services
            .iter()
            .any(|service| service.to_string() == DISTO_SERVICE)
}

fn platform_id(peripheral: &Peripheral) -> String {
    peripheral.id().to_string()
}

fn address_of(properties: Option<&PeripheralProperties>) -> Option<String> {
    let address = properties?.address;
    if address == btleplug::api::BDAddr::default() {
        // macOS and other platforms without a MAC address.
        None
    } else {
        Some(address.to_string())
    }
}

fn device_key(peripheral: &Peripheral, properties: Option<&PeripheralProperties>) -> String {
    address_of(properties).unwrap_or_else(|| platform_id(peripheral))
}

fn remember(peripheral: &Peripheral, properties: Option<&PeripheralProperties>) -> String {
    let key = device_key(peripheral, properties);
    let mut map = registry().lock().unwrap();
    map.insert(key.to_ascii_lowercase(), peripheral.clone());
    map.insert(
        platform_id(peripheral).to_ascii_lowercase(),
        peripheral.clone(),
    );
    if let Some(address) = address_of(properties) {
        map.insert(address.to_ascii_lowercase(), peripheral.clone());
    }
    key
}

fn scanning_flag() -> &'static AtomicBool {
    static SCANNING: AtomicBool = AtomicBool::new(false);
    &SCANNING
}

fn catch_status(body: impl FnOnce() -> i32) -> i32 {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(body)) {
        Ok(code) => code,
        Err(_) => fail(ERR_IO, "internal panic in disto_ble"),
    }
}

/// Run a dump builder, copy its text into the caller buffer, and return the
/// number of bytes required (which may exceed `cap`).
fn dump_to_buffer(
    body: impl FnOnce() -> Result<String, String>,
    buffer: *mut u8,
    cap: usize,
) -> usize {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(body)) {
        Ok(Ok(text)) => copy_out(&text, buffer, cap),
        Ok(Err(message)) => {
            set_error(message);
            0
        }
        Err(_) => {
            set_error("internal panic in disto_ble");
            0
        }
    }
}

/// Copy `text` into a caller buffer the same way `allblue` does: return the
/// number of bytes required, copying at most `cap` bytes.
fn copy_out(text: &str, buffer: *mut u8, cap: usize) -> usize {
    let bytes = text.as_bytes();
    if !buffer.is_null() && cap > 0 {
        let count = bytes.len().min(cap);
        unsafe { ptr::copy_nonoverlapping(bytes.as_ptr(), buffer, count) };
    }
    bytes.len()
}

fn build_devices() -> Result<String, String> {
    let adapter = adapter()?;
    let rt = runtime();
    let mut peripherals = rt
        .block_on(adapter.peripherals())
        .map_err(|e| format!("list devices: {e}"))?;

    // macOS may hold the link itself (the DISTO is a bonded HID keyboard), in
    // which case it never advertises and only shows up here.
    let mut seen: HashSet<String> = peripherals.iter().map(platform_id).collect();
    for peripheral in retrieve_connected(&adapter, rt) {
        if !seen.insert(platform_id(&peripheral)) {
            continue;
        }
        let properties = rt.block_on(peripheral.properties()).ok().flatten();
        if looks_like_disto(properties.as_ref()) {
            peripherals.push(peripheral);
        }
    }

    let mut out = String::new();
    for peripheral in peripherals {
        let properties = runtime().block_on(peripheral.properties()).ok().flatten();
        let key = remember(&peripheral, properties.as_ref());

        let name = properties
            .as_ref()
            .and_then(|p| p.local_name.clone())
            .or_else(|| {
                properties
                    .as_ref()
                    .and_then(|p| p.advertisement_name.clone())
            })
            .unwrap_or_default()
            .replace(['\t', '\n'], " ");

        let rssi = properties
            .as_ref()
            .and_then(|p| p.rssi)
            .map(|value| value.to_string())
            .unwrap_or_else(|| "-".to_string());

        let services = properties
            .as_ref()
            .map(|p| {
                p.services
                    .iter()
                    .map(|uuid| uuid.to_string())
                    .collect::<Vec<_>>()
                    .join(",")
            })
            .unwrap_or_default();

        out.push_str(&format!("{key}\t{name}\t{rssi}\t0\t{services}\n"));
    }
    Ok(out)
}

fn find_device(device_id: &str, timeout: Duration) -> Result<Peripheral, String> {
    let wanted = device_id.trim().to_ascii_lowercase();
    if wanted.is_empty() {
        return Err("empty device id".to_string());
    }
    if let Some(peripheral) = registry().lock().unwrap().get(&wanted).cloned() {
        return Ok(peripheral);
    }

    let adapter = adapter()?;
    let rt = runtime();

    // Attach to an OS-held link first. On macOS a bonded DISTO is connected as
    // a HID keyboard and never advertises, so scanning would always time out.
    for peripheral in retrieve_connected(&adapter, rt) {
        let properties = rt.block_on(peripheral.properties()).ok().flatten();
        let key = device_key(&peripheral, properties.as_ref());
        if key.eq_ignore_ascii_case(&wanted)
            || platform_id(&peripheral).eq_ignore_ascii_case(&wanted)
        {
            remember(&peripheral, properties.as_ref());
            return Ok(peripheral);
        }
    }

    let _ = rt.block_on(adapter.start_scan(ScanFilter::default()));
    let deadline = Instant::now() + timeout;

    let found = 'search: loop {
        if let Ok(peripherals) = rt.block_on(adapter.peripherals()) {
            for peripheral in peripherals {
                let properties = rt.block_on(peripheral.properties()).ok().flatten();
                let key = device_key(&peripheral, properties.as_ref());
                if key.eq_ignore_ascii_case(&wanted)
                    || platform_id(&peripheral).eq_ignore_ascii_case(&wanted)
                {
                    remember(&peripheral, properties.as_ref());
                    break 'search Some(peripheral);
                }
            }
        }
        if Instant::now() >= deadline {
            break None;
        }
        std::thread::sleep(Duration::from_millis(200));
    };

    let _ = rt.block_on(adapter.stop_scan());
    found.ok_or_else(|| format!("device {device_id} not found (wake it so it advertises)"))
}

struct Note {
    uuid: String,
    value: Vec<u8>,
}

/// Opaque connection handle handed to Crystal.
#[allow(non_camel_case_types)]
pub struct disto_ble_channel {
    peripheral: Peripheral,
    characteristics: HashMap<String, Characteristic>,
    services: HashMap<String, Vec<String>>,
    notifications: Mutex<mpsc::Receiver<Note>>,
    alive: Arc<AtomicBool>,
}

fn open_channel(device_id: &str, timeout: Duration) -> Result<Box<disto_ble_channel>, String> {
    let peripheral = find_device(device_id, timeout)?;
    let rt = runtime();

    rt.block_on(async {
        tokio::time::timeout(timeout, peripheral.connect())
            .await
            .map_err(|_| "connect timed out".to_string())?
            .map_err(|e| format!("connect: {e}"))
    })?;

    rt.block_on(async {
        tokio::time::timeout(timeout, peripheral.discover_services())
            .await
            .map_err(|_| "service discovery timed out".to_string())?
            .map_err(|e| format!("discover services: {e}"))
    })?;

    let mut characteristics = HashMap::new();
    for characteristic in peripheral.characteristics() {
        characteristics.insert(
            characteristic.uuid.to_string().to_ascii_lowercase(),
            characteristic,
        );
    }

    let mut services = HashMap::new();
    for service in peripheral.services() {
        let uuid = service.uuid.to_string().to_ascii_lowercase();
        let chars = service
            .characteristics
            .iter()
            .map(|c| c.uuid.to_string().to_ascii_lowercase())
            .collect();
        services.insert(uuid, chars);
    }

    let stream = rt
        .block_on(peripheral.notifications())
        .map_err(|e| format!("notifications: {e}"))?;
    let (sender, receiver) = mpsc::channel();
    let alive = Arc::new(AtomicBool::new(true));
    let watch = alive.clone();
    rt.spawn(async move {
        let mut stream = stream;
        while let Some(notification) = stream.next().await {
            let note = Note {
                uuid: notification.uuid.to_string().to_ascii_lowercase(),
                value: notification.value,
            };
            if sender.send(note).is_err() {
                break;
            }
        }
        watch.store(false, Ordering::SeqCst);
    });

    Ok(Box::new(disto_ble_channel {
        peripheral,
        characteristics,
        services,
        notifications: Mutex::new(receiver),
        alive,
    }))
}

fn c_str<'a>(value: *const c_char) -> Option<&'a str> {
    if value.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(value) }.to_str().ok()
}

fn channel<'a>(value: *mut disto_ble_channel) -> Option<&'a disto_ble_channel> {
    unsafe { value.as_ref() }
}

fn status_of(result: Result<(), String>) -> i32 {
    match result {
        Ok(()) => OK,
        Err(message) => fail(ERR_IO, message),
    }
}

#[no_mangle]
pub extern "C" fn disto_ble_abi_version() -> u32 {
    ABI_VERSION
}

#[no_mangle]
pub extern "C" fn disto_ble_last_error_message() -> *const c_char {
    LAST_ERROR.with(|slot| slot.borrow().as_ptr())
}

#[no_mangle]
pub extern "C" fn disto_ble_scan_start() -> i32 {
    catch_status(|| {
        if scanning_flag().swap(true, Ordering::SeqCst) {
            return OK;
        }
        let result = adapter().and_then(|adapter| {
            runtime()
                .block_on(adapter.start_scan(ScanFilter::default()))
                .map_err(|e| e.to_string())
        });
        match result {
            Ok(()) => OK,
            // Another BlueZ client may already own discovery; keep going.
            Err(message)
                if message.to_ascii_lowercase().contains("progress")
                    || message.to_ascii_lowercase().contains("already") =>
            {
                OK
            }
            Err(message) => {
                scanning_flag().store(false, Ordering::SeqCst);
                fail(ERR_IO, format!("start scan: {message}"))
            }
        }
    })
}

#[no_mangle]
pub extern "C" fn disto_ble_scan_stop() -> i32 {
    catch_status(|| {
        if !scanning_flag().swap(false, Ordering::SeqCst) {
            return OK;
        }
        status_of(adapter().and_then(|adapter| {
            runtime()
                .block_on(adapter.stop_scan())
                .map_err(|e| format!("stop scan: {e}"))
        }))
    })
}

/// Tab-separated device lines: `id \t name \t rssi \t paired \t services`.
/// Returns the number of bytes required, copying at most `cap`.
#[no_mangle]
pub extern "C" fn disto_ble_devices_dump(buffer: *mut u8, cap: usize) -> usize {
    dump_to_buffer(build_devices, buffer, cap)
}

/// Connect and discover GATT. On success `*out` owns a channel handle.
#[no_mangle]
pub extern "C" fn disto_ble_connect(
    device_id: *const c_char,
    timeout_ms: u32,
    out: *mut *mut disto_ble_channel,
) -> i32 {
    catch_status(|| {
        if out.is_null() {
            return fail(ERR_ARG, "connect: null out pointer");
        }
        unsafe { *out = ptr::null_mut() };
        let Some(id) = c_str(device_id) else {
            return fail(ERR_ARG, "connect: invalid device id");
        };
        let timeout = Duration::from_millis(u64::from(timeout_ms.max(1_000)));

        match open_channel(id, timeout) {
            Ok(channel) => {
                unsafe { *out = Box::into_raw(channel) };
                OK
            }
            Err(message) => fail(ERR_IO, message),
        }
    })
}

#[no_mangle]
pub extern "C" fn disto_ble_subscribe(
    handle: *mut disto_ble_channel,
    characteristic_uuid: *const c_char,
) -> i32 {
    catch_status(|| {
        let Some(channel) = channel(handle) else {
            return fail(ERR_ARG, "subscribe: null channel");
        };
        let Some(uuid) = c_str(characteristic_uuid) else {
            return fail(ERR_ARG, "subscribe: invalid uuid");
        };
        let uuid = uuid.to_ascii_lowercase();
        let Some(characteristic) = channel.characteristics.get(&uuid) else {
            return fail(
                ERR_NOT_FOUND,
                format!("subscribe: unknown characteristic {uuid}"),
            );
        };
        let flags = characteristic.properties;
        if !flags.intersects(CharPropFlags::NOTIFY | CharPropFlags::INDICATE) {
            return fail(
                ERR_ARG,
                format!("subscribe: {uuid} does not notify (properties {flags:?})"),
            );
        }
        status_of(
            runtime()
                .block_on(channel.peripheral.subscribe(characteristic))
                .map_err(|e| format!("subscribe {uuid}: {e}")),
        )
    })
}

#[no_mangle]
pub extern "C" fn disto_ble_write(
    handle: *mut disto_ble_channel,
    characteristic_uuid: *const c_char,
    with_response: i32,
    data: *const u8,
    len: usize,
) -> i32 {
    catch_status(|| {
        let Some(channel) = channel(handle) else {
            return fail(ERR_ARG, "write: null channel");
        };
        let Some(uuid) = c_str(characteristic_uuid) else {
            return fail(ERR_ARG, "write: invalid uuid");
        };
        if data.is_null() {
            return fail(ERR_ARG, "write: null data");
        }
        let uuid = uuid.to_ascii_lowercase();
        let Some(characteristic) = channel.characteristics.get(&uuid) else {
            return fail(
                ERR_NOT_FOUND,
                format!("write: unknown characteristic {uuid}"),
            );
        };
        let flags = characteristic.properties;
        let write_type = if with_response != 0 && flags.contains(CharPropFlags::WRITE) {
            WriteType::WithResponse
        } else if flags.contains(CharPropFlags::WRITE_WITHOUT_RESPONSE) {
            WriteType::WithoutResponse
        } else if flags.contains(CharPropFlags::WRITE) {
            WriteType::WithResponse
        } else {
            return fail(ERR_ARG, format!("write: {uuid} is not writable"));
        };
        let payload = unsafe { std::slice::from_raw_parts(data, len) };
        status_of(
            runtime()
                .block_on(
                    channel
                        .peripheral
                        .write(characteristic, payload, write_type),
                )
                .map_err(|e| format!("write {uuid}: {e}")),
        )
    })
}

#[no_mangle]
pub extern "C" fn disto_ble_read(
    handle: *mut disto_ble_channel,
    characteristic_uuid: *const c_char,
    buffer: *mut u8,
    cap: usize,
    timeout_ms: u32,
    out_len: *mut usize,
) -> i32 {
    catch_status(|| {
        let Some(channel) = channel(handle) else {
            return fail(ERR_ARG, "read: null channel");
        };
        let Some(uuid) = c_str(characteristic_uuid) else {
            return fail(ERR_ARG, "read: invalid uuid");
        };
        if out_len.is_null() {
            return fail(ERR_ARG, "read: null out length");
        }
        unsafe { *out_len = 0 };
        let uuid = uuid.to_ascii_lowercase();
        let Some(characteristic) = channel.characteristics.get(&uuid) else {
            return fail(
                ERR_NOT_FOUND,
                format!("read: unknown characteristic {uuid}"),
            );
        };
        let timeout = Duration::from_millis(u64::from(timeout_ms.max(100)));

        let value = runtime().block_on(async {
            tokio::time::timeout(timeout, channel.peripheral.read(characteristic))
                .await
                .map_err(|_| ERR_TIMEOUT)?
                .map_err(|e| fail(ERR_IO, format!("read {uuid}: {e}")))
        });

        match value {
            Ok(bytes) => {
                unsafe { *out_len = bytes.len() };
                if bytes.len() > cap {
                    return fail(
                        ERR_TOO_SMALL,
                        format!("read {uuid}: {} bytes do not fit in {cap}", bytes.len()),
                    );
                }
                if !buffer.is_null() && !bytes.is_empty() {
                    unsafe { ptr::copy_nonoverlapping(bytes.as_ptr(), buffer, bytes.len()) };
                }
                OK
            }
            Err(code) => code,
        }
    })
}

/// Wait for the next notification. Writes the characteristic UUID as a
/// NUL-terminated string into `uuid_buffer` and the value into `buffer`.
///
/// Returns `OK`, `ERR_TIMEOUT` (idle), `ERR_DISCONNECTED`, or `ERR_TOO_SMALL`.
#[no_mangle]
pub extern "C" fn disto_ble_next_notification(
    handle: *mut disto_ble_channel,
    buffer: *mut u8,
    cap: usize,
    uuid_buffer: *mut u8,
    uuid_cap: usize,
    timeout_ms: u32,
    out_len: *mut usize,
) -> i32 {
    catch_status(|| {
        let Some(channel) = channel(handle) else {
            return fail(ERR_ARG, "notification: null channel");
        };
        if out_len.is_null() {
            return fail(ERR_ARG, "notification: null out length");
        }
        unsafe { *out_len = 0 };
        if !uuid_buffer.is_null() && uuid_cap > 0 {
            unsafe { *uuid_buffer = 0 };
        }

        let timeout = Duration::from_millis(u64::from(timeout_ms));
        let receiver = channel.notifications.lock().unwrap();

        match receiver.recv_timeout(timeout) {
            Ok(note) => {
                if note.value.len() > cap {
                    unsafe { *out_len = note.value.len() };
                    return fail(
                        ERR_TOO_SMALL,
                        format!(
                            "notification: {} bytes do not fit in {cap}",
                            note.value.len()
                        ),
                    );
                }
                if !buffer.is_null() && !note.value.is_empty() {
                    unsafe {
                        ptr::copy_nonoverlapping(note.value.as_ptr(), buffer, note.value.len())
                    };
                }
                unsafe { *out_len = note.value.len() };
                if !uuid_buffer.is_null() && uuid_cap > 0 {
                    let bytes = note.uuid.as_bytes();
                    let count = bytes.len().min(uuid_cap.saturating_sub(1));
                    unsafe {
                        ptr::copy_nonoverlapping(bytes.as_ptr(), uuid_buffer, count);
                        *uuid_buffer.add(count) = 0;
                    }
                }
                OK
            }
            Err(mpsc::RecvTimeoutError::Timeout) => ERR_TIMEOUT,
            Err(mpsc::RecvTimeoutError::Disconnected) => ERR_DISCONNECTED,
        }
    })
}

/// GATT tree as `service \t char,char,char` lines.
#[no_mangle]
pub extern "C" fn disto_ble_services_dump(
    handle: *mut disto_ble_channel,
    buffer: *mut u8,
    cap: usize,
) -> usize {
    let Some(channel) = channel(handle) else {
        set_error("services: null channel");
        return 0;
    };
    let mut text = String::new();
    for (service, characteristics) in &channel.services {
        text.push_str(service);
        text.push('\t');
        text.push_str(&characteristics.join(","));
        text.push('\n');
    }
    copy_out(&text, buffer, cap)
}

#[no_mangle]
pub extern "C" fn disto_ble_is_connected(handle: *mut disto_ble_channel) -> i32 {
    let Some(channel) = channel(handle) else {
        return 0;
    };
    if !channel.alive.load(Ordering::SeqCst) {
        return 0;
    }
    match runtime().block_on(channel.peripheral.is_connected()) {
        Ok(true) => 1,
        _ => 0,
    }
}

#[no_mangle]
pub extern "C" fn disto_ble_disconnect(handle: *mut disto_ble_channel) -> i32 {
    catch_status(|| {
        let Some(channel) = channel(handle) else {
            return fail(ERR_ARG, "disconnect: null channel");
        };
        channel.alive.store(false, Ordering::SeqCst);
        status_of(
            runtime()
                .block_on(channel.peripheral.disconnect())
                .map_err(|e| format!("disconnect: {e}")),
        )
    })
}

/// Free a channel returned by `disto_ble_connect`. Safe on NULL; drops the
/// BLE link first.
#[no_mangle]
pub extern "C" fn disto_ble_channel_free(handle: *mut disto_ble_channel) {
    if handle.is_null() {
        return;
    }
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| unsafe {
        disto_ble_disconnect(handle);
        drop(Box::from_raw(handle));
    }));
}
