# Build and validation

Use a Mac with full Xcode, Swift 6 and the desired simulator runtime. Run commands from the repository root. [Release archives](release.md#archive-and-verify) have separate signing and packaging checks.

## Build and launch

Open [AeroBoard.xcodeproj](../AeroBoard.xcodeproj), scheme **AeroBoard**, and run on Mac, iPhone or iPad. Its Test action on Mac runs the core suite. The equivalent [build script](../scripts/apple.sh) accepts `mac`, `sim` or `device`. Append `run` to install where needed and launch.

```sh
scripts/apple.sh mac
scripts/apple.sh sim
scripts/apple.sh device
```

The default is Debug. Use `PROFILE=release` for optimized builds. Output is `.build/apple/<platform>/<profile>/AeroBoard.app`. Mac uses ad hoc signing unless `MAC_SIGN_IDENTITY` specifies a local development identity. The generic simulator product covers both phone and tablet to avoid re-thinning the signed asset catalog when switching destinations.

Use `xcrun simctl list devices available`. Reuse the running iOS simulator. With none or several booted, set `SIM_ID` to the chosen simulator UDID. For example, `SIM_ID="$SIMULATOR_UDID" scripts/apple.sh sim run` boots that device if needed. Leave existing simulators and apps intact.

### Physical installation

Without signing arguments the device build goes under `.build/apple/unsigned/device/` and cannot be installed. For development, trust and unlock the device, enable Developer Mode as required and select your development team in Xcode. Preserve the team and [bundle ID](release.md#store-record) for upgrades. Back up [existing games](nearby.md#disk-format) privately.

Set `DEVICE_UDID` to the hardware UDID. Choose one of these commands. The first allows automatic provisioning and registration with Apple. The second uses a matching installed Apple Development identity and a local development profile covering both app and device.

```sh
PROFILE=release IOS_TEAM="$TEAM_ID" DEVICE_ID="$DEVICE_UDID" scripts/apple.sh device run

PROFILE=release IOS_SIGN_IDENTITY="$IDENTITY" IOS_PROFILE="$PROFILE_PATH" \
  DEVICE_ID="$DEVICE_UDID" scripts/apple.sh device run
```

## Core tests

```sh
xcrun swift-format lint --strict -r Sources Tests apple/UITests.swift Package.swift
swift build -j 2 -Xswiftc -warnings-as-errors
swift test -j 2
```

The default [SwiftPM suite](../Tests/AeroBoardCoreTests) works offline. For a focused run append `--filter ClassName/testMethod`. Check these invariants when changing the corresponding system.

| Area | Regression checks |
| --- | --- |
| Reversi | [RulesTests](../Tests/AeroBoardCoreTests/RulesTests.swift) compares both sides with an independent grid across 24 generated games. Check opening, edges, eight directions, illegal input, forced passes, early termination, draws, bounded repeatable self-play and cancellation. |
| Library | [Compatibility](../Tests/AeroBoardCoreTests/CompatibilityTests.swift), [import](../Tests/AeroBoardCoreTests/ImportTests.swift) and [experience](../Tests/AeroBoardCoreTests/ExperienceTests.swift) cover v1 keys, replay, conflicting writes, bad files, hidden games, pending finals and sound cues. |
| In-memory sessions | [Frames](../Tests/AeroBoardCoreTests/TransportTests.swift) and [protocol](../Tests/AeroBoardCoreTests/ProtocolTests.swift) exercise fragmentation, coalescing, invalid versions, authentication, bad turns, duplicates, lost receipts, failed saves, divergent histories and simultaneous rematches. |
| Fleet Duel | [FleetTests](../Tests/AeroBoardCoreTests/FleetTests.swift) covers bounds, overlaps, private placement, forged reports, recovery and a 71-shot final reveal. |
| AeroRoute | [Market](../Tests/AeroBoardCoreTests/RouteMarketTests.swift) and [history](../Tests/AeroBoardCoreTests/RouteHistoryTests.swift) cover exact shares, simultaneous competition, both endings, flying after a pass, invalid reveals, signed conflicts, Classic saves and a 62-round history. |

Run these opt-ins separately. The first uses real Bonjour and TLS with independent [clients](../Tests/AeroBoardCoreTests/Client.swift), temporary keys and stores on one Mac. Allow Local Network access. The filter includes NetworkTests, FleetNetworkTests and RouteNetworkTests. For the second, set `MATCHES_DIR` to a nonempty **Matches** directory. The test replays each game and reports counts without writing. Resolve simulator paths after the last installation.

```sh
AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests
AEROBOARD_VERIFY_LIBRARY="$MATCHES_DIR" swift test -j 2 --filter StoreTests/testExistingLibraryReadOnly
```

### Equal-policy checks

For [AeroRoute economics](aeroroute.md#settlement) run the seeded test policy at each group size. It weighs the player’s projected change and rivals’ mean loss. Wins are split among ties. The test asserts termination and that total scores plus fees equal twice the seated passenger count.

```sh
AEROBOARD_ROUTE_SAMPLES=3000 swift test -c release -j 2 --filter RouteRulesTests/testEqualPolicySimulations
```

| Players | Mean rounds | Airports per airline | All seated | All passed | Win share by seat |
| ---: | ---: | ---: | ---: | ---: | --- |
| 2 | 20.98 | 10.42 | 2,511 | 489 | 51.2%, 48.8% |
| 3 | 16.63 | 8.66 | 2,593 | 407 | 32.9%, 33.7%, 33.3% |
| 4 | 13.95 | 7.94 | 2,790 | 210 | 25.4%, 24.6%, 25.5%, 24.5% |

These results describe one test policy. The default uses 24 samples per size. `ClassicRouteTests/testStartingMarkets` uses its own fixed 24 samples and rotates offices. Neither sampler ships.

## UI tests

Run one argument at a time with [scripts/test-mac.sh](../scripts/test-mac.sh) or [scripts/test-ios.sh](../scripts/test-ios.sh), for example `scripts/test-ios.sh lobby`. Reuse one simulator as [above](#build-and-launch). Mac needs an unlocked desktop, permission for XCTest and an unobstructed test window. The [UI runner](../apple/UITests.swift) uses `org.minifish.aeroboard.testing` and per-test saves. [Peer tests](../Tests/AeroBoardCoreTests/PeerUITests.swift) coordinate through runner files and play through the production transport.

| Mac argument | iPhone or iPad argument | Check |
| --- | --- | --- |
| `offline` | No argument | Reversi controls, AI game, cold resume, shared board, rematch. Mac also checks pointer, keyboard and resizing. |
| `home` | `home` | Single taps at tab edges keep controls stationary. |
| `access` | `access` | Free Mac modes, mobile guest restrictions, privacy and purchase controls. |
| `experience` | `experience` | Chinese screens and simultaneous flight reports. Mobile also checks sound persistence, hiding and reopening games. |
| `import` | — | Cancel, import, retry, compare bytes and reopen after relaunch. |
| — | `checkout` | Hosted StoreKit tests, UI purchase, relaunch and refund of that transaction. |
| — | `lobby` | Free Reversi guest accepts AeroRoute. Compare both histories after round one. |
| — | `nearby` | Reverse invitation, three Reversi interruptions at move two, full game, rematch and separate AI copy. |
| `fleet` | `fleet` | Placement, shot selection, cold restart after four shots, verified results and rematch. |
| `route-local` | `route-local` | Private handoff, competition, unanimous pass and fresh map. |
| `route` | `route` | UI plus three clients, locked pass, inviter restart, guest loss, full coverage, final agreement, rematch and joining another group. |

Mac `offline`, `home` and `route-local` deny network access to the app process. Mobile `access`, mobile `experience` and the peer suites need local discovery. For just the hosted purchase cases use `scripts/test-ios.sh purchase` instead of `checkout`. Keep them sequential. The script primes the local catalog in a separate host launch. Only that host can inspect its transaction history. Use [TestFlight](release.md#review-and-distribution) for sandbox purchases.

## Physical checks

**Router-free operation remains unverified.** Neither simulator results, shared LAN games nor a process with networking denied can establish it. Use dedicated devices for clean installs. [Install the same build](#physical-installation) on every device. Follow airline and crew rules.

Record date, build, device models, OS, Local Network permission, airplane mode, Wi-Fi association, Bluetooth, cellular, cables, hotspot and internet state. Time discovery, pairing, interruption and recovery separately. Record observed failures, substitutions, final agreement and pending checks. Omit device IDs, live pairing codes and private saves.

1. **Offline.** Disable all radios before first launch. Check bundled help and policies, Easy and Hard restarts and a complete Medium game without a network prompt. Terminate midgame, resume and compare score, last move, legal moves, passes and result. Test touch, safe areas, larger text, VoiceOver, Reduce Motion and Mac keyboard and pointer input.
2. **Direct connection.** Put two physical iPhones in airplane mode, then enable Wi-Fi in Settings without joining a network. Use no router, hotspot, cable or internet. Repeat with an iPhone and Mac, leaving Mac Wi-Fi on but unassociated and disconnecting Ethernet, USB networking and Internet Sharing. Verify actual association on every device.
3. **Invitation and recovery.** Exercise permission denial and recovery, disabled Wi-Fi, a disappearing peer, refresh, crossed invites and decline. Enter from different games and follow [pairing](../README.md#play-together). Check that seated guests disappear. Leave the game idle for two minutes. In separate trials lock a device, terminate the app and disable Wi-Fi. Verify paused input, recovery on the original devices only and no duplicate actions. Complete a game, compare position codes and scores, rematch and leave. For Reversi, also test an upgraded save and the independent AI copy.
4. **Fleet Duel on both pairs.** Let the second player lock first. Interrupt during deployment, after firing and during final verification. Restore editable and locked fleets correctly. Check privacy in the app switcher and VoiceOver, one result per shot, mirrored hit totals, both revealed layouts and reversed first shot on rematch.
5. **iPad and Mac layouts.** Rotate iPad through all four orientations and resize wide to narrow. Keep all 64 Reversi squares visible. Play C4, resume on White’s turn, check opposite-facing scores and swap colors on rematch. Deploy on the right chart, aim on the left and rotate before firing. Preserve the aim and keep the wrong chart inactive.
6. **AeroRoute.** With radios off, have P1 fly Hong Kong–Bangkok. P2 should still see 91 waiting. Fly Bangkok–Kuala Lumpur as P2, quit before P3, resume and pass as P3. Expect 85 waiting and scores of $3, $1 and $0. Repeat Nearby separately with two, three and four devices, including a mixed group. Check distinct seats and hidden orders. Have everyone but one player pass. Wait, fly, then let a player who passed fly next round. Suspend a guest with a sealed choice and restart the inviter. Verify the group pauses and the choice survives. Exercise both endings, compare fees, fares, winners and digest, decline then unanimously accept a rematch. Check unchanged seat numbers and the prior result in **Other saves**. Finish a Classic save and verify the rematch uses rules 2.
7. **Sound.** On iPhone and iPad, test a Reversi capture, a Nearby Fleet Duel hit and a contested AeroRoute flight with sound on and off. Repeat with Silent Mode, headphones and other audio playing.

## Evidence

### Core and network

27 December 2026, source at `62e7c97`, Apple silicon Mac, macOS 27.2.1, Xcode 27.2, Swift 6.4.2. Strict lint passed. With warnings as errors and 3,000 route samples per group size, the release test suite passed 80 of 106 tests and skipped 26 opt-in cases. The [simulation table](#equal-policy-checks) matched the previous baseline. Fleet’s longest fixture used 25,499 framed bytes and 248 signed AeroRoute choices used 58,117 in this run.

The network filter reused that build with `--skip-build`. All 19 network cases passed in 98.2 s. Reversi agreed at 34–30 after 62 actions, Fleet after 19 shots and AeroRoute after 21, 17 and 14 rounds for two, three and four players. Six peer UI cases and the private-library check require separate runners or input. Local discovery worked. Radio settings were uncontrolled.

### App and packaging

21 December 2026, M4 MacBook Air with the same OS and toolchain. UI tests used the 1.1 sources before the version bump, still labeled 1.0 (12). Simulator and Mac clients shared host networking. Timings include XCTest.

- **iPhone 18 Pro simulator, iOS 27.2.** Local play, checkout, Chinese UI, sound preference, Resume and cross-game invitations passed. Reversi recovered in 2.04, 1.21 and 1.62 s from activation or Resume to peer agreement and finished 19–45 after 62 actions. Fleet agreed after 21 shots. Four airlines agreed on $2.67, $7.67, $7.67 and $15.
- **11-inch iPad Pro M5 simulator, iPadOS 27.2.** Shared Reversi passed all orientations and face-to-face scores. Fleet retained aim during rotation. The four-player group restored a sealed choice and matched the phone fixture. Long reports scrolled without moving the handoff button.
- **Mac.** Network-denied AI finished 10–54. Access, import, resizing, narrow Chinese reports, competition and both peer suites passed. Automation failures included a covered control and a permission timeout. Audio meters detected 13/13 signals. Physical audio remains pending.
- **Signed 1.1 (13) archives.** All 78 app inputs matched `0d12185` and the 27 December working tree. Signatures, dSYMs, architectures, entitlements, test exclusions, 519 Chinese entries, both policies and 13 WAVs passed. Internal TestFlight availability was observed for both platforms. On 27 December we rechecked the local archives only. Installation of those downloads remains unverified.

### Earlier device evidence

December 2026, iPhone 16 Pro on iOS 27.2.1 and M4 MacBook Air on macOS 27.2.1. Nearby worked with uncontrolled radio settings. These phone runs predate the shared lobby.

| Build | Observation |
| --- | --- |
| 2 | Both devices resumed a format 1 Reversi save at action 42, 30–12, after upgrading. No new pairing or rewrite was needed. |
| 3 and 9 | Fleet Duel finished 9–7 to Mac in 26 shots. Later a free TestFlight iPhone guest won 9–5 in 18 shots without a purchase prompt. |
| 5 and 8 | Classic completed 15 rounds at $408 and $518. Rules 2 seated all 91 in 20 rounds at $55.33 and $52.67. |
| 9 → 10, Mac only | TestFlight initially missed eight unsandboxed games. Manual import restored all eight, including six signed games. Repeating it found eight identical copies. |

Two earlier diagnostics still matter. On protocol 1 a direct path dropped eight times after 2.09–2.57 s idle. With a one-second heartbeat one connection lasted five minutes. On build 12 a temporary Mac sandbox receiver without incoming entitlement could not listen. With the entitlement one incoming invitation worked, then four searches timed out at 25 s. The cause and permission state were unresolved. The separate simulator-to-engine test passed.

For the original per-build measurements and submission receipts, run `git show 62e7c97:docs/validation.md`.
