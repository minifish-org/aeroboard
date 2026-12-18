#![deny(unsafe_code)]

pub mod ai;
#[cfg(any(target_os = "macos", target_os = "ios"))]
pub mod app;
pub mod framing;
pub mod game;
#[cfg(any(target_os = "macos", target_os = "ios"))]
pub mod nearby;
pub mod pairing;
pub mod protocol;
pub mod rules;
pub mod store;
#[cfg(all(feature = "swiftui", any(target_os = "ios", target_os = "macos")))]
mod swiftui;
