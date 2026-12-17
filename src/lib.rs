#![deny(unsafe_code)]

pub mod framing;
#[cfg(any(target_os = "macos", target_os = "ios"))]
pub mod nearby;
pub mod pairing;
