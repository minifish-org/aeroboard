# AeroBoard validation

## What the evidence covers

The original device sessions below used **NSH**. The [SwiftUI comparison](#swiftui-comparison) has its own bundle ID, permissions and saves. Sharing the Rust transport does not transfer the hardware results between apps.

The rules, AI, persistence, TLS, two-peer recovery and native UI have been exercised locally. The cross-platform simulator run used an iOS simulator and a Mac worker on **one machine**. Neither that run, a shared LAN, nor the two-Mac-worker probe establishes router-free or airplane-mode operation. The physical checks below track that evidence separately.

Runs on 17 December 2026 used a MacBook Air (Mac16,12, Apple M4, 16 GB), macOS 27.2.1 (26B131), Xcode 27.2 (27B52), iOS SDK 27.2, simulator runtime 27.2 (24B8117), rustc and Cargo 1.100.1. The simulator used host networking. During the large simulator run the host had Wi-Fi on with the default IPv4 route over Wi-Fi, and Bluetooth on. The host's network settings were left unchanged. No Local Network prompt appeared in Play AI. Terminal discovery and simulator success cannot tell us the signed iPhone app's permission state.

## SwiftUI comparison

On 18 December 2026, the optional [SwiftUI build](swiftui.md) used the same Mac, Xcode and SDK, Swift 6.4.2 in Swift 6 language mode and an iPhone SE (3rd generation) simulator on iOS 27.2. The two apps use separate identifiers with no migration. Commands below set `AEROBOARD_UI=swiftui` only for this variant.

- The bridge tests passed with `cargo test --locked --no-default-features --features swiftui --lib`. The test drops the caller’s block, plays C4, checks the E3 reply, rejects a stale tap on a now-legal F2, reopens the same match and verifies callback release. Ambiguous labels yield no invite token.
- Formatting and Clippy passed with the default features and Clippy also passed with all features. `cargo test --workspace` passed 28 tests. `cargo test --locked --workspace --all-features` passed 30, including the same 28. Each invocation left the four opt-in network tests out. For iOS the native UI is compiled by Swift, so Rust linting used `IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo clippy --locked --lib --target "$TARGET" --no-default-features --features swiftui -- -D warnings` for both `aarch64-apple-ios` and `aarch64-apple-ios-sim`. The corresponding Cargo dependency tree contains no NSH package.
- `AEROBOARD_UI=swiftui SIM_ID="$SIM_ID" scripts/test-ios.sh` passed both UI cases on the SE. XCTest found exactly 64 squares and the four expected opening targets. It selected Hard and Easy, read the rules, restarted and checked separate saves. The Medium game survived termination after two moves, finished Black 7, White 57 and switched colors on rematch. The simulator used host networking.
- The first simulator inspection caught an empty cover even though the standalone JPEG was present. After switching to an explicit bundle URL, a fresh launch showed the complete art and both modes. The shared game code did not change for this fix.
- The first Nearby run finished Black 19, White 45 with identical signed histories, then failed at the **Continue vs AI** button during the rematch interruption. The UI had required recovery to time out before showing that choice. It now stops the search when the player chooses to make a copy, before the separate confirmation. The original 25-second test deadline was retained.
- The full rerun of `AEROBOARD_UI=swiftui SIM_ID="$SIM_ID" scripts/test-ios.sh nearby` passed. The simulator declined an invitation, invited the Mac worker, compared codes and resumed at action 2 after one background interruption and two terminations. The Mac measured 1.49, 7.26 and 7.04 seconds respectively from interruption to resumed play, including app launch and save selection when relevant. These are local test intervals under host load. They do not measure direct Wi-Fi latency. The second run also reached 62 actions, Black 19, White 45, with identical stored histories and confirmed digests. It switched sides, disconnected, created an independent AI game and read the original final result offline.
- All three opt-in Mac network tests passed. The longest gap over eight idle seconds was 999 ms. Two local workers resolved simultaneous invitations, resumed after suspension and restart, finished the same signed history, agreed to a rematch and restored the shared game independently of its AI branch.
- `AEROBOARD_UI=swiftui scripts/test-mac.sh offline` passed in 89.483 s after macOS automation authorization. The first attempt timed out before the test started. XCTest checked the same network-denied process at both ends. It clicked C4, used two Down presses and Return, checked the C5 reply, shrank the window and verified all four corners. Escape, Resume, keyboard play through Black 10, White 54 and Command-R with a color swap passed. An independent check also found 64 distinct accessible coordinates. The final harness omits Mac image attachments because XCTest returned display-sized images on this host. The gameplay assertions are unchanged.

### Packaging and installation

Both optimized SwiftUI bundles passed `codesign --verify --strict`. Their arm64 deployment targets were iOS 17 and macOS 14. The generic iOS Xcode packaging target also staged each variant with `CODE_SIGNING_ALLOWED=NO`. Both staged executables matched their inputs byte for byte. Only SwiftUI included the cover.

| Local optimized bundle | Existing NSH build | SwiftUI build |
|---|---:|---:|
| iPhone | 13,688,532 bytes (13.05 MiB) | 4,637,431 bytes (4.42 MiB) |
| Mac | 15,472,652 bytes (14.76 MiB) | 5,169,232 bytes (4.93 MiB) |

These totals sum regular files in the signed bundles, including the SwiftUI cover. They describe the builds on this Mac. They do not measure memory, App Store download size or a general overhead for either UI framework.

The existing development identity and wildcard provisioning profile covered the registered iPhone 16 Pro on iOS 27.2.1. The optimized comparison was installed over the local developer connection. After updating the build, `devicectl` confirmed both bundle IDs were installed and `device process launch --no-activate` returned a process ID for SwiftUI. This verifies signing and process launch. Foreground interaction, Local Network permission and radio settings were not observed on that phone for this build.

### Physical checks for the comparison

Keep the original app at Home. Open the comparison by its full name, AeroBoard SwiftUI. Start a new match with the other device. A saved game in the older app belongs to that app’s own pairing. Confirm both 12-character codes in person. Repeat the [physical checklist](#required-physical-checks) for a fresh all-radios-off game and for Nearby. Record which UI ran on each device, the permission prompts, radios, network association, interruption point, resumed position and both final scores. A simulator-to-Mac pass is local integration evidence only.

## First physical iPhone run

17 December 2026, Singapore time, MacBook Air as above and iPhone 16 Pro on iOS 27.2.1 (24B156). USB pairing initially showed Developer Mode disabled. After enabling it, restarting and confirming, the phone auto-locked during setup. CoreDevice reported error 12040 with underlying 10003. Unlocking the phone and keeping it awake until the developer services became available resolved the failure.

With the phone connected, `IOS_TEAM="$TEAM_ID" DEVICE_ID="$PHONE_UDID" PROFILE=release scripts/apple.sh device` registered the iPhone and obtained a development profile. The optimized bundle passed `codesign --verify --strict`. The embedded profile covered the device and signing certificate. The signed entitlements matched the app ID and team and allowed development debugging. The binary UUID matched the Cargo release executable. The signed bundle was 13,688,372 bytes. `xcrun devicectl device install app` and `xcrun devicectl device process launch` succeeded. Both the app inventory and the running process were checked on the phone at 23:33. The installed version was 0.1.0 (1).

The first Mac invitation was received by the debug build. The development-signed Mac release was open separately at Home. Network.framework reported the Mac browser ready at 23:33:55 and the incoming connection ready on `en0` at 23:34:28. Both endpoints confirmed pairing and the shared game was saved at 23:34:51. USB was still attached and Mac Wi-Fi was active with its default route on `en0`. Mac Bluetooth was on. These timestamps include human input time. This exchange establishes a working local connection only.

After the unused Mac window was closed and the cable disconnected, the phone played Black E6 at 23:36:02 and the Mac replied White F6 at 23:36:22. Both moves were signed and confirmed in the Mac save. The board showed 3–3 with Black to play. The established TCP flow still used `en0`. Unplugging alone did not test peer-to-peer Wi-Fi.

### Direct Wi-Fi and recovery

The phone user then confirmed Wi-Fi was enabled and the phone had stopped joining the home network. USB stayed disconnected. The Mac remained online over Wi-Fi. At 23:41:30 the saved match reconnected with its original score and turn. Network.framework logged a ready channel on `awdl0` and process-scoped `nettop` showed the established AeroBoard TCP connection on that interface. The Mac's default route stayed on `en0`. The connection was observed passively. The app uses the public Network.framework peer-to-peer option.

| Local time | Direct play on the same match | Result on Mac |
|---|---|---|
| 23:41:56–23:42:22 | Black F5, White D6, Black C3 | Five moves confirmed, 6–5 |
| 23:42:29–23:42:48 | White D3 | Six confirmed after recovery, 4–6 |
| 23:42:49–23:43:12 | Black E3, White F4 | Eight confirmed after recovery, 3–9 |

The Mac displayed Connected at move 8. A separate read-only `Store::load` of the real Mac save checked the checksum, both players' signatures, local key, legal replay and resulting digest. All eight actions were confirmed in order with Black next. Returning to Home left Resume available. No phone save or signing keys were copied into the repository.

**Original build.** Direct play stalled repeatedly. New TCP connections became ready at 23:41:53.993, 23:42:20.727, 23:42:47.936 and 23:43:12.047. The Mac's local save took about 19 seconds after D3 and 14 seconds after F4 to show confirmation. These include reconnection time. During radio changes, a 45-second search also expired and required Reconnect. Recovery kept the original history.

This was a short direct reconnection and move exchange. The initial invitation used the LAN. Local Network worked on both devices, but the initial authorization states and phone Bluetooth, cellular, airplane mode and hotspot settings were not independently recorded. A fresh invitation without shared infrastructure, a full offline match and the two-iPhone test remain open.

### Direct Wi-Fi stall investigation

The Mac's unified log from 23:41:30 to 23:44:41 shows eight drops during active play. The kernel recorded the peer-to-peer interface going idle after 2,090–2,573 ms without a transmission and 2,085–2,568 ms without a receive. Network.framework then reported no route and a viability change while TCP was still ready. Across those eight connections, 13.76–18.20 seconds elapsed between loss of the route and cancellation. The old app checked only connection state and I/O errors. Its six-second ping interval exceeded every observed idle interval. These measurements apply to this Mac and OS build.

| Mac time | What happened to the D3 move |
|---|---|
| 23:42:27.992 | The system disabled the idle link. The kernel reported 2,166 ms since transmit and 2,162 ms since receive. |
| 23:42:28.139 | Network.framework reported no route and changed viability. |
| 23:42:29.085 | TCP dropped output on the unavailable path and reported error 49. |
| 23:42:32.874, 35.882, 38.889 | Three more sends of the same size failed on that path. |
| 23:42:41.899 | The app cancelled the connection and restarted discovery. |
| 23:42:47.936 | A new connection became ready. The Mac save showed the sixth move confirmed at 23:42:48. |

The [updated heartbeat and recovery rules](nearby.md#keeping-an-active-session-responsive) use the public connection viability callback, the existing one-second timer and the existing ping and pong messages. They preserve authentication, action validation, persistence before acknowledgment and the version 1 wire format.

### Local retest, 17–18 December 2026

On the same Mac, a temporary comparison ran three pairs of Network.framework clients with separate keys and save directories. The old endpoint used the transport from `8560f32`. Each pair idled for 25 seconds after pairing, then replayed E6, F6, F5, D6, C3, D3, E3 and F4 five seconds apart. After one minute each pair had the same eight signed actions on both sides, eight confirmations and Black 3, White 9.

| Versions | Longest interval between incoming data callbacks on either side | Time from starting a local move through both confirmations |
|---|---:|---:|
| Original on both | 6.012 s | 62–96 ms |
| Original Black, updated White | 1.078 s | 64–86 ms |
| Updated on both | 1.023 s | 58–95 ms |

The receive interval includes heartbeats. The move times include persistence and polling approximately every 2 ms. All three pairs were on one machine with healthy connections. The comparison checks compatibility and traffic spacing. It cannot measure radio behavior on a physical link.

The repeatable `idle_session_and_path_changes` test saw a longest quiet interval of 1.001 s in eight idle seconds. It injected viability events for an unrelated link, a brief interruption and a sustained outage on the selected link. With C4 saved on only one side at interruption, the two players reopened their saves and agreed on exactly one confirmed action. The two-worker test separately completed suspension, termination, recovery, 64 actions with identical signed histories (19–45), rematch and recovery of the shared game independent of the AI copy in 10.32 s.

A second temporary experiment held the receiving worker after pairing while keeping TCP open. The sender saved and sent C4. In three trials per case, the original sender took 12.71–13.40 s to report interruption. The updated sender took 4.58–4.68 s without a path event and 0.49–0.67 s with an injected negative viability callback just after sending. These intervals end when recovery **starts**. Reopening the pair from disk took another 1.09–2.23 s locally. Each of the nine runs ended with exactly one signed action confirmed on both sides.

### Physical retest with the updated Mac

18 December, Singapore time. The release builds for Mac and iPhone passed strict development signature verification and matched the optimized Rust binary UUIDs. The iPhone build used the profile already provisioned for the original phone. Only the Mac was updated for this run. The same iPhone 16 Pro ran the original app.

The saved match reconnected over `awdl0` at 00:04:27.826. The Mac saved the phone's Black C5 at 00:04:29.942. After 34.66 s of thinking time, White C4 went from a pending save to a confirmed save in **44.2 ms** (00:05:04.599 to 00:05:04.643). The Mac showed 4–10 with Black to move. From 00:04:31 to 00:05:52, all 82 one-second `nettop` samples showed the same established direct TCP flow. Bytes received increased from 4,174 to 9,521 and bytes sent from 4,850 to 23,489. There was no reconnect in that interval.

Black B5 arrived at 00:07:01.983, **117.34 s** after C4 was confirmed. White B2 was confirmed in 109.9 ms and B1 in 114.3 ms. The player then operated both screens manually. The devices reached action 42 at 00:08:27.994, exchanging 34 more actions including four White passes. Through 00:09:28, the Mac's Network.framework log showed **one connection and no reconnects in five minutes**. Reloading the Mac save verified the players' signatures, legal replay, digest and all 42 confirmations. The score was Black 30, White 12, Black to play.

| Mac actions on this direct connection | Samples | Minimum | Median | Maximum |
|---|---:|---:|---:|---:|
| All White placements, actions 10–42 | 13 | 44 ms | 60 ms | 342 ms |
| Manually played White placements, actions 16–42 | 10 | 47 ms | 60 ms | 342 ms |
| Automatic White passes | 4 | 38 ms | 74 ms | 361 ms |

Each sample is the difference in file modification times for the same local action, first pending and then confirmed. A read-only observer sampled the Mac's atomic saves approximately every 3 ms and recorded the sequence, square, confirmation number and timing. This includes the peer's validation, save and reply. It excludes waiting for a player or UI automation to choose a square. The phone's tap-to-display latency was not measured. The Mac was still online. A full game under the specified airplane-mode conditions and a run with both physical apps updated remain open.

## Required physical checks

Use fresh test installs or dedicated test devices. Preserve existing games and saved network settings. Start with the [build and signing procedure](../README.md#install-on-a-physical-iphone). Record separate runs for each device pair. Follow applicable airline rules.

For a short iPhone–Mac smoke test, launch the signed apps, unplug USB and open Nearby on both. Make sure the phone has Wi-Fi on without joining a network and has no hotspot. Compare the 12 characters on both displays. The inviter can play C4 and the other player E3. Look for 3–3, Black to play and the same match and position on both devices. While connected, `nettop -n -m tcp -p "$(pgrep -x AeroBoard)" -L 1 -J interface,state,bytes_in,bytes_out` on the Mac shows the actual interface of the established connection when only one AeroBoard instance is running. A short exchange leaves the full interruption and radio checks below open.

To retest the stalls, resume the same game on both devices. Keep both boards in the foreground and leave them untouched for at least 60 seconds. Sample the command above with `-L 65 -s 1`. Check for a single established direct flow with increasing byte counts. Then alternate several moves with 5–25 seconds to think. Record the number of spontaneous reconnects, time from each tap until confirmation, and the final position on both devices. Time any deliberate interruption separately. Omit addresses, device identifiers and keys from shared logs.

| Scenario | Hardware and OS | Radio and permission conditions | Status |
|---|---|---|---|
| Fresh offline game | Physical iPhone | All radios off and no wired connection, first launch before granting any local-network access | Pending |
| Fresh offline game | Mac | All radios off and Ethernet disconnected | Pending. Only process-level network denial tested |
| Direct reconnection | iPhone 16 Pro and MacBook Air | USB unplugged, phone off home Wi-Fi, Mac online | Original build stalled. Updated Mac completed 34 further actions without reconnecting |
| Nearby | Two physical iPhones | Airplane mode, Wi-Fi manually re-enabled, no joined network, no hotspot or internet | Pending |
| Nearby | Physical iPhone and Mac | Same phone settings, Mac Wi-Fi on but unassociated, no Ethernet, hotspot, shared network or internet | Pending |

1. Record both models, OS builds, build identifier, Local Network permission before and after, Wi-Fi association, cellular, Bluetooth, hotspot, wired link and actual internet reachability. Record any system prerequisites. Do not assume a Bluetooth setting works. Note timing separately for launch, mutual discovery, invitation, acceptance and reconnect.
2. With **all radios off**, launch fresh. Play AI must offer four Black moves without prompting for network access. Complete a game, terminate and resume after a move, switch difficulties and rematch. Check labels and targets with VoiceOver, Reduce Motion and safe areas. On Mac use pointer, arrows and Return, resize and reopen.
3. Configure the first Nearby pair as in the table. Open Nearby on both devices and allow Local Network. Compare names. Invite, decline, invite again, cancel and try crossed invitations. Confirm only after matching **all 12 characters** on both displays. Verify refusal on mismatch and that no match starts after a one-sided confirmation.
4. Complete a game including a forced pass. Midway, lock one device, terminate the app and interrupt Wi-Fi in separate trials. Verify the other side pauses. Open the same game ID on both. Check that an unrelated player cannot resume it. Verify the same last move, board, turn, action count, displayed digest prefix and final score. Start a rematch and confirm colors switch. Separately, continue a paused game against AI and verify both original saves still reconnect.
5. Test denial and subsequent authorization in Privacy & Security → Local Network. Test Wi-Fi off, a player leaving discovery and both players reopening Nearby. Record exact messages, elapsed times, observed failures and recovery. Repeat the full sequence with iPhone and Mac. Record any unsupported combinations instead of inferring support from the simulator.

## Automated checks

The following commands ran from the repository root. Network tests are opt-in. The default suite does not browse or advertise.

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo test --locked --test reversi -- --nocapture
IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo clippy --locked --target aarch64-apple-ios --bin aeroboard -- -D warnings
IPHONEOS_DEPLOYMENT_TARGET=17.0 cargo clippy --locked --target aarch64-apple-ios-sim --bin aeroboard -- -D warnings
cargo run --locked --example probe
cargo test --locked --lib idle_session_and_path_changes -- --ignored --nocapture
cargo test --locked --test apple_peer -- --ignored --nocapture --test-threads=1
```

- All 28 default tests passed on macOS, including three new timing tests for heartbeat spacing, path changes and receipt deadlines. The four opt-in cases cover three Mac Network.framework tests and one simulator pairing test. Both iOS targets passed Clippy. The Cargo workspace commands used no package substitutions.
- On ARM64 Linux, all 21 portable tests passed with `cargo test --offline --locked --workspace` inside the official `rust:1.100.1-slim` container (arm64 digest `sha256:4e4881bdd28ccff20817061dbc2a2d40c1086887ef3a28f9255020012b9a241c`). Docker used `--network none`, two CPUs, a 1536 MiB limit, a read-only source mount and a staged crates.io cache. Without a populated cache use `cargo fetch --locked --target aarch64-unknown-linux-gnu` before disconnecting. The seven Apple-specific default tests cover network timing, worker lifecycle, the offline flow, ambiguous names and the final-score display.
- Rules tests cover the opening, rejected inputs, edge masks, simultaneous eight-way captures, passes, early termination and draws. An independent implementation walks rows, columns and diagonals for both colors on more than 4,000 reachable boards. A canonical SHA-256 fixture checks the opening, C4 and E3.
- Each AI played itself twice with its full production budget. Both logs and scores matched for each level. Easy took 63 actions and finished 9–55, Medium 60 and 23–41, Hard 62 and 34–29. Hard finished with an empty square. These cases measure determinism.
- Store tests reload after every action, including passes. They cover truncated, incompatible and forged saves, stale writers and separate AI copies. Worker tests reject stale taps and discard a cancelled search even when a resumed position has the same digest.
- A synthetic 120-action log with full-size signatures on every entry fits one recovery frame. The receiver decoded it in 4 KiB chunks. Legal replay is checked separately.
- TLS tests exchange fragmented records, require both private keys and reject impostors in either direction and changed reconnect pins. The message tests split and combine JSON frames and inject malformed input. In-memory peers test incompatible versions and opening positions, signatures, illegal turns, repeated and stale messages, lost receipts, a signed reply overtaking its receipt, a lost action, divergent signed histories, rematch contention and persistence failure before acknowledgment. A full recovery run compares signed histories and final scores.

### Apple packaging

Both the iPhone SE simulator and the packaged Mac app were launched again after moving Nearby above the optional solo controls. The Mac launch used the network denial below. A capture targeting only the AeroBoard window and a simulator screenshot verified the new button order. Full UI game timings below predate the home-screen reorder. The Mac test now asserts the score directly and omits desktop captures. Both updated XCTest targets built with `xcodebuild build-for-testing`.

```sh
scripts/apple.sh mac
SIM_ID="$SIM_ID" scripts/apple.sh sim run
scripts/apple.sh device
PROFILE=release scripts/apple.sh mac
PROFILE=release scripts/apple.sh device
```

The debug and release bundles have arm64 executables targeting macOS 14.0 and iOS 17.0. The simulator debug executable targets iOS Simulator 17.0. Checks used `xcrun vtool -show-build`, `xcrun lipo -archs`, `otool -L` and the bundled Info.plist files. They link Network and AppKit or UIKit. No direct WebKit or JavaScriptCore dependency was present. The exact Bonjour declaration was `_aeroboard._tcp`. The Mac and simulator builds passed `codesign --verify --strict` with ad hoc signatures. The commands above omit device signing inputs.

On 17 December Xcode obtained an Apple Development identity. A copy of the optimized Mac app signed with this identity passed strict verification. The iPhone packaging target built twice with `CODE_SIGNING_ALLOWED=NO` against the generic iOS destination. Its binary was byte-identical to the Cargo release executable and all 19 existing manifest entries matched the standalone iPhone bundle. The initial automatic provisioning attempt without a connected phone reported no registered devices on the team. A development identity alone cannot install the app.

Summing regular file sizes in each optimized app gave 13,636,880 bytes (13.01 MiB) for iPhone and 15,454,332 bytes (14.74 MiB) for Mac. These are complete uncompressed bundle sizes before iPhone signing. They do not measure runtime memory. The solo opponent uses CPU search with fixed budgets and ships no model files.

### Process-scoped offline run

On the test Mac, `sandbox-exec` denied a loopback bind with EPERM. The worker test under the same policy passed in 10.38 s and again in 10.50 s, starting from an empty directory, reopening from disk, finishing 7–57 and rematching. The packaged debug Mac app also opened a 548 × 780 pt window with no open internet sockets in a separate fresh profile under this policy. Sampled CPU time went from 0.97 s at 8 s elapsed to 1.02 s at 39 s. This short sample measures idle behavior only. The host retained its radios.

`scripts/test-mac.sh offline` ran the entire Mac UI test under the policy in 109.117 s. The script launched the app with a fresh profile. XCTest verified the restricted process ID before play and after the rematch. The two mode-0600 files recorded 65 actions at 10–54 and one action at 4–1. The final capture was occluded by another window, so the run's captures were discarded. The process checks and saved scores are the evidence for this run.

```sh
mkdir -p target/apple
printf '%s\n' '(version 1) (allow default) (deny network*)' > target/apple/offline.sb
MACOSX_DEPLOYMENT_TARGET=14.0 \
CARGO_TARGET_AARCH64_APPLE_DARWIN_RUNNER="/usr/bin/sandbox-exec -f $PWD/target/apple/offline.sb" \
cargo test --locked --test offline -v
scripts/apple.sh mac
AEROBOARD_SAVES="$(mktemp -d)" /usr/bin/sandbox-exec -f "$PWD/target/apple/offline.sb" \
  target/apple/mac/debug/AeroBoard.app/Contents/MacOS/AeroBoard
```

The save override is compiled only in debug builds. Use a checkout without spaces for the Cargo runner command. This command uses the macOS test host's sandbox utility. It is not part of the app.

### Native and network measurements

- The initial `probe` found both Bonjour instances at 991 ms from process start. Matching TLS channel codes arrived at 1.018 s and invite, accept, ping and pong finished at 1.019 s. A repeat discovered both at 973 ms and finished at 990 ms. Both radios lived in one process.
- Two Mac workers with separate profiles resolved crossed invitations, suspended at action 6, restarted a worker at 12 and finished with identical signed histories after 64 actions, Black 19 and White 45. The first run including a color-swapped rematch took 8.73 s. A separate test declined, cancelled, rejected a stale code and observed a peer disappearing. Neither test selected an unrelated nearby participant.
- In a further run, the first game and rematch took 12.56 s. After Black played D3, White disconnected, made an AI copy and played against it. Both players then rejoined the original board and played a different White move. The copy's digest stayed unchanged. The two human histories agreed again at 14.07 s.
- In the iPhone SE (3rd generation) simulator, 375 × 667 pt, the expanded offline run took 89.783 s for two tests. It checked the help screen, Hard and Easy selection, restart, 64 accessible squares, four visible corners and the precise opening. Tapping C4 yielded the Medium AI's E3 for 3–3. A cold relaunch and Resume restored the position. Real NSH taps played to 7–57, then Rematch yielded three White replies.
- The same two tests passed on an iPhone 18 Pro Max simulator at 440 × 956 pt in 203.561 s. The home, opening and rematch screenshots show the layout clear of the system status and gesture areas. These are XCTest durations including automation delays.
- The expanded SE-to-Mac run took 93.70 s including XCTest startup. The simulator declined a Mac invitation, invited back, matched both codes and played C4. The pair recovered at action 2 after one background transition and two terminations. The measured recovery intervals were approximately 1.12, 6.86 and 7.05 s including app return. Both connection directions succeeded. The game reached 62 actions and 19–45 at 66.13 s after the Mac worker started. The UI compared both scores, agreed to rematch, handled disconnect and confirmed two shared games plus an independent Medium AI copy. The completed shared game reopened offline.
- On 18 December the same SE simulator test with both endpoints updated passed in 286.93 s including XCTest startup. The Mac worker observed three planned interruptions and resumed the same position after 2.17, 14.41 and 15.33 s, including the simulator's return or relaunch and selection of Resume. Both sides finished at 19–45 in 62 actions and their complete signed histories and confirmed digests matched. The end-to-end timings for deliberate app termination include time outside the game.
- The Pro Max simulator and Mac completed the same sequence in 108.17 s. The Mac observed the first invitation declined at 3.80 s and a verified connection at 6.71 s from worker startup. Recovery took 2.03, 7.63 and 7.03 s. All three returns matched the pre-interruption stamp at action 2 and the same visible legal moves. Both ended at 19–45 after 62 actions at 68.20 s. After the rematch began, the test reopened both original files, validated each independently and compared the full signed histories and confirmed digests. They matched.
- The Mac UI test took 65.432 s. A pointer click on C4 and two Down keys followed by Return produced F3 and a C5 reply for 3–5. It resized from a 548 × 780 pt window to 396 × 633 pt, checked all corners, used Escape and Resume, played to 10–54 in 65 actions and used Command-R to start a separate game.

## Reproduce the UI runs

```sh
scripts/test-mac.sh
scripts/test-mac.sh offline
xcrun simctl list devicetypes
xcrun simctl list runtimes
# Select the corresponding installed runtime. Example from this validation.
SIM_ID="$(xcrun simctl create 'AeroBoard Small' com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation com.apple.CoreSimulator.SimRuntime.iOS-27-2)"
SIM_ID="$SIM_ID" scripts/test-ios.sh
SIM_ID="$SIM_ID" scripts/test-ios.sh nearby
xcrun simctl shutdown "$SIM_ID"
# Repeat with com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro-Max.
```

The native test project contains only the XCTest runner. The Mac script uses the built app URL. The simulator script installs the built Rust executable and selects the app by bundle ID. Tests use fresh per-run save folders. The two Nearby test runners exchange observed names, pairing codes, final score and test sequencing signals in a temporary directory owned by XCTest. The app has no test transport or verification bypass. Authentication, signed actions, persistence and recovery all travel through production paths. Results go under `target/apple/{UITests,MacUITests}/Logs/Test`. The simulator tests include named screenshots. Open the desired `.xcresult` in Xcode or use `xcrun xcresulttool export attachments --path "$RESULT" --output-path "$OUTPUT"`.

## Failures found and corrections

- An implicit NSH Mac root started without a window. An explicit desktop window fixed it. Installing before boot caused CoreSimulator error 405. The simulator scripts now wait for boot.
- Launching a network-restricted child from inside the XCTest runner failed with “Operation not permitted”. The offline script now starts the app under that policy before attaching the runner.
- XCTest stalled in preparation before launching AeroBoard on the first large-simulator run. Restarting that dedicated simulator cleared the stall. Both tests then ran to completion.
- A first Pro Max Nearby test failed an XCTest background-state assertion and stalled in asynchronous teardown. The Mac had observed a disconnect and stopped searching after its 45-second window. The test now waits for the Mac to observe each interruption, checks recovery of the same stamp after returning and terminates the tested app in the test body. The product's reconnect timeout was unchanged.
- A double-digit score wrapped the player label on the first SE screenshot. Reduced card padding and a single-line name fixed it. Mac automation initially checked a window while it was occluded. NSH reported background and correctly suspended play. The test now brings its window forward before waiting for a turn.
- On a repeated worker restart, one peer stopped dialing before the other browser caught up. Reconnect now retains the advertisement and retries early failures within the same bounded window. Eight consecutive two-worker runs then completed in 8.67–12.89 s.
- A trial of the extra Network.framework local-only listener option caused Mac-to-simulator connection resets despite successful Bonjour discovery. The reverse direction worked. A Mac-first invitation reproduced it. Removing just this option allowed the same invitation and both reconnect directions to succeed. The final app uses `local.` Bonjour scope, the default inbound listener scope and mutual TLS verification on all targets. See [trust model](nearby.md).
- Duplicating the last move while a rematch offer was pending produced “Unexpected message for this match” in the in-memory test. The previous game now continues to validate and acknowledge retries until both players accept the new one. The same regression test passed after this change.

## Dependency review

`cargo audit` scanned 251 locked dependencies with the RustSec database. It reported one informational [unmaintained chrono advisory](https://rustsec.org/advisories/RUSTSEC-2026-0543.html). Both `cargo tree --locked -i chrono` and `cargo tree --locked --target aarch64-apple-ios -i chrono` traced version 0.4.46 to `nsh-base` 0.10.0. It is a required dependency there even with default features off. AeroBoard does not use the NSH calendar, date picker or time field. The upstream advisory lists no patched version. Recheck on the next NSH update.
