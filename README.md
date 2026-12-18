# AeroBoard

A Reversi table for two nearby travelers on iPhone and Mac. In a [physical retest](docs/validation.md#physical-retest-with-the-updated-mac), an iPhone and the updated Mac exchanged 34 actions over direct Wi-Fi without reconnecting, including a pause of nearly two minutes between moves. [Full airplane-mode testing](docs/validation.md#required-physical-checks) remains open.

For a solo game, the optional opponent uses a small Rust search. It works offline from first launch. There are no model weights, accounts, servers or asset downloads. A human match never starts an AI search.

The default build uses NSH. To try the [SwiftUI comparison build](docs/swiftui.md) alongside it on an Apple silicon Mac, run `AEROBOARD_UI=swiftui PROFILE=release scripts/apple.sh mac run`. The apps have separate saves and share the Rust game and networking implementation. The physical results above cover NSH.

## Play

- For **Nearby**, turn on Wi-Fi, open Nearby on both devices and allow Local Network if prompted. Pick the name on the other screen. Compare all 12 verification characters in person before accepting on both devices. Cancel if any differ. The inviter starts as Black.
- To practice alone, choose Easy, Medium or Hard and tap **Play AI**. You start as Black.
- Tap a gold ring to place a disc. A dot marks the last move. Forced passes are automatic. The higher disc count wins when both players are out of moves.
- On Mac, click a target or use the arrow keys and Return. Return without a selection plays the first legal move. Escape goes back. Command-N starts an AI game. Command-R restarts an AI game or requests a rematch at game end. Rematches switch colors.
- Each move is saved automatically. **Resume** lists games with the newest first. If interrupted, open the same short game ID on both devices. If automatic recovery has stopped, tap **Reconnect**. **Continue vs AI** creates a separate Medium game after confirmation. The shared game stays intact. Reading an agreed final score is offline.

## Build and launch

Use an Apple silicon Mac with a current stable Rust toolchain, the full Xcode selected and the desired simulator runtime installed. The tested versions are in [validation](docs/validation.md). Cargo.lock pins the dependency graph. The first build needs the crates and SDKs. The app bundles its runtime resources.

```sh
rustup target add aarch64-apple-ios-sim aarch64-apple-ios
scripts/apple.sh mac run
xcrun simctl list devices available
# Set SIM_ID to the intended iPhone simulator UDID.
SIM_ID="$SIM_ID" scripts/apple.sh sim run
scripts/apple.sh device
```

Omit `run` to build only. For an optimized build set `PROFILE=release`. The script stages a standalone `AeroBoard.app` under `target/apple/{mac,sim,device}/{debug,release}` using the selected target and profile. It uses ad hoc signing on Mac and Simulator. Set `MAC_SIGN_IDENTITY` to an installed certificate name for a stable Mac identity. The builds target macOS 14+ and iPhone portrait on iOS 17+. See the test log for the OS versions exercised here.

### Install on a physical iPhone

Sign in to your developer team in Xcode. Connect the unlocked iPhone with a data cable, allow the accessory on Mac and trust the computer on iPhone. If necessary, enable Developer Mode under Settings → Privacy & Security on the phone, restart and confirm. Keep internet access for provisioning and the first launch.

For automatic development signing, set `TEAM_ID` to the team ID and `PHONE_UDID` to the intended phone's **hardwareProperties.udid** from the last column. The signing step lets Xcode register that device with the team, obtain an Apple Development certificate if needed and create or refresh the profile for `org.minifish.aeroboard`. Use only a phone you want registered.

```sh
xcrun devicectl list devices --columns hardwareProperties.udid
IOS_TEAM="$TEAM_ID" DEVICE_ID="$PHONE_UDID" PROFILE=release scripts/apple.sh device run
```

Omit `run` to sign without installing. The small [Xcode target](apple/Device.xcodeproj/project.pbxproj) packages the Cargo executable, the same iOS manifest and local icons. Its Debug configuration selects development signing even when the Rust binary is optimized. No upload to App Store Connect is involved.

For manual signing, use an existing Apple Development identity and a matching development profile covering the app and device. Set `PROFILE_PATH` to its absolute path and leave `IOS_TEAM` unset.

```sh
security find-identity -v -p codesigning
IOS_SIGN_IDENTITY="$IDENTITY" IOS_PROFILE="$PROFILE_PATH" DEVICE_ID="$PHONE_UDID" scripts/apple.sh device run
```

Keep credentials, profiles and device IDs out of Git. Without signing inputs the device command only cross-compiles and packages. Disconnect the cable before [checking Nearby on hardware](docs/validation.md#required-physical-checks).

## Verification

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Native UI tests. Use a dedicated simulator with no important data.
SIM_ID="$SIM_ID" scripts/test-ios.sh
scripts/test-mac.sh
scripts/test-mac.sh offline

# Opt-in network tests on macOS. These start Bonjour.
cargo run --locked --example probe
cargo test --locked --lib idle_session_and_path_changes -- --ignored --nocapture
cargo test --locked --test apple_peer -- --ignored --nocapture --test-threads=1
SIM_ID="$SIM_ID" scripts/test-ios.sh nearby
```

The test scripts build debug apps and use fresh save directories. The Mac test brings its window to the foreground and sends clicks and keys. Its optional `offline` mode runs that app under a network-denying profile on Macs with `sandbox-exec`. The simulator test records screenshots. Its Nearby run pairs the iPhone UI with a Mac game worker. Both match the visible codes before confirming. Leave the chosen test session undisturbed. No physical device is exercised by these commands.

## Code map

| Area | Implementation |
|---|---|
| Rules and AI | [Bitboards and checked actions](src/rules.rs), [bounded negamax](src/ai.rs). Easy uses depth 1 and 128 nodes, Medium 3 and 4,000, Hard 6 and 40,000. A completed iteration always wins over a partial one. |
| Games and saves | [Versioned replay and signed actions](src/game.rs), [atomic per-match files](src/store.rs). Keep save files private. Shared saves contain the local pairing key. |
| Nearby | [TLS verification](src/pairing.rs), [framing](src/framing.rs), [session protocol](src/protocol.rs), [Apple network adapter](src/nearby/). The [trust and recovery notes](docs/nearby.md) specify the canonical digest and limitations. |
| Application | [Game worker](src/app.rs), [NSH screens](src/ui.rs) and optional [SwiftUI screens](apple/SwiftUI/) with a [local Rust bridge](src/swiftui.rs). The [icon](apple/AppIcon.svg) is bundled as a local PNG asset. |

One Rust package keeps the engine, AI, wire protocol and persistence portable. Apple-only modules contain the radio, app worker and native UI. The default iPhone and Mac entry points use `AppSource::Rust` in NSH 0.10.0, with NSH default features off. The crate metadata records revision `292a3489fbffc1002c8f6b70df44212d704f5316`. NSH supplies the UIKit scene delegate and AppKit host. The optional build uses a SwiftUI scene and omits NSH. There is no embedded browser or JavaScript runtime.

The checked-in icon is ready to build. After changing the SVG, regenerate its 1024 px PNG with `rsvg-convert apple/AppIcon.svg --output=apple/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.

The travel palette and framed board draw on the AeroRoute design reference. AeroRoute remains a separate future game. This build implements only Reversi.
