//! The C surface of Network.framework, checked against the macOS and iOS SDKs.
//! objc2-network is reserved, and network-framework-sys 0.1 lacks NWBrowser.
//! Only retained Network objects cross the queue boundary. Network copies the
//! blocks, which capture owned senders and integer IDs, never the Rust owner.
//! Callbacks run on a private serial queue, never touching NSH or running TLS.
//! Dropping a browser/listener/connection cancels it before its +1 is released.
//! Late callbacks are harmless because link IDs are not reused within a radio
//! and every new radio receives a private, bounded mailbox.
#![allow(unsafe_code)]

use std::{
    ffi::{CStr, CString, c_char, c_void},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
};

use anyhow::{Context, Result};
use block2::{Block, RcBlock};
use crossbeam_channel::Sender;
use dispatch2::{DispatchData, DispatchQueue};

use super::Link;

const SERVICE: &CStr = c"_aeroboard._tcp";
const DOMAIN: &CStr = c"local.";
type Raw = *mut c_void;
type State = Block<dyn Fn(i32, Raw)>;
type Viability = Block<dyn Fn(u8)>;
type Change = Block<dyn Fn(Raw, Raw, u8)>;
type Once = Block<dyn Fn(Raw)>;
type Receive = Block<dyn Fn(Raw, Raw, u8, Raw)>;

// The block ABI passes C _Bool as one byte. No Objective-C BOOL conversions.
#[link(name = "Network", kind = "framework")]
unsafe extern "C" {
    fn nw_retain(obj: Raw) -> Raw;
    fn nw_release(obj: Raw);
    static _nw_parameters_configure_protocol_disable: Raw;
    static _nw_parameters_configure_protocol_default_configuration: Raw;
    static _nw_content_context_default_message: Raw;
    fn nw_parameters_create_secure_tcp(tls: Raw, tcp: Raw) -> Raw;
    fn nw_parameters_set_include_peer_to_peer(parameters: Raw, value: bool);
    fn nw_error_get_error_domain(error: Raw) -> i32;
    fn nw_error_get_error_code(error: Raw) -> i32;

    fn nw_browse_descriptor_create_bonjour_service(
        kind: *const c_char,
        domain: *const c_char,
    ) -> Raw;
    fn nw_browser_create(descriptor: Raw, parameters: Raw) -> Raw;
    fn nw_browser_set_queue(browser: Raw, queue: *const DispatchQueue);
    fn nw_browser_set_state_changed_handler(browser: Raw, handler: &State);
    fn nw_browser_set_browse_results_changed_handler(browser: Raw, handler: &Change);
    fn nw_browser_start(browser: Raw);
    fn nw_browser_cancel(browser: Raw);
    fn nw_browse_result_copy_endpoint(result: Raw) -> Raw;
    fn nw_endpoint_get_bonjour_service_name(endpoint: Raw) -> *const c_char;

    fn nw_advertise_descriptor_create_bonjour_service(
        name: *const c_char,
        kind: *const c_char,
        domain: *const c_char,
    ) -> Raw;
    fn nw_advertise_descriptor_set_no_auto_rename(descriptor: Raw, value: bool);
    fn nw_listener_create(parameters: Raw) -> Raw;
    fn nw_listener_set_queue(listener: Raw, queue: *const DispatchQueue);
    fn nw_listener_set_advertise_descriptor(listener: Raw, descriptor: Raw);
    fn nw_listener_set_state_changed_handler(listener: Raw, handler: &State);
    fn nw_listener_set_new_connection_handler(listener: Raw, handler: &Once);
    fn nw_listener_start(listener: Raw);
    fn nw_listener_cancel(listener: Raw);

    fn nw_connection_create(endpoint: Raw, parameters: Raw) -> Raw;
    fn nw_connection_set_queue(connection: Raw, queue: *const DispatchQueue);
    fn nw_connection_set_state_changed_handler(connection: Raw, handler: &State);
    fn nw_connection_set_viability_changed_handler(connection: Raw, handler: &Viability);
    fn nw_connection_start(connection: Raw);
    fn nw_connection_cancel(connection: Raw);
    fn nw_connection_receive(connection: Raw, min: u32, max: u32, completion: &Receive);
    fn nw_connection_send(
        connection: Raw,
        data: *const DispatchData,
        context: Raw,
        complete: bool,
        completion: &Once,
    );
}

struct Object(Raw);

// SAFETY: Only refcounted nw_objects (sendable endpoints and connections) are
// moved between queues. Each Object owns exactly one retain, never borrowed.
unsafe impl Send for Object {}
impl Object {
    fn owned(obj: Raw) -> Result<Self> {
        (!obj.is_null())
            .then(|| Self(obj))
            .context("Network.framework could not create an object")
    }
}
impl Drop for Object {
    fn drop(&mut self) {
        // SAFETY: matched create/copy/retain ownership.
        unsafe { nw_release(self.0) };
    }
}

fn parameters() -> Result<Object> {
    // SAFETY: public constant blocks from parameters.h. TLS is provided by
    // rustls above this TCP stream. The sole send path takes rustls records.
    unsafe {
        let params = Object::owned(nw_parameters_create_secure_tcp(
            _nw_parameters_configure_protocol_disable,
            _nw_parameters_configure_protocol_default_configuration,
        ))?;
        nw_parameters_set_include_peer_to_peer(params.0, true);
        Ok(params)
    }
}

pub struct Endpoint(Object);
impl Endpoint {
    fn copy(result: Raw) -> Option<(String, Self)> {
        if result.is_null() {
            return None;
        }
        // SAFETY: callback result is live here. Copy the C string while the
        // retained endpoint is alive. Keep the endpoint's interface scope.
        unsafe {
            let ep = Object::owned(nw_browse_result_copy_endpoint(result)).ok()?;
            let name = nw_endpoint_get_bonjour_service_name(ep.0);
            if name.is_null() {
                return None;
            }
            Some((CStr::from_ptr(name).to_str().ok()?.to_owned(), Self(ep)))
        }
    }
}

#[derive(Clone)]
pub struct Sink {
    pub tx: Sender<Callback>,
    pub overflow: Arc<AtomicBool>,
}
impl Sink {
    fn emit(&self, event: Callback) {
        if self.tx.try_send(event).is_err() {
            self.overflow.store(true, Ordering::Release);
        }
    }
}

pub enum Callback {
    Browse(String, Option<Endpoint>),
    Incoming(Socket),
    Problem(String),
    Ready(Link),
    Viability(Link, bool),
    Data(Link, Vec<u8>),
    Closed(Link, String),
}

fn describe(error: Raw) -> String {
    if error.is_null() {
        return "Connection closed".into();
    }
    // SAFETY: borrowed nw_error_t valid for this callback only.
    let (domain, code) = unsafe {
        (
            nw_error_get_error_domain(error),
            nw_error_get_error_code(error),
        )
    };
    match (domain, code) {
        (2, -65570 | -65571 | -65555) | (1, 1 | 13) => {
            "Allow AeroBoard in Settings → Privacy & Security → Local Network, then retry.".into()
        }
        _ => format!("Check Wi-Fi and retry. Network error {domain}/{code}."),
    }
}

pub struct Discovery {
    browser: Object,
    listener: Object,
}

impl Discovery {
    pub fn start(name: &str, queue: &DispatchQueue, sink: Sink) -> Result<Self> {
        let name = CString::new(name)?;
        let browse_params = parameters()?;
        let listen_params = parameters()?;
        // SAFETY: every descriptor and block stays alive until its setter
        // returns. Network retains configuration and copies callback blocks.
        unsafe {
            let browse = Object::owned(nw_browse_descriptor_create_bonjour_service(
                SERVICE.as_ptr(),
                DOMAIN.as_ptr(),
            ))?;
            let advert = Object::owned(nw_advertise_descriptor_create_bonjour_service(
                name.as_ptr(),
                SERVICE.as_ptr(),
                DOMAIN.as_ptr(),
            ))?;
            nw_advertise_descriptor_set_no_auto_rename(advert.0, true);
            let browser = Object::owned(nw_browser_create(browse.0, browse_params.0))?;
            let listener = Object::owned(nw_listener_create(listen_params.0))?;
            nw_browser_set_queue(browser.0, queue);
            nw_listener_set_queue(listener.0, queue);
            nw_listener_set_advertise_descriptor(listener.0, advert.0);
            let tx = sink.clone();
            let results = RcBlock::new(move |old: Raw, new: Raw, _: u8| {
                if let Some((name, ep)) = Endpoint::copy(new) {
                    tx.emit(Callback::Browse(name, Some(ep)));
                } else if let Some((name, _)) = Endpoint::copy(old) {
                    tx.emit(Callback::Browse(name, None));
                }
            });
            nw_browser_set_browse_results_changed_handler(browser.0, &results);
            let tx = sink.clone();
            let incoming = RcBlock::new(move |socket: Raw| {
                if !socket.is_null() {
                    tx.emit(Callback::Incoming(Socket(Object(nw_retain(socket)))));
                }
            });
            nw_listener_set_new_connection_handler(listener.0, &incoming);
            let tx = sink.clone();
            let browser_state = RcBlock::new(move |state: i32, error: Raw| {
                if matches!(state, 2 | 4) {
                    tx.emit(Callback::Problem(describe(error)));
                }
            });
            nw_browser_set_state_changed_handler(browser.0, &browser_state);
            let listener_state = RcBlock::new(move |state: i32, error: Raw| {
                if matches!(state, 1 | 3) {
                    sink.emit(Callback::Problem(describe(error)));
                }
            });
            nw_listener_set_state_changed_handler(listener.0, &listener_state);
            nw_listener_start(listener.0);
            nw_browser_start(browser.0);
            Ok(Self { browser, listener })
        }
    }
}

impl Drop for Discovery {
    fn drop(&mut self) {
        // SAFETY: both objects remain retained until after cancellation.
        unsafe {
            nw_browser_cancel(self.browser.0);
            nw_listener_cancel(self.listener.0);
        }
    }
}

pub struct Socket(Object);
impl Socket {
    pub fn dial(endpoint: &Endpoint) -> Result<Self> {
        let params = parameters()?;
        // SAFETY: parameters and scoped Bonjour endpoint live through create.
        Ok(Self(Object::owned(unsafe {
            nw_connection_create(endpoint.0.0, params.0)
        })?))
    }

    pub fn start(&self, id: Link, queue: &DispatchQueue, sink: Sink) {
        // A TCP connection can stay ready while its route disappears. The
        // viability callback reports this independently of the state callback.
        let tx = sink.clone();
        let viability = RcBlock::new(move |value: u8| {
            tx.emit(Callback::Viability(id, value != 0));
        });
        let state = RcBlock::new(move |state: i32, error: Raw| match state {
            3 => sink.emit(Callback::Ready(id)),
            4 | 5 => sink.emit(Callback::Closed(id, describe(error))),
            _ => {}
        });
        // SAFETY: Network copies both blocks. They own their senders and link
        // ID, never the socket. Both run on the serial queue until cancellation.
        unsafe {
            nw_connection_set_queue(self.0.0, queue);
            nw_connection_set_state_changed_handler(self.0.0, &state);
            nw_connection_set_viability_changed_handler(self.0.0, &viability);
            nw_connection_start(self.0.0);
        }
    }

    pub fn receive(&self, id: Link, sink: Sink) {
        let completion = RcBlock::new(move |data: Raw, _: Raw, done: u8, error: Raw| {
            if !data.is_null() {
                // SAFETY: dispatch_data_t is borrowed for this call. Copy now.
                let bytes = unsafe { (&*data.cast::<DispatchData>()).to_vec() };
                if !bytes.is_empty() {
                    sink.emit(Callback::Data(id, bytes));
                }
            }
            if !error.is_null() || done != 0 {
                sink.emit(Callback::Closed(id, describe(error)));
            }
        });
        // SAFETY: one outstanding receive per live connection. Cancellation
        // completes it. The block only captures owned state.
        unsafe { nw_connection_receive(self.0.0, 1, 16_384, &completion) };
    }

    pub fn send(&self, id: Link, records: &[u8], sink: Sink) {
        let data = DispatchData::from_bytes(records);
        let completion = RcBlock::new(move |error: Raw| {
            if !error.is_null() {
                sink.emit(Callback::Closed(id, describe(error)));
            }
        });
        // SAFETY: Network retains the copied bytes and the completion block.
        unsafe {
            nw_connection_send(
                self.0.0,
                &*data,
                _nw_content_context_default_message,
                true,
                &completion,
            )
        };
    }
}

impl Drop for Socket {
    fn drop(&mut self) {
        // SAFETY: object remains retained until after cancel.
        unsafe { nw_connection_cancel(self.0.0) };
    }
}
