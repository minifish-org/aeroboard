# AeroBoard

Reversi for iPhone and Mac. Play against a local computer or invite a second player in Nearby. The app has no account, server, model download or runtime asset fetch. Only Nearby and resuming a shared match start the radio.

## Build

Use the stable Rust toolchain with an Apple silicon Mac and Xcode selected as the active developer directory. The checked-in lock file pins the dependency graph. The first build needs the crates and toolchains. Playing does not.

```sh
rustup target add aarch64-apple-ios-sim aarch64-apple-ios
scripts/apple.sh mac run
xcrun simctl list devices available
# Set SIM_ID to the UDID of the simulator to use.
xcrun simctl bootstatus "$SIM_ID" -b
SIM_ID="$SIM_ID" scripts/apple.sh sim run
scripts/apple.sh device
```

The script creates standalone apps under `target/apple/{mac,sim,device}/{debug,release}`. Set `PROFILE=release` for an optimized build. It uses ad hoc signing on Mac and Simulator by default. Set `MAC_SIGN_IDENTITY` to a local signing identity for a stable identity across Mac builds. For an iPhone, supply an Apple Development identity, a matching development profile covering `org.minifish.aeroboard` and the registered device, and enable Developer Mode. Without credentials the device command only builds. Keep these files outside Git.

```sh
security find-identity -v -p codesigning
xcrun devicectl list devices
IOS_SIGN_IDENTITY="$IDENTITY" IOS_PROFILE="$PROFILE_PATH" DEVICE_ID="$PHONE" scripts/apple.sh device run
```

Both entry points call the native `AppSource::Rust` API in NSH 0.10.0 (crate metadata revision `292a3489fbffc1002c8f6b70df44212d704f5316`). Default features are off. NSH supplies the UIKit scene delegate and AppKit host. No Swift or Objective-C app bootstrap is needed.

## Check

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
# macOS only. Intentionally starts Bonjour and may ask for Local Network access.
cargo run --locked --example probe
```

The probe runs two independent radios in one process, checks discovery in both directions, compares the two channel bindings and exchanges invite, accept, ping and pong. See [validation](docs/validation.md) for measurements and the physical-device procedure.
