# AeroBoard

Repository `minifish-org/aeroboard`

Use `rg` and targeted file reads for code discovery.

AeroBoard is an offline-first collection of turn-based tabletop games for travelers. Support iPhone, iPad and Mac with the same SwiftUI app. Two to four nearby passengers should be able to play together without accounts, a router, a hotspot, or a backend. A solo passenger should be able to launch a fresh install without internet and immediately play Reversi against a local AI.

## Product scope

The lineup is limited to three games. Keep **Reversi** and **Fleet Duel** (海战棋) as two-player games. Support two, three and four human players in **AeroRoute** (航线争夺战). Prioritize playing together. The lightweight offline AI and separate AI continuation belong to Reversi only. Inspect existing code, preserve unrelated work and keep the app runnable after each change.

1. Use the shared SwiftUI app target in `AeroBoard.xcodeproj`. Keep development signing, builds and launch reproducible for iPhone, iPad and Mac.
2. Verify deterministic Reversi, lightweight local play, save replay and resume independently of networking.
3. Verify discovery, invitation, mutual authentication and bidirectional messaging with independent clients of the production Swift engine. Keep a single Apple transport.
4. Exercise all three games through SwiftUI, including interruption, reconnection, rematch and Reversi’s separate AI continuation.
5. Record measured results, limitations and reproduction steps. Continue independent work if hardware or signing is unavailable and mark physical checks pending.

AeroRoute is the original airline strategy game in AeroBoard. Keep it separate from the product name. Use `docs/AeroRoute.pdf` as visual inspiration and a design reference. See `docs/aeroroute.md` for playable rules. The PDF records early concepts. The three-game lineup here supersedes its list. Keep other games, generic plugin systems, groups larger than four and non-Apple backends out of scope.

## Access and distribution

- All three games are permanently free on Mac. Compile StoreKit and purchase UI for iOS and iPadOS only. Keep Reversi free in every mode.
- On iPhone and iPad one non-consumable (`org.minifish.aeroboard.full`) unlocks sending Fleet Duel and AeroRoute invitations and starting same-device AeroRoute. Show the App Store’s localized price. Provide Restore purchases. Never store a permanent boolean or grant access from an unverified transaction.
- One Mac or one unlocked mobile device can invite the whole table. A free guest can accept, play, resume, reconnect and vote on a rematch with the same group. Never send receipts, Apple Account data or an unlock across Nearby. Enforce access in the engine as well as the controls. Preserve old saves.
- Keep the catalog in the Purchases test scheme and isolated test bundle. Release archives must contain no test catalog, role switch, test transactions or signing material from a developer’s machine. Keep the privacy policy accessible offline. See [release checks](docs/release.md).
- The code is Apache-2.0. Keep the [artwork and name exclusions](RIGHTS.md) and original Git history intact.

## Engineering boundaries

- Use Swift 6 throughout the product and tests. Target iOS 17+, iPadOS 17+ and macOS 14+. Keep the native SwiftUI views in `Sources/AeroBoard` and the game, search, persistence and networking in `Sources/AeroBoardCore`. Keep scripts limited to building, signing, launching and running tests.
- Keep the rules and AI independent of SwiftUI and networking. Use small Swift value types, Codable, CryptoKit, Security and Network.framework. Prefer the SDK and standard library. Avoid dependencies and new targets without a concrete need.
- Swift Package Manager runs the core tests. Xcode builds the same core sources in the app. Keep one implementation, one app bundle identifier for normal builds and an isolated identifier for UI tests. Document actual commands in README.md. Keep signing credentials, device identifiers, test artifacts and user saves out of Git.
- Keep views and observation on the main actor. Send immutable screen values and typed commands. Serialize game mutations, I/O and networking off the UI thread. Run cancellable search on immutable board copies. Document callback lifetime, isolation, ownership and cancellation. Verify framework APIs against the SDK.
- No WebView, JavaScript runtime, game engine, hosted services, telemetry, remote fonts, model downloads or online activation. Bundle all runtime assets. No BLE, Mesh or internet relay fallback.

## Reversi and AI

- Represent the 8×8 board with two disjoint `UInt64` bitboards. Document coordinate mapping. Black starts with D5/E4, white with D4/E5. Black's initial legal moves are C4, D3, E6 and F5.
- Expose a small pure rules API for legal moves, applying a move, passing, scoring and termination. Validate every action through this API regardless of source. Reject illegal input without changing state.
- Capture every bracketed run in all eight directions. Mask board edges. Pass only when no move is legal for the current side. End when neither side can move, even with empty squares. Count discs and support draws.
- Use bounded minimax or negamax with alpha-beta pruning. Start with mobility, corners and terminal disc difference. Use deterministic tie-breaking and fixed search depth in tests. Support easy, medium and hard through search budgets. Cancel stale work on restart, suspension or navigation. Ignore results for a superseded position.
- Save a versioned initial state and ordered action log, including forced passes. Persist accepted moves atomically. Restore by replaying legal actions and verify the final state. Preserve valid version 1 saves, signatures and pairing identities. Upgrade only on a successful change. Handle incompatible or damaged saves without silently overwriting them.

## Fleet Duel

- Two people use separate devices. Reuse the shared Nearby lobby, Bonjour service, TLS transport, explicit code comparison, invitations, reconnection and rematch flow. Keep Fleet Duel messages and saves game-specific. Do not offer an AI player or an AI branch.
- Each player privately arranges three straight ships of lengths 4, 3 and 2 on a 6×6 sea. Allow shuffle, reposition and rotation. Lock both fleets before any shot. Alternate shots even after a hit. A missed shot next to any ship segment horizontally or vertically makes a ripple. Finish by sinking all three ships.
- Keep the identity key local at all times. Keep the private layout and opening secret local until final verification. Send salted commitments before play, prove only the targeted square and verify both layouts at the end. Recover signed public history separately from private placement. Keep unopened enemy squares out of screen snapshots and accessibility labels during play.
- Exercise overlapping ships, edge cases, stale input, privacy, forged results, disconnects during placement, shooting and final checks, recovery from disk, final agreement and alternating first player on rematch.

## Player experience

- Home offers all three games, Nearby and Resume when available. Reversi and AeroRoute also offer Same device. Only Reversi offers Play AI. Local modes must never start discovery or prompt for network permission.
- In same-device Reversi, both players can place their color on one board. Save the active player, honor forced passes, restore by replay and swap player colors on completed rematches. Keep this mode independent of AI work, Nearby keys, messages and branching.
- Build a universal iOS app. Keep iPhone in portrait and support all four orientations on iPad. Share layouts between iPad and Mac using the actual window dimensions. Start Mac in a wide window. Show Targets and My fleet side by side in wide windows, with only the appropriate chart interactive. Keep both charts and private placement correct across rotations and resizing. Allow a face-to-face Reversi score display when players sit at opposite edges of an iPad.
- Keep all 64 Reversi squares visible and easy to tap. Show turn, score, legal targets, last move and pass or final result. Provide a rematch. Distinguish players with labels and shapes as well as color.
- Respect safe areas, reduced motion, accessibility labels and desktop resizing. Support touch on iPhone and iPad, plus pointer and keyboard input on Mac. Avoid continuous rendering while idle.
- All three games open one Nearby lobby. Home selection defaults the outgoing invitation. Changing that choice preserves the live search. A waiting player can accept any supported game, including a free guest joining a paid game. Show the actual game, inviter and pairing code before explicit accept/decline. Keep recovery, active groups and incompatible discovery versions out of the candidate list. Handle simultaneous invites, duplicate names, cancellation, permission denial, disabled Wi-Fi and disappearing peers. Never require manual IP entry or a visible host role.
- Pause on disconnect. Offer resume in every game and an explicit local AI continuation as a separate save for Reversi. Never silently replace a human opponent or merge an AI branch into a shared match.

## Nearby networking

- Use Apple Network.framework with Bonjour discovery and peer-to-peer Wi-Fi enabled on browsing, listening and connection parameters where applicable. Use public APIs only. Do not manipulate AWDL or call AirDrop. A listener is a transport role. Neither player owns authoritative game state.
- Declare the exact Bonjour service type and a clear local network usage description in app configuration. Advertise only during explicit Nearby activity. Stop browsing and advertising when unnecessary. Use ephemeral peer identifiers and avoid broadcasting personal information.
- Use TLS over TCP with an authenticated peer identity. Use an established pairing mechanism with explicit user verification for unknown peers. Bind reconnects to the verified opponent. Never accept arbitrary certificates or treat display names as identities. Document the trust model.
- Use bounded length-prefixed Codable JSON frames. Handle partial reads, coalesced frames, timeouts, unknown versions and malformed messages. Agree on protocol version, rules version, match ID, colors, starting state and a deterministic tie-break for duplicate connections.
- Exchange actions with match ID, sequence number, player, game-specific action and state digest. Define exactly which state the digest covers and use a stable canonical encoding and digest algorithm. Both peers validate turn, legality, sequence and resulting digest before committing. A digest checks consistency, not identity.
- Acknowledge accepted actions. Duplicate delivery must be idempotent. On reconnect compare confirmed history, replay a missing legal suffix and verify agreement. On divergent histories pause and surface a recovery choice. Never silently overwrite or blindly trust a remote snapshot.
- Treat suspension and termination as normal. Save before acknowledging, stop unnecessary work and reconnect on return. Do not depend on continuous background execution.

## Verification and delivery

Run relevant checks on a Mac with Xcode. Start with the following and record any substitutions. The network test explicitly opts into local discovery. Follow the UI test procedures in README.md for app changes. Reuse a running iPhone or iPad simulator by default. Keep test saves separate using the test bundle and its per-test directory. Leave existing simulators and other apps intact.

```sh
xcrun swift-format lint --strict -r Sources Tests apple/UITests.swift Package.swift
swift build -j 2 -Xswiftc -warnings-as-errors
swift test -j 2
AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests
scripts/apple.sh mac
scripts/apple.sh sim
scripts/apple.sh device
scripts/test-mac.sh access
scripts/test-mac.sh home
scripts/test-mac.sh import
scripts/test-mac.sh fleet
scripts/test-mac.sh route-local
scripts/test-mac.sh route
scripts/test-ios.sh access
scripts/test-ios.sh checkout
scripts/test-ios.sh home
scripts/test-ios.sh lobby
scripts/test-ios.sh nearby
scripts/test-ios.sh fleet
scripts/test-ios.sh route-local
scripts/test-ios.sh route
```

- Test initial moves, edge wraparound, multi-direction captures, invalid moves, forced passes, early termination, draws, deterministic replay and save round trips. Compare bitboard moves against a simple independent test implementation on generated reachable positions.
- Run AI self-play with bounded budgets. Assert legal moves, disjoint bitboards, termination and repeatable outcomes under deterministic settings.
- Test two peers over an in-memory transport. Inject fragmented frames, duplicates, stale actions, invalid turns, dropped acknowledgments, simultaneous invites, incompatible versions, reconnects and divergent histories. Assert identical histories and final scores after recovery.
- Exercise shared Reversi and Fleet Duel in portrait and landscape on an iPad simulator, including mid-game rotation. Recheck iPhone controls and Mac window resizing.
- Verify a fresh offline launch and a full AI match with every radio disabled. Check app termination and resume. Verify iPhone, iPad and Mac layouts and controls.
- For the decisive Nearby test use two physical iPhones in airplane mode with Wi-Fi manually enabled, no joined network, no hotspot and no internet. Record Bluetooth state and any system prerequisites. Test discovery, invitation, a full game, interruption, reconnect and identical final scores. Repeat iPhone to Mac without shared infrastructure. Follow applicable airline rules.
- Record device models, OS versions, permission state, radio settings, timings and observed failures in docs/validation.md. Simulator, loopback and shared-LAN success do not establish router-free discovery. Keep unsupported configurations explicit.
- At handoff summarize changes, executed checks, remaining device tests and the next reproducible action. Never claim airplane-mode compatibility until demonstrated on physical devices.

## AeroRoute

- Keep the 12 cities and 16 links in `docs/aeroroute.md`. Rules 2 starts everyone at Hong Kong. Two to four human airlines privately send one plane or explicitly pass per round. Never bank planes or infer a pass from silence. Same device uses a handoff screen and no radio. Nearby uses one verified connection per invited player, a fixed roster and local replay on every device.
- Validate every choice on the same settled map. With waiting passengers either endpoint can be built, including both on one flight. Charge each company once per new airport. On a full route allow only a first entry by an airline already at both endpoints. Share the current direct fares in proportion to planes, then subtract airport fees once. Keep exact shares and round only for display. End after resolving all choices when everyone passes or nobody is waiting.
- Start new games and unanimous rematches under rules 2. Keep rules 1 only to resume and verify existing games. Preserve the previous result and player numbers on rematch. Never mix different rules in a history. Keep the map, forecast and scoring consistent. Run equal-policy simulations when changing the economics.
- Persist each signed commitment before sending. Reveal plans only when all commitments are present. Never let a relay supply an authoritative board, change another player's order or replace a missing player. Pause the group on interruption and restore verified history. Test both endings, rejoining after a pass, exact shares, simultaneous competition, long histories and classic saves.
- Test all group sizes, duplicate and conflicting messages, invalid or premature reveals, link loss, inviter restart, end-of-game agreement and rematch. Test the app against three independent clients. Record physical three- and four-device checks separately from simulator or same-Mac evidence.
