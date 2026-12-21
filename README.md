# AeroBoard

Three tabletop games for iPhone, iPad and Mac. Play with the people next to you over local Wi-Fi or pass a device around. No game account, server or internet connection is needed to play.

[Get help](SUPPORT.md) · [Privacy policy](apple/Privacy.txt) · [Build from source](#build-and-launch) · [Release checklist](docs/release.md)

| Game | Players | Free on iPhone and iPad | Full game on iPhone and iPad · Free on Mac |
| --- | --- | --- | --- |
| Reversi | 1–2 | Offline AI, same device and Nearby | All modes |
| Fleet Duel | 2 | Join an invitation | Invite or join on separate devices |
| AeroRoute | 2–4 | Join an invitation | Invite, join or play on one device |

**One person can invite everyone.** A Mac includes all three games, permanently free. On iPhone and iPad one non-consumable purchase unlocks both additional games. Friends can join a Mac or an unlocked mobile device for free, finish the game, reconnect and play a rematch together. No subscription.

To buy or restore on iPhone or iPad, open **Fleet Duel** or **AeroRoute**, choose **Unlock both games**, then choose **Buy once** or **Restore purchases**. Use the same Apple Account when restoring. Initial purchase and explicit restore require the App Store. Reversi, guest play and reopening saved games do not wait for the store.

**Use 1.0 (11) or later on every device for the shared Nearby lobby.** TestFlight 1.0 (10) and earlier use separate searches. Saved matches keep their existing recovery protocol. Native iPad support and same-device Reversi start in 0.4. Reversi versions 0.2 through 1.1 share protocol 2 and can read the original version 1 games, including their signed histories and pairing keys. Version 0.1 used a different handshake. Read the [migration notes](#existing-games) before downgrading. See [validation](docs/validation.md) for the limits of the current physical-device evidence.

## Play

For a local game, select **Same device** in Reversi or AeroRoute, or **Play AI** in Reversi. Local games need no network permission.

To play on separate devices, turn on Wi-Fi, open **Nearby** from any game and allow Local Network access. Keep the lobby open. The person inviting chooses the game and selects a friend's temporary name. The game selected on Home is the default for outgoing invitations. For example, a friend waiting in **Reversi → Nearby** can accept an **AeroRoute** invitation for free. Check the game and all 12 code characters in person. Confirm on both screens or decline if anything differs.

All three games save automatically. **Resume** appears when there is a game to continue. It opens a single game directly or lists up to three recent games, newest first. Only the latest game in each local mode counts. Nearby games and AI copies count separately. A final result awaiting confirmation still counts as unfinished.

The archive button hides a game from **Resume** on this device. Under **Options → Manage saved games → Other saves**, you can reopen a hidden game, choose an older board or check a result. Hiding a game leaves its file intact.

For Nearby, keep the same four-character game open on all the original devices. Choose **Reconnect** if recovery times out. Use the information button to compare position codes when available. A finished game opens offline. Choose **Rematch** while connected to play another game.

The app follows the system language preference for English or Simplified Chinese. **Options → Sound effects** controls the short action sounds for all games. Sound starts on and the setting persists on this device. iPhone and iPad respect Silent Mode.

iPad and Mac share the same layouts. In a wide window the home screen places the game cover beside the play options, Reversi moves the scores beside the board, Fleet Duel shows both charts and AeroRoute places the flight map beside the planning controls. Turn the iPad upright or narrow the window to switch to a single column. Mac starts wide on first launch and can restore your previous window size.

### AeroRoute

- Choose **Same device** and a player count, or open **Nearby** on each of two to four devices. One person invites the others individually to AeroRoute. Both people verify the pairing code each time. Compare the group code and player count, then the inviter taps **Start with … players**. Keep that device in the game.
- Look for **You · P1** or your own number. Every player starts in Hong Kong. Select a number on the map to preview a flight. Each number is a count of people still waiting. A checkmark means everyone on that route has a seat.
- Choose **Send plane**, **Add plane** or **Compete** to submit one flight, or **Pass** to sit out this round. No plane is saved for later. You can fly again next round. On a shared device, hand it over before the next person taps **Start turn**. Choices take effect together. The map shows the flights once everyone has chosen. Open **Standings** to review how the fares on a contested line changed and what each airline paid for airports.
- One plane has three seats. A ticket is worth $2. Start with Hong Kong–Bangkok to see $6 in new fares minus the $3 Bangkok airport. You can open either or both airports on any line with waiting passengers. Once full, you can join only if you already have both airports and no flight on the line. Fares are shared in proportion to planes. The preview assumes no other airline changes this route.
- The highest current ticket value minus airport fees wins. Tap the score strip for the breakdown and last choices. The game ends when all seats needed have been provided or everyone passes in the same round. Ties share victory. A rematch needs everyone's consent and keeps player numbers. See [examples](docs/aeroroute.md) and [group recovery](docs/nearby.md#aeroroute-groups).
- On Mac use ⌘L for routes, ⌘I for standings, ⌘Return to send a plane and ⌘P to pass.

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

Mac Release builds use App Sandbox. Back up the old Matches directory privately before switching builds. The [migration list](apple/container-migration.plist) asks macOS to move AeroBoard’s Application Support folder when [creating the sandbox](https://developer.apple.com/documentation/security/migrating-your-app-s-files-to-its-app-sandbox-container). Development and sandboxed builds then use separate locations.

If an older game is missing on Mac, return to Home and choose **File → Import Saved Games…** (⇧⌘I). This works even without **Resume**. Choose the **Matches** folder in `~/Library/Application Support/org.minifish.aeroboard/` or your private backup. The same action is available under **Options → Manage saved games**. Verified games are copied into the current library. Import keeps the originals and existing games unchanged, reports duplicates, conflicts and unreadable files, and can be repeated safely.

The primary app uses `Library/Application Support/org.minifish.aeroboard/Matches` inside its home directory. Opening the library verifies existing games without rewriting them. The next accepted change to a version 1 Reversi game upgrades it to format 2. Fleet Duel uses format 3 with private deployment data per device. AeroRoute uses format 4 for its multiplayer ledger, including any locally sealed plan. Games from 0.5 appear as **AeroRoute Classic** and finish under their original rules. New games and rematches use rules 2. Builds before 0.6 cannot open rules 2 games. Same-device Reversi games use the format 2 Reversi log with a new local opponent type. Builds before 0.4 cannot read these games. Keep the original files if a downgrade is planned. Never transfer your private save files to another player. Invalid saves stay untouched.

The earlier comparison app used its own identifier ending in `.swiftui` and its own container. The main app leaves it alone. There is one shipping target now. See [Nearby and saved matches](docs/nearby.md) for the wire format, key handling, checksums and recovery rules.

## Verification

Formatting, building and the default tests work offline. Local network checks require explicit opt-in. The Mac UI tests use the keyboard and pointer and may prompt for XCTest permission. Use `home` to check that one tap on each tab, including its edge, changes games without moving the controls. The offline option starts the Reversi process under a network-denying sandbox. The fleet option pairs the Mac UI with a second engine client over Bonjour and TLS. Use `route-local` for pass and play. The `route` test has the UI invite three Swift clients, recover after a forced quit and finish a game. The app then accepts an invitation into a different group. The UI tests install a separate debug build ending in `.testing` and use a fresh save directory per test.

```sh
xcrun swift-format lint --strict -r Sources Tests apple/UITests.swift Package.swift
swift build -j 2 -Xswiftc -warnings-as-errors
swift test -j 2
AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests
scripts/test-mac.sh access
scripts/test-mac.sh home
scripts/test-mac.sh experience
scripts/test-mac.sh import
scripts/test-mac.sh offline
scripts/test-mac.sh fleet
scripts/test-mac.sh route-local
scripts/test-mac.sh route
AEROBOARD_ROUTE_SAMPLES=3000 swift test -c release -j 2 --filter RouteRulesTests
```

Reuse the running iPhone or iPad simulator. When one iOS simulator is booted, the test script selects it automatically. If none or several are running, use `xcrun simctl list devices available` and set `SIM_ID` to the UDID of the existing device you want. The script boots that device if needed. It leaves the simulator running. Each test uses the separate AeroBoard test app and fresh saves.

```sh
scripts/test-ios.sh access
scripts/test-ios.sh checkout
scripts/test-ios.sh home
scripts/test-ios.sh experience
scripts/test-ios.sh
scripts/test-ios.sh lobby
scripts/test-ios.sh nearby
scripts/test-ios.sh fleet
scripts/test-ios.sh route-local
scripts/test-ios.sh route
```

Run `scripts/test-ios.sh experience` for Simplified Chinese screens, the four-player reveal, the sound preference across launches and hiding and reopening games. Run `scripts/test-ios.sh lobby` for the short cross-game test. A free simulator guest opens Nearby from Reversi, accepts AeroRoute from a Mac client and sends a plane. The test compares both saved histories after round one. Use an iPad destination for rotation checks during local play, aim and fleet review. The Nearby suites run additional players on the Mac and need only one simulator.

The **Purchases** scheme uses [a local StoreKit catalog](apple/AeroBoard.storekit). Use **AeroBoard** for ordinary development, App Store sandbox testing and archives. `scripts/test-ios.sh purchase` exercises signed test transactions in the isolated app host. `checkout` also taps the real SwiftUI purchase button, relaunches the test app and refunds that transaction. Run the StoreKit tests sequentially. See [access and recovery](docs/nearby.md#who-can-start-a-game).

For a read-only compatibility check on a nonempty library, set `AEROBOARD_VERIFY_LIBRARY` to its Matches directory and run `swift test -j 2 --filter testExistingLibraryReadOnly`. The opt-in test reports counts. It never writes a game.

## Code map

| Location | Responsibility |
| --- | --- |
| [Sources/AeroBoard](Sources/AeroBoard) | SwiftUI views, main-actor observation, accessibility and input |
| [Reversi](Sources/AeroBoardCore/Reversi.swift) and [Search](Sources/AeroBoardCore/Search.swift) | Bitboards, legal moves and bounded negamax |
| [Fleet](Sources/AeroBoardCore/Fleet.swift) and [FleetMatch](Sources/AeroBoardCore/FleetMatch.swift) | Private deployment, shot results, proofs and signed public history |
| [AeroRoute](Sources/AeroBoardCore/AeroRoute.swift), [RouteMarket](Sources/AeroBoardCore/RouteMarket.swift), [RouteMatch](Sources/AeroBoardCore/RouteMatch.swift) and [RouteRoom](Sources/AeroBoardCore/RouteRoom.swift) | Airline rules, sealed orders, verified group history and invitation lifecycle |
| [Engine](Sources/AeroBoardCore/Engine.swift) and [Screen](Sources/AeroBoardCore/Screen.swift) | Typed commands, game lifecycle and immutable snapshots |
| [Feedback](Sources/AeroBoardCore/Feedback.swift) and [Sound](Sources/AeroBoard/Sound.swift) | Public action cues and serial playback of bundled sounds |
| [GameStore](Sources/AeroBoardCore/GameStore.swift) and [UnlockSheet](Sources/AeroBoard/UnlockSheet.swift) | iPhone and iPad purchases, verification, recovery and localized price |
| [Match](Sources/AeroBoardCore/Match.swift) and [Store](Sources/AeroBoardCore/Store.swift) | Signed histories, replay, atomic saves and migration |
| [Identity](Sources/AeroBoardCore/Identity.swift), [Radio](Sources/AeroBoardCore/Radio.swift) and [Protocol](Sources/AeroBoardCore/Protocol.swift) | Apple TLS, Bonjour, invitations, receipts and recovery |
| [Core tests](Tests/AeroBoardCoreTests) and [UI tests](apple/UITests.swift) | Rules, AI, storage, failures, paired clients and real controls |
| [Artwork](docs/artwork.md) and [sound effects](Sources/AeroBoard/Sounds) | Original covers, illustration prompts and locally synthesized PCM audio |

The [original AeroRoute concept](docs/AeroRoute.pdf) inspired the map, economy and travel theme. The app contains these three games.

## License

Source code is licensed under [Apache 2.0](LICENSE). The name, icons, cover illustrations and design PDF have [separate terms](RIGHTS.md).
