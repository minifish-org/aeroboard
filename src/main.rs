#![forbid(unsafe_code)]

#[cfg(any(target_os = "ios", target_os = "macos"))]
mod ui;

#[cfg(target_os = "macos")]
fn main() -> std::process::ExitCode {
    use nsh_platform_macos::{AppOptions, AppSource, Root, run_app};
    let id = "org.minifish.aeroboard";
    run_app(
        AppSource::Rust(Root::of::<ui::App>().app_id(id)),
        AppOptions {
            app_id: id.into(),
            title: "AeroBoard".into(),
            size: (570, 780),
            ..Default::default()
        },
    )
}

#[cfg(target_os = "ios")]
fn main() {
    use nsh_platform_ios::{AppOptions, AppSource, Root, run_app};
    run_app(
        AppSource::Rust(Root::of::<ui::App>()),
        AppOptions::default(),
    )
}

#[cfg(not(any(target_os = "ios", target_os = "macos")))]
fn main() {
    eprintln!(
        "AeroBoard's native app requires iOS or macOS. Use cargo test for the portable core."
    );
}
