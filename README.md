# AeroBoard

Play **AeroRoute** with two to four people, or **Reversi** and **Fleet Duel** with two, on iPhone, iPad and Mac. No account or internet connection is required. Reversi also supports two people sharing one screen or a solo game against a small offline computer opponent. AeroBoard uses Swift 6, SwiftUI and a single Apple peer-to-peer transport. Everything needed to play ships in the app.

**AeroRoute requires 0.5 on every participating device.** Native iPad support and same-device Reversi start in 0.4. Fleet Duel requires at least 0.3 on both devices. For Reversi, versions 0.2 through 0.5 share protocol 2 and can read the original version 1 games, including their signed histories and pairing keys. Version 0.1 used a different handshake. Read the [migration notes](#existing-games) before downgrading. See [validation](docs/validation.md) for the limits of the current physical-device evidence.

## Play

For a local game, select **Same device** in Reversi or AeroRoute, or **Play AI** in Reversi. Local games need no network permission. For a Nearby game, select the same game on every device, turn on Wi-Fi, choose **Nearby** and grant Local Network access. Invite the temporary name shown on the other screen. Compare all 12 characters in person and confirm on both screens. Decline if any differ. Each game has its own list of players.

All three games save automatically. Open **Resume** on the device you played on. For Nearby, choose the same four-character game on all devices. Leave the game open during an interruption. If recovery times out, choose **Reconnect**. A finished game opens offline. Choose **Rematch** while connected to rotate starting roles.

iPad and Mac share the same layouts. In a wide window the home screen places the game cover beside the play options, Reversi moves the scores beside the board, Fleet Duel shows both charts and AeroRoute places the flight map beside the planning controls. Turn the iPad upright or narrow the window to switch to a single column. Mac starts wide on first launch and can restore your previous window size.

### AeroRoute

- Choose **Same device** and a player count, or open **Nearby** on each of two to four devices. One person invites the others individually. Both people verify the pairing code each time. Compare the group code and player count, then the inviter taps **Start with … players**. Keep that device in the game.
- Find **You · P1** (or your own number) at the top left. The person symbol on the map marks your starting city. Your player number stays with you when a rematch rotates cities. The highest total assets after round 15 win.
- Tap a number to see how many people want to fly that route each round. **Open** charges once and sends one idle plane. It flies again every round. **Add plane** uses a spare you already own. **Buy plane** spends $5 and leaves the new plane idle until you assign it. Tap a city for nearby routes or use **•••** to move planes, close a route or upgrade a hub.
- Each group of three seats represents one plane. The route card shows ticket income less flight costs. From Singapore, try **Open** on the 6 to Bangkok. Three $2 tickets less one $2 flight give $4. Try **Add plane** for a projected $8, then **Undo** to compare. Estimates assume rivals keep their current flights. Your projected assets include all routes and one-time spending.
- Spend up to two actions and **Lock plan**. All Nearby players can plan at once. On one device, hand it to the next player before revealing their screen. Only locked plans are saved. Once everyone locks, all devices settle demand, connections and operating costs. Tap the score strip for a breakdown.
- Nearby results distinguish your player number from your finishing place. Saved Nearby games show your assets. Shared games show the leading total. Ties share victory. A rematch needs everyone's consent. See [rules and examples](docs/aeroroute.md) and [group recovery](docs/nearby.md#aeroroute-groups).
- On Mac use ⌘L for routes, ⇧⌘M for management, ⌘I for standings, ⌘Z to undo and ⌘Return to lock a plan.

### Fleet Duel

In a wide landscape window, **Targets** is on the left and **My fleet** on the right. Arrange ships on the right during deployment and aim on the left during combat. In portrait or a narrow window, use the two chart buttons. You can rotate with a shot selected before firing.

1. Hide three ships on a private 6×6 chart. The Flagship covers four squares, the Cutter three and the Scout two. Ships may touch. Drag a ship or select it and tap open water. Use **Rotate** to turn it or **Shuffle** for a new layout. Tap **Ready** when done. Neither player can fire until both fleets are locked.
2. The inviter fires first. On **Targets** tap a square, check the highlighted coordinate and tap **Fire**. You can change your aim before firing. Selecting an earlier shot shows its result and cancels the aim. Every shot passes the turn, including a hit. **My fleet** shows incoming shots.
3. A white dot is open water. Blue rings mean a ship is one square above, below, left or right, including damaged or sunk ships. A red cross marks a hit. Hit all nine ship squares first to win. Both devices check the original layouts and show the fleets at the end.
4. On Mac, use the arrows and Return to place or aim, R to rotate, S to shuffle and Space to fire. Escape goes back. The game is for two people on separate devices.

### Reversi

- **Same device** starts with Player 1 as Black. Take turns on the same board. The highlighted score shows the next player. **Rematch** switches colors after the game. On iPad, **Face to face** repeats the scores and turn at the opposite edge of the board. **Side by side** restores the single scoreboard.
- In Nearby the inviter plays Black. Choose **Play AI** for a solo game. Easy, Medium and Hard use deterministic search bounded to 128, 4,000 and 40,000 nodes respectively. Solo play never starts discovery.
- Tap or click a gold ring. A move must bracket opposing discs. All bracketed lines flip, passes are automatic and the game ends when neither side can move. On Mac use the arrows and Return, Escape to go back and ⌘R to restart or rematch. Starting a rematch swaps colors.
- In a paused Reversi match, **Continue vs AI** creates a separate Medium game. It cannot alter the human match.

## Build and launch

Use a Mac with full Xcode, Swift 6 and the desired iOS runtime. The minimum versions are iOS 17, iPadOS 17 and macOS 14. The tested host is an Apple silicon Mac. Open [AeroBoard.xcodeproj](AeroBoard.xcodeproj), select **AeroBoard**, choose a Mac, iPhone or iPad destination and run. Use the same scheme’s Test action on Mac for core tests. The **UITests** scheme is driven by the scripts below.

```sh
scripts/apple.sh mac run
xcrun simctl list devices available
SIM_ID="$SIM_ID" scripts/apple.sh sim run
scripts/apple.sh device
```

The simulator build includes both device families. Set `SIM_ID` to choose the simulator for installation and launch. Omit `run` to build only. The default is Debug. Use `PROFILE=release` for optimized builds. Apps are written to `.build/apple/<platform>/<profile>/AeroBoard.app`. An unsigned iOS build goes to `.build/apple/unsigned/device/<profile>/AeroBoard.app` and cannot be installed. The Mac script defaults to ad hoc signing. Set `MAC_SIGN_IDENTITY` to a local Apple Development identity for a signed build.

## Install on a physical iPhone or iPad

Connect and unlock the device, trust the Mac, enable Developer Mode if required and select your team in Xcode. The primary bundle ID is `org.minifish.aeroboard`. Use an identifier covered by your team. Keeping the original identifier and team preserves the upgrade path. Xcode can sign and run directly.

For command-line automatic provisioning set your team and the device hardware UDID. This option allows Xcode to contact Apple and register the device. For a fully local build use the second command with a valid development profile covering the app and device and a matching signing identity from the login keychain. Choose only one signing method.

```sh
PROFILE=release IOS_TEAM="$TEAM_ID" DEVICE_ID="$DEVICE_UDID" scripts/apple.sh device run

PROFILE=release IOS_SIGN_IDENTITY="$IDENTITY" IOS_PROFILE="$PROFILE_PATH" \
  DEVICE_ID="$DEVICE_UDID" scripts/apple.sh device run
```

Signing is a development step. The app does not need internet access to start a match. Keep certificates, private keys, provisioning profiles and device identifiers outside the repository.

## Existing games

The primary app uses `Library/Application Support/org.minifish.aeroboard/Matches` inside its home directory. Opening the library verifies existing games without rewriting them. The next accepted change to a version 1 Reversi game upgrades it to format 2. Fleet Duel uses format 3 with private deployment data per device. AeroRoute uses format 4 for its multiplayer ledger, including any locally sealed plan. Same-device Reversi games use the format 2 Reversi log with a new local opponent type. Builds before 0.4 cannot read these games. Keep the original files if a downgrade is planned. Never transfer your private save files to another player. Invalid saves stay untouched.

The earlier comparison app used its own identifier ending in `.swiftui` and its own container. The main app leaves it alone. There is one shipping target now. See [Nearby and saved matches](docs/nearby.md) for the wire format, key handling, checksums and recovery rules.

## Verification

Formatting, building and the default tests work offline. Local network checks require explicit opt-in. The Mac UI tests use the keyboard and pointer and may prompt for XCTest permission. The offline option starts the Reversi process under a network-denying sandbox. The fleet option pairs the Mac UI with a second engine client over Bonjour and TLS. Use `route-local` for pass and play. The `route` test has the UI invite three Swift clients, recover after a forced quit and finish a game. The app then accepts an invitation into a different group. The UI tests install a separate debug build ending in `.testing` and use a fresh save directory per test.

```sh
xcrun swift-format lint --strict -r Sources Tests apple/UITests.swift Package.swift
swift build -j 2 -Xswiftc -warnings-as-errors
swift test -j 2
AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests
scripts/test-mac.sh offline
scripts/test-mac.sh fleet
scripts/test-mac.sh route-local
scripts/test-mac.sh route
AEROBOARD_ROUTE_SAMPLES=3000 swift test -c release -j 2 --filter RouteRulesTests
```

Use a dedicated simulator for the iOS checks. Set `SIM_ID` to an existing test simulator or create one once with the command below. The example uses the iOS 27.2 runtime. Use `xcrun simctl list runtimes` to find a different installed runtime. The Nearby suites run additional players on the Mac and compare every saved history.

```sh
SIM_ID="$(xcrun simctl create 'AeroBoard Swift Test' \
  com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation \
  com.apple.CoreSimulator.SimRuntime.iOS-27-2)"
SIM_ID="$SIM_ID" scripts/test-ios.sh
SIM_ID="$SIM_ID" scripts/test-ios.sh nearby
SIM_ID="$SIM_ID" scripts/test-ios.sh fleet
SIM_ID="$SIM_ID" scripts/test-ios.sh route-local
SIM_ID="$SIM_ID" scripts/test-ios.sh route
xcrun simctl shutdown "$SIM_ID"
```

Repeat on a dedicated iPad simulator. The tests rotate the device during local play, aim and fleet review. Run one simulator at a time on memory-constrained hosts.

```sh
SIM_ID="$(xcrun simctl create 'AeroBoard iPad Tests' \
  com.apple.CoreSimulator.SimDeviceType.iPad-Air-11-inch-M4 \
  com.apple.CoreSimulator.SimRuntime.iOS-27-2)"
SIM_ID="$SIM_ID" scripts/test-ios.sh
SIM_ID="$SIM_ID" scripts/test-ios.sh fleet
SIM_ID="$SIM_ID" scripts/test-ios.sh route-local
SIM_ID="$SIM_ID" scripts/test-ios.sh route
SIM_ID="$SIM_ID" scripts/test-ios.sh nearby
xcrun simctl shutdown "$SIM_ID"
```

For a read-only compatibility check on a nonempty library, set `AEROBOARD_VERIFY_LIBRARY` to its Matches directory and run `swift test -j 2 --filter testExistingLibraryReadOnly`. The opt-in test reports counts. It never writes a game.

## Code map

| Location | Responsibility |
| --- | --- |
| [Sources/AeroBoard](Sources/AeroBoard) | SwiftUI views, main-actor observation, accessibility and input |
| [Reversi](Sources/AeroBoardCore/Reversi.swift) and [Search](Sources/AeroBoardCore/Search.swift) | Bitboards, legal moves and bounded negamax |
| [Fleet](Sources/AeroBoardCore/Fleet.swift) and [FleetMatch](Sources/AeroBoardCore/FleetMatch.swift) | Private deployment, shot results, proofs and signed public history |
| [AeroRoute](Sources/AeroBoardCore/AeroRoute.swift), [RouteMatch](Sources/AeroBoardCore/RouteMatch.swift) and [RouteRoom](Sources/AeroBoardCore/RouteRoom.swift) | Airline rules, sealed orders, verified group history and invitation lifecycle |
| [Engine](Sources/AeroBoardCore/Engine.swift) and [Screen](Sources/AeroBoardCore/Screen.swift) | Typed commands, game lifecycle and immutable snapshots |
| [Match](Sources/AeroBoardCore/Match.swift) and [Store](Sources/AeroBoardCore/Store.swift) | Signed histories, replay, atomic saves and migration |
| [Identity](Sources/AeroBoardCore/Identity.swift), [Radio](Sources/AeroBoardCore/Radio.swift) and [Protocol](Sources/AeroBoardCore/Protocol.swift) | Apple TLS, Bonjour, invitations, receipts and recovery |
| [Core tests](Tests/AeroBoardCoreTests) and [UI tests](apple/UITests.swift) | Rules, AI, storage, failures, paired clients and real controls |
| [Artwork](docs/artwork.md) | Bundled cover illustrations and original prompts |

The [original AeroRoute concept](docs/AeroRoute.pdf) inspired the map, economy and travel theme. The app contains these three games.
