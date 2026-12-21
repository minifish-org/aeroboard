# AeroBoard validation

## AeroBoard 1.1 (13) · Resume, sound and Simplified Chinese

### Build 13 distribution

On 21 December 2026, Singapore time, we repeated strict formatting, the warnings-as-errors build and the default suite (106 tests, 26 skipped, zero failures). We then changed the version to 1.1 (13) and followed the [archive commands](release.md#archive-and-submit). All 78 input hashes under `Sources`, `apple` and `AeroBoard.xcodeproj` matched before and after both archives. We checked signatures with `codesign --verify --deep --strict` and matched the binary and dSYM identifiers with `dwarfdump --uuid`.

The arm64 mobile app supports both iPhone and iPad. The Mac archive contains arm64 and x86_64 and has sandbox and network client and server entitlements. Only the mobile binary contains the purchase identifier. Neither product includes the test catalog, role overrides, test save path, test identifier or a test bundle. Both contain the two policy texts, both Local Network permission strings, all 519 Chinese entries and byte-identical copies of all 13 audio files.

Xcode reported successful uploads at 23:28:25 for iOS and 23:30:01 for macOS. The system encryption implementations in Network, Security and CryptoKit were unchanged. We completed the encryption questionnaire for each build and added both to the existing internal group. At 23:35 the **AeroBoard Internal** builds table showed **Testing** for both 1.1 (13) rows. The group had one tester, with no change to membership. We did not request an external beta.

At 23:39 the Mac TestFlight client offered **Update** for 1.1 (13), listed 7.5 MB and displayed the bilingual test notes. The installed beta was still 1.0 (12). We left the installation and automatic update settings untouched. The client check establishes availability. It does not verify the downloaded build or migration of that library.

### Build 13 App Review

All 78 archive inputs matched commit `0d12185`. The public support page, issue tracker and English and Simplified Chinese privacy texts responded with HTTP 200. Both policy texts matched the files in the signed apps. The US storefront displayed AeroBoard and App Store Connect listed mobile 1.0 (12) as Ready for Distribution before we submitted the update.

At 23:37 on 21 December 2026, Singapore time, App Review recorded one item for iOS and iPadOS, **iOS App 1.1 (13) · Waiting for Review**. The mobile version retained automatic release after approval, immediate rollout and existing ratings. We saved English and Simplified Chinese notes and a Simplified Chinese listing with its own privacy link. The localized page uses the existing five iPhone and two iPad screenshots. The existing purchase, pricing and storefront selection stayed unchanged.

The Mac 1.0 (12) submission was still waiting for review. We left it in place and distributed Mac 1.1 (13) only through internal TestFlight. A later Mac App Store update requires the current version to reach [Ready for Distribution](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version/).

### Local test environment

21 December 2026, Singapore time. The local UI runs below used the new source before the version bump, with the project still set to 1.0 (12). We used an M4 MacBook Air on macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. We kept real player data separate using the testing app identifier and a fresh directory for each UI case. Local Network access was available. We left Wi-Fi and Bluetooth settings alone.

### Rules, replays and saved games

Run the [verification commands](../README.md#verification). Strict formatting and the warnings-as-errors Swift build passed. The default suite reported 106 tests with 26 opt-in cases skipped and zero failures. `AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests` passed all 19 tests in 95.6 seconds on the Mac and in 85.4 seconds after limiting Resume to three games. The tests covered simultaneous invitations, interrupted play, classic saves, recovery and rematches.

`swift test -j 2 --filter ExperienceTests` covers the newest local save per mode, distinct groups and AI copies, hiding and reopening without changing the JSON, colliding filenames, pending final receipts, sound transitions, and fares for every seat, including players who passed. With two separate Nearby matches and two AI copies, Resume showed the newest three. Hiding them one by one left the shortcut empty and all four games in the library. In the iPhone UI test, a new AI board replaced the previous board in Resume. After hiding both active entries and relaunching, Home had no Resume button. Reopening the shared game from Other saves returned to White’s turn and the next Resume opened that board directly.

The [equal-policy simulation](aeroroute.md#equal-policy-checks) passed with 3,000 seeds per group size. The 2-, 3- and 4-player games averaged 20.98, 16.63 and 13.95 rounds. Full coverage occurred in 2,511, 2,593 and 2,790 games respectively, matching the previous baseline. New round details come from settled choices and the prior map. They do not change the score or saved format.

### iPhone simulator and independent Mac clients

On the existing iPhone 18 Pro simulator with iOS 27.2, `scripts/test-ios.sh` passed controls, a complete AI game and same-device play. The `home`, `access`, `experience`, `checkout` and `route-local` runs used the same simulator. Checkout used Xcode’s local catalog and completed the purchase, relaunch and refund sequence. The Chinese tests cover Home, Reversi move labels, Fleet Duel help, the offline policy, the upgrade sheet, guest invitations, four simultaneous flights, standings and Resume. The sound switch retained its setting across a cold launch. The final iPhone `experience` run passed `testChineseGuest`, `testChinesePlay` and `testResumeAndSound` in 11.9, 42.7 and 39.1 seconds respectively. In the second round, two pairs of airlines chose two different routes. Swiping to see the complete second split kept the handoff button visible and stationary.

| Test argument | Observed result |
| --- | --- |
| `lobby` | A free guest entered Nearby from Reversi and joined AeroRoute. Both histories matched after round one. |
| `nearby` | Three interruptions and a separate AI continuation. Recovery took 2.04, 1.21 and 1.62 seconds from Resume. The two clients agreed on Black 19, White 45 after 62 actions. |
| `fleet` | Both clients verified the final fleets after 21 shots. The prior result remained available after a rematch. |
| `route` | The UI and three independent Mac clients agreed on $2.67, $7.67, $7.67 and $15. The group could reconnect and start a new game. |

### iPad simulator

Use the 11-inch iPad Pro (M5) simulator on iPadOS 27.2 and set `SIM_ID` to select it when a phone simulator is also running. Tests used only the isolated app. We kept the existing phone simulator running.

During a cold run the first tap at a fractional position in the sound switch left its value unchanged. Moving the test tap onto the switch, 24 points from its trailing edge, toggled it. The 97.8-second repeat verified persistence through termination, restored the original setting, hid both games and reopened a saved board. Another run checked White's turn immediately after tapping C4 and still saw the previous status. The isolated save already contained one move. The tests now wait for the published turn, switch value and row count without tapping a second time.

With the revised checks, all eight UI cases passed in 398.5 seconds. Use `scripts/test-ios.sh` with no arguments, then `home`, `experience` and `route-local` for equivalent coverage. We ran the cases together with the same runner. This covered both languages, a full AI game and a shared board in all four orientations. The board kept all four corners visible, including in face-to-face mode, restored White's turn after relaunch and swapped colors after the rematch. A shared AeroRoute game kept its selected cities through rotation and showed the $4 loss when a competitor joined.

Viewing the portrait and landscape screenshots exposed a large gap between a short report and the next player’s button. The updated handoff centers a short report with its action and lets a long breakdown scroll independently. Rerunning `testChinesePlay` and `testRouteLocal` on the iPad passed in 47.2 and 48.9 seconds. In the second round four players competed on Shanghai–Tokyo and Bangkok–Kuala Lumpur, two on each line. The map, all four net changes, both splits and the next button fit in the portrait window.

`scripts/test-ios.sh fleet` passed in 122.9 seconds. The UI kept a selected shot through rotation, showed both charts side by side in landscape and used the chart buttons in portrait. It reconnected after four shots, verified the result after 21 shots, rematched and found the previous victory through Other saves.

`scripts/test-ios.sh route` passed in 184.4 seconds with the iPad and three independent Mac clients. The group restored the locked first choice across a restart, handled a second interruption and agreed on $2.67, $7.67, $7.67 and $15 before voting for a rematch.

### Mac app

Use `scripts/test-mac.sh` with one argument per run. The `home` test checked a single click near the edges of each game button and stationary rows after resizing. The `access` run found all three games available without StoreKit. The `import` test used the system folder picker, cancelled once, then copied an old game, repeated the import, compared the files byte-for-byte and reopened it. The `offline` test ran with network access denied, restored the same legal targets and turn in a narrowed window, finished the AI game at Black 10, White 54, rematched and played on a shared board.

The `experience` test opened Simplified Chinese screens and checked a four-way Bangkok flight. Each airline received $3 and paid $3. At 484 × 597 points the first layout clipped part of the split. Combining identical choices, fees and net changes left each airline’s share visible. The final narrow-window check added two contested flights, scrolled down to the last split and verified that the next button stayed in place. One attempt timed out enabling XCTest automation before the app opened. The retry passed in 51.4 seconds.

The `route-local` test checked an incumbent losing $4 despite passing. During the final reruns a different window covered the Hong Kong button. A second run stalled on P2’s handoff after a simulated click. Two consecutive runs then passed in 54.5 and 56.3 seconds with the same code.

The `route` test exercised a cold restart after sealing a pass, reconnect, final agreement with three peers and a rematch. Its original wide layout pushed Rematch below the window when the last round had several contested routes. Aligning both columns at the top and moving the flight map below Rematch kept the button visible. The repeat passed in 79.8 seconds.

In the narrow window XCTest sometimes reported an invalid automatic click point even with Resume visible. Mac tests verify that the row is on screen and use one pointer click at its center. The Home test also clicks in the padding. The native Mac disclosure triangle sometimes left Other saves collapsed after a click on the label. The replacement uses a full-width button. The Chinese test hides one game, opens the gear menu and verifies the hidden game under Other saves. The full `fleet` repeat passed in 96.2 seconds. It verified 21 shots, rematched, reopened the new game from Resume and retrieved the prior victory through Other saves.

### Packaging and sound checks

`scripts/apple.sh mac`, `scripts/apple.sh sim` and `scripts/apple.sh device` built the normal Debug products. We also used `PROFILE=release` for macOS and the generic iOS device. Both device products were unsigned. We checked the Mac signature and incoming and outgoing sandbox entitlements. The Mac Release binary did not link StoreKit. Both Release products excluded the test catalog, test host flags and test bundle identifier. See [Build 13 distribution](#build-13-distribution) for the signed archives.

Compare the emitted Mac, iOS Simulator and iOS device localization entries with `Sources/AeroBoard/zh-Hans.lproj/Localizable.strings`. The compiler emitted 506 keys. Including dynamic titles and airport names gave 519 keys, all present, with matching format arguments. The five products contained both Local Network purpose strings, both offline policy texts and byte-identical copies of all 13 sound files (245,032 bytes total). The privacy manifest contains the app preference reason for the sound switch.

All 13 bundled WAV files decoded with AVFAudio. We ran `ExperienceTests/testEachSoundDecodesAndContainsAudio` against both the source files on Mac and the isolated Purchases app host on the iPhone simulator. A temporary Mac probe exercised the same serial player and the files copied from the local Release app. Polling the players’ meters during the cue sequences detected all 13 signals, with peaks between −11.4 and −4.9 dBFS in this run. Stopping after scheduling a flight and a finish cleared both players. These are player measurements. Physical speaker output, Silent Mode, headphones and mixing with other audio still need tests on iPhone and iPad.

### Pending hardware checks

On the new build, try a capture, a hit and a contested flight with sound enabled, then muted. Repeat with the device in Silent Mode, music already playing and headphones connected. Verify a fresh offline AI game through termination and Resume with all radios disabled. For a Nearby game, use two physical iPhones in airplane mode with Wi-Fi enabled but no network joined, no hotspot and no internet. Record Bluetooth state and Local Network permissions. Interrupt a game, reopen it from Resume and compare the results on both devices. Repeat with iPhone and Mac, and separately with three and four physical AeroRoute players. The Mac and simulator runs do not establish router-free connectivity.

## AeroBoard 1.0 (12) · AeroRoute invitations

19 December 2026, Singapore time. We used an M4 MacBook Air on macOS 27.2.1, Xcode 27.2, Swift 6.4.2 and the existing iPhone 18 Pro simulator on iOS 27.2. Local Network access was available. We left radio settings unchanged and did not record Bluetooth state.

### A seated guest appeared in the next search

Run `AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter RouteNetworkTests/testSeatedGuestNeverAppearsInNextSearch`. The first guest enters Nearby from Reversi and joins AeroRoute. A second guest opens Nearby from Fleet Duel. Record every invitation list that the organizer publishes after seating the first guest. Check that the second guest appears, that a late tap on the first invitation does nothing and that the group can reach three seats without creating a save.

The test caught the first guest’s old service on build 11. Bonjour could still return it during the organizer’s next search. Excluding the current group’s service names before adding endpoints fixed both assertions. Five consecutive runs passed in 2.14–2.30 seconds each. The wire protocol and saved games are unchanged.

### Build 12 checks

- Strict swift-format, the warnings-as-errors Swift build and `scripts/apple.sh` for Mac, simulator and unsigned iOS device passed. With the existing simulator match directory in `$folder`, `AEROBOARD_NETWORK_TESTS=1 AEROBOARD_VERIFY_LIBRARY="$folder" swift test --scratch-path .build/lobby/Checked -j 2 -Xswiftc -warnings-as-errors` ran 94 cases in 106.7 seconds. Of these, 88 passed including all 19 network cases, and six use separate UI runners. No cases failed.
- On the iPhone simulator, `scripts/test-ios.sh` passed with `checkout`, `access`, `lobby`, `fleet`, `route` and `nearby`. We also ran the compiled UITests scheme with `xcodebuild test-without-building` for `testOfflineGame` and `testSameDeviceGame`. Both passed. Checkout used the local Xcode catalog. The signed Fleet Duel save `A3F8` replayed and its checksum stayed unchanged.
- The free Reversi guest joined AeroRoute as P2. The two histories agreed after one round of `0709` at `D3089A`. The four-player run recovered after interruptions and agreed at `865B07` with $2.67, $7.67, $7.67 and $15. Fleet Duel agreed after 21 shots. Reversi recovered in 1.44, 1.24 and 1.27 seconds from Resume, including automation, and finished after 62 actions at Black 19 and White 45.
- The Mac XCTest runner timed out waiting for permission to enable automation before the `route`, `fleet` and `offline` tests could start. The installed build check below used the regular app controls. We stopped the additional 13-inch iPad simulator during setup because of excessive machine load and left the original phone running. There is no new iPad test result for this build.

### Build 12 distribution

Both signed archives passed verification. Xcode uploaded iOS at 23:10:43 and macOS at 23:10:46. App Store Connect showed **Testing** for both builds in **AeroBoard Internal** with the same single tester. We checked the installed Mac TestFlight signature, receipt, sandbox permissions and executable IDs against the Mac archive. The ten **Resume** entries matched their order and progress before the update.

We paired the installed Mac build with a free isolated simulator client. The Mac entered Nearby from Fleet Duel and changed to AeroRoute without changing its temporary name. The guest entered from Reversi. After both sides verified the same game and 12 characters, the Mac showed P1 and the guest showed P2 with matching group labels. About five minutes later, the Mac still had two seats filled and no repeat invitation, including after **Search again with a new name**. Leaving before starting returned the Mac to the shared lobby with ten saves. The regression test above covers brief intermediate lists that a manual check could miss.

The store listing uses five new iPhone captures and earlier native captures of the unchanged Mac and iPad game boards. We checked the iPad portrait Reversi and landscape Fleet Duel views against their source. App Store Connect accepted the images in the medium iPhone, 13-inch iPad and Mac display groups.

### App Store submissions

On 20 December 2026, Singapore time, we verified that all 55 archived app inputs matched commit `65775ee`. The public support page, issue tracker and privacy policy returned HTTP 200 without signing in. The policy matched the bundled copy byte for byte.

| Time | Submission | Items in App Store Connect | Status at submission |
| --- | --- | --- | --- |
| 00:09 | iOS and iPadOS | 1.0 (12) and the Full Game non-consumable | Both waiting for review |
| 00:10 | macOS | 1.0 (12) | Waiting for review |

We opened both submissions in App Review and checked the build numbers and item counts. Both version pages still had **Automatically release this version** selected. The US download price was $0.00 and the mobile purchase was $2.99. The app and purchase each had 141 selected storefronts. These checks establish submission and release settings. Public availability needs a separate storefront check after approval.

### Mac incoming connections

On 20 December at 02:20 Singapore time, we tested the [incoming invitation path](release.md#mac-incoming-connections) using two local processes linked against the tested build 12 Swift core. The receiver was a temporary app bundle signed locally with `apple/AeroBoard-macOS.entitlements`. We verified the sandbox, client and server permissions on both that bundle and the installed TestFlight app. The TestFlight window was unavailable for this run.

With the receiver waiting in Reversi → Nearby, `lsof -nP -a -p "$pid" -iTCP` showed a listener. The second process discovered the receiver 0.677 seconds after starting its own search and derived the matching verification code at 0.833 seconds. The receiver reported an incoming invitation and we observed an established TCP connection. We declined, checked both temporary libraries were empty and verified that the receiver had no TCP sockets back at Home. These timings describe a single same-Mac run.

A control copy with the same executable UUID, sandbox and outbound access, omitting only `com.apple.security.network.server`, went straight to Nearby paused with no listener. On four subsequent runs with incoming access, the temporary receiver listened but the inviter did not discover it within 25 seconds. The last run used Apple Development signing and a separate test container. The system log showed a Bonjour registration request without a matching registration success for the receiver. We could not verify the temporary app's Local Network permission in the desktop UI. The cause is unresolved. The production app, its permissions and its saves were unchanged.

The existing test suite passed seven additional network checks covering incoming and declined invitations, all nine combinations of game selections, discovery refreshes, simultaneous invitations, cold resume, completed play, guest access and avoiding repeat invitations to seated players. Run `AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests` to exercise these paths.

At 02:29, `PeerUITests/testSimulatorAgainstMac` passed in 104.6 seconds using the existing iPhone simulator test app and a separate Mac test process with the production Swift engine. The phone declined an invitation, then invited the Mac. The Mac verified an incoming invitation from the expected peer, and both codes matched. Reconnection after **Resume** took 1.38, 1.72 and 1.28 seconds, including UI automation. Both sides finished at Black 19, White 45 after 62 actions and started a rematch. Reproduce with `scripts/test-ios.sh nearby`. This tests the incoming direction independently of the temporary sandbox app.

### Physical verification for build 12

Update all participants. Repeat the cross-game invitation and add a third player. Check that each seated player disappears from the candidate list, then play through an interruption and compare final results. Repeat on two iPhones and on iPhone with Mac in the [router-free setup](#remaining-checks) below. Record network permissions, Wi-Fi, Bluetooth and timings. Test physical iPad rotation, three- and four-device games and a TestFlight sandbox purchase and restore on a second device. Same-Mac tests do not demonstrate airplane-mode operation.

## AeroBoard 1.0 (11) · Shared Nearby lobby

19 December 2026, Singapore time. We used the existing iPhone 18 Pro simulator on iOS 27.2 and independent Swift clients on the same M4 MacBook Air running macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. The simulator and desktop UI tests used the isolated test app with per-test saves. Local Network access was available. We made no changes to radio settings and did not measure Bluetooth state.

### Reversi entry to an AeroRoute invitation

1. Run `scripts/test-ios.sh lobby`. The free guest stays on the initial Reversi cover and opens **Nearby**. The Mac client selects AeroRoute and invites the guest by the temporary name. The guest can see the inviter in the shared list. Check the invitation title **AeroRoute**, the inviter’s name, all 12 code characters and **Decline** before joining.
2. Compare both codes, choose **Accept & verify** on the guest and confirm on the Mac. The guest sees **You · P2** and waits for the other person to start. The guest never needs the purchase sheet or the AeroRoute home tab.
3. The Mac passed and P2 flew Hong Kong–Bangkok. The board showed round 2, P2 $3 and 88 waiting. The test compared both saved histories and the board. The single new mobile save was AeroRoute. Game `81EC` agreed at `8859B1`. After adding the shared game picker and rejecting stale invitation buttons, we repeated the test. Game `F7ED` agreed at `EEF072`. The two runs took 24.0 and 19.9 seconds including XCTest and app startup, excluding compilation.

### Group and compatibility checks

- `scripts/test-ios.sh route` switched the outgoing game three times while retaining the same name. The UI invited three different clients waiting from Reversi, Fleet Duel and AeroRoute. The group recovered a submitted choice after the inviter quit and relaunched, paused for another guest and resumed. All four signed histories agreed at `4C7C3C`, with scores $2.67, $7.67, $7.67 and $15. After the rematch the app relaunched with free access, entered Nearby from Reversi, joined an existing group as P3 and flew the first round of game `C004`.
- An initial three-player run lost the second invitation when the TLS connection arrived before the inviter’s new Bonjour record. The listener now waits briefly for that exact fingerprint and rejects an unresolved request. The rerun finished 17 rounds with matching histories. The organizer can invite the next guest while remaining unavailable as an opponent.
- The simulator `access` and `home` tests passed. The `fleet` test declined an invitation, swapped the paid and guest roles, resumed after interruption and verified the same result after 21 shots. The earlier simulator guest’s `A3F8` save replayed successfully and its file hash was unchanged.
- `scripts/test-ios.sh nearby` resumed Reversi three times at move 2 and verified the rematch and independent AI copy. From activation or the Resume marker to the Mac peer reporting connected took 2.01, 2.32 and 1.26 seconds. These measurements include UI automation. Both clients agreed after 62 actions, Black 19 and White 45.
- The Swift engine tests exercised all nine combinations of a guest’s Home game and an inviter’s choice. They also checked crossed invitations to different games, stale buttons, cancellation, an organizer leaving, access changes, recovery isolation and a partial frame spanning the handoff to AeroRoute. Strict Swift formatting, the warnings-as-errors build and all three `scripts/apple.sh` builds passed. The generic iOS device build was unsigned.
- For the optional read-only save check, resolve the simulator data directory with `xcrun simctl get_app_container booted org.minifish.aeroboard.testing data` after the final simulator installation. One run used a directory resolved before a concurrent installation and found zero games. Re-resolving the container and using the same test profile found the original signed save. Run the compatibility check without reinstalling the app during the check.
- The final `AEROBOARD_NETWORK_TESTS=1 AEROBOARD_VERIFY_LIBRARY="$folder" swift test --scratch-path .build/lobby/Checked -j 2 -Xswiftc -warnings-as-errors` run used that profile as `$folder`. Of 93 cases, 87 passed, including 18 network cases, and six required separate UI runners. There were zero failures in 113.0 seconds. All four simulator peer cases passed via `scripts/test-ios.sh` above. Both desktop peer cases passed in the release checks below.

### Release checks

- The Mac was locked during the first attempts to run the desktop UI tests. In an unlocked session, `scripts/test-mac.sh home` and `scripts/test-mac.sh access` both passed. `scripts/test-mac.sh route` took 76.0 seconds. The desktop UI and three clients agreed at `22514E` with the same four scores as the simulator run. `scripts/test-mac.sh fleet` took 84.8 seconds and both clients verified the result after 21 shots.
- `scripts/test-ios.sh checkout` passed on the same simulator, including local StoreKit purchase, relaunch, restore, pending approval and refund. The UI checkout took 20.1 seconds. These tests use the Xcode catalog.
- A repeat of `scripts/test-ios.sh lobby` on build 11 passed in 24.0 seconds. The free Reversi guest joined AeroRoute game `8060` as P2. Both saved histories agreed at `139AD8` after round one. The previous simulator save for `A3F8` retained its original SHA-256 checksum.
- Both Release archives passed signature verification. We checked the app identifier, version, Bonjour service, bundled privacy files, absence of test switches and local StoreKit catalog, iPhone and iPad support, and Mac sandbox and network entitlements. The first Mac export failed validation with 90255. With a `077` mask, the signature file `_CodeSignature/CodeResources` had mode `600`. We rebuilt in a private directory using the standard `022` mask and verified that all packaged files were readable, including the signature at `644`.

### Internal TestFlight

Xcode uploaded the universal iOS build at 22:22:47 and the macOS build at 22:24:59. After processing, we completed the encryption questionnaire for each build using the existing Apple system frameworks answer. We added each build to **AeroBoard Internal** manually. At 22:26 App Store Connect showed **Testing** for 1.0 (11) on both iOS and macOS. The group had one tester and six builds. We did not submit an external beta or public review.

At 22:27 the Mac updated from build 10 to 11 through TestFlight. We verified the installed app's TestFlight Beta Distribution signature, receipt, sandbox and network entitlements. Its executable UUIDs matched the Mac archive. All ten **Resume** entries retained the same order, progress and scores. Opening Fleet Duel `A3F8` showed the same 8–9 result, 26 shots and `9A9590`. We did not open unfinished games.

At 22:29 we paired the installed Mac beta with an isolated free iPhone simulator build. The simulator opened Reversi → Nearby. The Mac entered from Fleet Duel and selected AeroRoute in the lobby without changing its temporary name. Both screens showed AeroRoute and the same 12 characters. After confirmation, the Mac showed P1 and **Start with 2 players**. The simulator showed P2 with the same group code and no purchase prompt. The first Mac roster sample still offered the guest's previous name. It disappeared by the next sample, about three seconds later, and the group stayed at two players. We left before starting a new match. The Mac returned to the shared lobby and all ten saved game summaries still matched.

### Remaining checks

Cross-game invitations between separate physical devices remain unverified. Install build 11 or later on every device. Repeat the Reversi-to-AeroRoute case on two iPhones, then on iPhone and Mac, with airplane mode on the phones, Wi-Fi enabled and no joined network or hotspot. Record Bluetooth and permission state, then interrupt and recover a full game. Check iPad rotation and three- and four-device groups separately. Same-Mac and simulator results do not establish router-free operation.

## AeroBoard 1.0 (10) · Nearby refresh and Mac recovery

19 December 2026, Singapore time. M4 MacBook Air running macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. We reproduced the brief appearance of this Mac's own name in [build 9](#fleet-duel-with-a-free-iphone-guest) and checked the eight games missing from its library.

Xcode uploaded the macOS archive at 20:20:51 and the universal iOS archive at 20:22:26. After processing and the system-only encryption questionnaire, we added each build to **AeroBoard Internal** manually. App Store Connect listed one tester and both builds 9 and 10 for iOS and macOS. No external beta or public review was submitted. The installed Mac app at `/Applications/AeroBoard.app` had build number 10, a receipt, a verified TestFlight Beta Distribution signature, App Sandbox, both network entitlements and read-only access to user-selected files.

### Search again

With Local Network access enabled, run `AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests/testSearchAgain`. Two independent clients enter each of the three lobbies and find each other. One client changes its name three times per game. The test records every published player list so a transient invitation cannot escape detection between samples. The original code offered a retired local name. With the fix, both clients discovered each other after all nine refreshes and the sender never offered itself. A separate test checks that another service with the same short label stays eligible.

In the installed Mac beta, open **Fleet Duel → Nearby**, note the temporary name and click **Search again with a new name**. We repeated this three times. Each check found a new name and **Looking for Fleet Duel players…** with no invitation to any earlier name. The UI samples were taken 1.01, 0.52 and 0.59 seconds after the clicks. These intervals include UI automation. No invitation was sent.

### Importing saved games

1. Before updating, **Resume** in the Mac beta contained only the completed 18-shot game from build 9. The original unsandboxed directory and its private backup matched byte for byte. Read-only replay verified all eight original games, including six signed histories.
2. At 20:27 we updated through TestFlight. The existing game was still the only entry. From **Resume → Import saved games…** we selected the old `~/Library/Application Support/org.minifish.aeroboard/Matches` folder. The app reported **Imported 8 games.** A repeat reported **8 already saved.** The source still matched the private backup afterward.
3. After quitting and reopening the installed app, **Resume** listed the same nine games in date order. The new Fleet Duel result still read **18 shots · CF641B**. An imported Fleet Duel showed **26 shots · 787C72**. The imported AeroRoute result showed **20 rounds · 6C01D6**, P1 $55.33 and P2 $52.67. The original Reversi match at move 42 still showed Black 30 and White 12 in the list. We left unfinished games untouched.

#### Isolated import checks

- On a development-signed Release build with a separate sandbox, we created a new game before supplying an old Matches folder. **File → Import Saved Games…** opened the previous Application Support location. Selecting **Matches** added the older game without replacing the new one. A second import found the identical copy. After relaunch both games were present. Opening the imported Reversi board showed Black's last move at C4 and White to play.
- `scripts/test-mac.sh import` uses a separate debug app and two temporary libraries. It creates a game, relaunches against an empty library without **Resume**, cancels the system picker, imports, repeats the import and checks both files byte for byte. After a cold launch it reopens the single saved game. An initial test that typed a path through the input method produced a different leading punctuation character. The test now selects the actual folder shown in the panel.
- Store tests covered exact format 1 signed history, a locked fleet, sealed AeroRoute orders, modification dates, owner-only permissions, damaged and conflicting destinations, oversized input, mismatched IDs, a symbolic link, a named pipe, a busy writer and retry. An import never replaces an existing game.

### Regression checks for build 10

- Strict Swift formatting, the warnings-as-errors Swift build and all three `scripts/apple.sh` builds passed. The generic device build was unsigned. Both signed archives passed verification. All 40 recorded app inputs still matched the archive inputs after testing.
- `AEROBOARD_NETWORK_TESTS=1 AEROBOARD_VERIFY_LIBRARY="$HOME/Library/Application Support/org.minifish.aeroboard/Matches" swift test -j 2 -Xswiftc -warnings-as-errors` ran in 96.6 seconds. Of 87 cases, 82 passed, including 15 network cases. The five cases requiring UI runners were skipped in this invocation and passed separately via the [UI scripts](../README.md#verification).
- The seven Mac and eight iOS script runs covered Home, guest access, offline Reversi, Same device, import, the three Nearby games and the isolated StoreKit purchase and refund. We reused one iPhone 18 Pro simulator on iOS 27.2. Each Fleet Duel run verified 21 shots on both clients. Each AeroRoute UI agreed with three independent clients on the same scores. The final codes were `0FA30E` on the Mac run and `9A6FCF` on the simulator run.
- The first `scripts/test-ios.sh nearby` run captured the opening position at move 0 after tapping C4, then compared an empty set of legal moves against move 2 after reconnect. The UI test now waits for the second move's receipt and checks the receipt and all four legal targets after each interruption. The rerun passed after backgrounding and two cold starts. From the test's Resume or activation marker to the peer reporting connected took 1.65, 1.38 and 1.77 seconds, excluding cold launch and navigation. Both clients agreed after 62 actions, Black 19 and White 45. The test also verified a rematch and a separate AI continuation. This change affected only the test runner.

### Mac TestFlight and a free simulator guest

On 19 December 2026 at 21:43–21:46 Singapore time, the installed Mac TestFlight build 1.0 (10) played a full Fleet Duel against the existing iPhone 18 Pro simulator on iOS 27.2. The isolated simulator app was built from `6c214ad`. The 40 recorded build inputs matched the archives. A temporary XCTest drove the guest's SwiftUI controls with the free role throughout, including after relaunch. The Mac used its regular controls. Both clients used the production Nearby transport. This run used a single Mac with Local Network available, without changing radio settings or testing a physical phone.

1. Choose **Fleet Duel → Nearby** on Mac and **Fleet Duel → Join Nearby** on the guest. Refresh the Mac, then the guest, with **Search again with a new name**. The Mac kept the guest visible after its own refresh. After the guest refreshed, both names had the same bird prefix and different suffixes. Only the guest's current name appeared as an invitation target. Compare all 12 characters and accept on both screens.
2. Shuffle, lock both fleets and alternate shots. After shot 5, quit the simulator app completely while it is the guest's turn. The Mac paused at **5 shots · 33B856**. Relaunch the guest and select **Resume → A3F8**. The guest's screenshots before and after recovery were byte-identical. XCTest observed the enabled target grid about 2.4 seconds after tapping the saved game, including UI automation. The guest fired the next shot without another invitation or purchase.
3. Both sides finished with **26 shots · 9A9590**, guest 9 and Mac 8. The guest encountered no purchase prompt. Its signed save passed read-only replay. On Mac, **Resume** listed the new game first and the original nine in unchanged order. Reopening the completed game offline showed the same result.

### Physical checks still open for build 10

At 20:41 the paired iPhone 16 Pro on iOS 27.2.1 still reported build 9. Update through TestFlight, open **Fleet Duel → Join Nearby** on the phone and **Fleet Duel → Nearby** on Mac. Refresh once on each device, verify only the current remote name is offered by the Mac, then invite and compare all 12 characters. Repeat the guest interruption and resume checks. The earlier phone match used build 9. No build 10 phone or iPad game, router-free setup, Bluetooth state, physical purchase or restoration was verified in this run.

## AeroBoard 1.0 (9) · Internal TestFlight

19 December 2026, Singapore time. Both Release archives were uploaded from Xcode 27.2. App Store Connect showed **Testing** for both iOS (including iPad) and macOS in the same internal group. Distribution is manual. The one invited tester appeared as installed on iPhone. Mac installation was verified separately below. Installation on iPad and a transaction on a physical device remain unverified. No public review or external beta was submitted.

- The iOS upload succeeded at 19:32. For macOS, a restrictive `umask 077` at export caused Apple to reject files readable only by root. The archive itself had normal permissions. Re-exporting that same archive under `umask 022` succeeded at 19:34. Keep credentials and logs in a private directory. Use `xcodebuild -exportArchive` with automatic signing, `method=app-store-connect`, `destination=upload` and `manageAppVersionAndBuildNumber=false` to retain the chosen build number.
- For both builds, the dependency and binary checks found only Apple system implementations of encryption and signing in Network, Security and CryptoKit. The [Apple encryption questionnaire](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) cleared for both builds. Recheck this if the implementation changes.
- App prices were zero across 175 storefronts. The mobile non-consumable was configured with the US$2.99 base price, US English localization, review screenshot and notes. Reopening availability showed all current regions selected and future regions unchecked. Apple marked the purchase ready to submit. The [first purchase still needs submission with the app](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase).
- Before upgrading an unsandboxed Mac install, back up the original Matches folder privately. A read-only replay of the backup verified eight matches including six signed histories. The free guest test below ran before any TestFlight purchase. Buying in TestFlight and restoring on a second device remain pending. [Apple notes that sandbox metadata updates can take an hour](https://developer.apple.com/documentation/technotes/tn3186-troubleshooting-in-app-purchases-availability-in-the-sandbox).

### Mac TestFlight installation

At 19:48 on the M4 MacBook Air running macOS 27.2.1, the TestFlight client installed version 1.0 (9) in `/Applications/AeroBoard.app`. The running binary came from this location, had a receipt and was signed with TestFlight Beta Distribution. The 0.6.0 (8) developer copy remained in the user's Applications folder and was quit before launching the beta. Use Open in TestFlight to avoid launching the wrong copy.

The first TestFlight Home screen did not show Resume for the old games. The previous unsandboxed library still contained eight games matching the private backup. The isolated migration test below did not establish migration under the TestFlight distribution identity. Check the existing library before switching builds and keep the backup separate from any new games.

### Fleet Duel with a free iPhone guest

On 19 December 2026, the Mac above invited an iPhone 16 Pro running iOS 27.2.1. CoreDevice confirmed AeroBoard 1.0 (9) on the phone. The player operated the phone and Codex used the regular Mac controls.

1. Open **Fleet Duel → Nearby** on Mac. On the free iPhone open **Fleet Duel → Join Nearby** and stay on **Waiting for an invitation**. Both screens must show **Fleet Duel**. A phone in Reversi or AeroRoute did not appear in the Mac's Fleet Duel list.
2. Select the phone's temporary name on Mac. Compare all 12 characters on both devices. The phone accepted with **Accept & verify** and the Mac confirmed with **Codes match**. The Mac log recorded the outgoing connection at 19:57:29.732 and the ready state at 19:57:29.929. Those 197 ms exclude discovery and the players' code comparison.
3. The Mac shuffled its fleet. Both players locked their ships and the Mac fired first at C3. Game `6A0F` ended at about 19:59:16 with **iPhone 9, Mac 5**. Both screens showed **18 shots · CF641B**. The phone player confirmed free entry and no purchase prompt through settlement. The Mac remained connected with no observed pause or reconnect.

**Search again** reproduced a transient stale entry on Mac. Note the current name in an empty Fleet Duel lobby and tap the button once. At 0.62 s the Mac had a new name and offered to invite its own previous name. By 2.95 s the old entry was gone and the same search continued. Leaving the lobby open allowed the phone to appear when it selected Fleet Duel. This remains a build 9 UI issue.

Local Network access worked on both devices. Mac Wi-Fi was on. We did not isolate the devices from a router or record the phone's radio settings or Bluetooth state. This run covers normal guest play. It does not establish router-free operation, recovery during a guest game or purchase restoration.

## AeroBoard 1.0 (9) · Free guest play and mobile unlock

19 December 2026, Singapore time. M4 MacBook Air on macOS 27.2.1, Xcode 27.2, Swift 6.4.2 and the existing iPhone 18 Pro simulator on iOS 27.2. The local tests below ran before App Store Connect setup. The [release checklist](release.md) describes the remaining store and hardware steps.

### Purchase and guest access

| Check | Observed result |
| --- | --- |
| `scripts/test-ios.sh checkout` | Four hosted StoreKit tests and one SwiftUI test passed. The local catalog matched the US price and localization limits. Cancellation, network failure, Ask to Buy approval, reopening, restore, refund and live revocation passed. The UI tapped **Buy once · $2.99** and both games unlocked. The app reopened with full access. The last hosted test found the single UI transaction, refunded it and observed free access. No real charge. |
| `scripts/test-ios.sh access` | Free Reversi modes, both Join Nearby screens, purchase sheet, Restore purchases, close and offline policy links passed. No outbound premium invitation or same-device AeroRoute start was offered to the guest. |
| `scripts/test-mac.sh access` | All three games could start without a purchase, including same-device AeroRoute. Help opened the bundled privacy policy. The release binary links no StoreKit framework. |
| `scripts/test-ios.sh fleet` | The free role entered the invitation screen and declined a paid player’s invite. After swapping roles, the mobile app invited the free peer. The two clients recovered the game, verified 21 shots and agreed on both fleets. |
| `scripts/test-ios.sh route` | The unlocked app invited three free Swift clients. All four histories and standings matched. After rematch the app reopened in the free role, accepted an invitation as P3 in a three-player group, sent its plane and reached round 2. |
| `scripts/test-mac.sh route` | The always-free Mac and three peers matched scores of $2.67, $7.67, $7.67 and $15. The Mac also accepted another group’s invitation. |

The StoreKit tests use Xcode’s local catalog and an isolated bundle. On a clean install the simulator sometimes requested an Apple Account for the first payment, even though the product came from the test catalog. No credentials were entered. The script now loads and verifies the catalog in a separate host launch before testing payment. After removing both test apps, a fresh checkout run passed all five tests without an account prompt. The UI runner has a different StoreKit history, so a hosted test checks the app’s transaction history.

For the single non-consumable, immediately enumerating current entitlements sometimes returned nothing after the local purchase. Looking up the latest signed transaction by product ID and checking revocation passed the purchase, restore and refund tests.

### Regression checks and archives

- Strict Swift formatting, `swift build -j 2 -Xswiftc -warnings-as-errors` and all three `scripts/apple.sh` builds passed. The device build without signing arguments is unsigned. Both separate Release archives were signed with Apple Development, verified with `codesign --verify --deep --strict` and included dSYMs. The iOS archive supports iPhone and iPad on arm64. The Mac archive supports arm64 and x86_64 with App Sandbox and incoming and outgoing network entitlements. Both have the privacy manifest and offline policy. Neither contains the test catalog, XCTest, StoreKitTest, save override or test access switch. The sandbox migration manifest is Mac-only.
- `AEROBOARD_NETWORK_TESTS=1 AEROBOARD_VERIFY_LIBRARY="$HOME/Library/Application Support/org.minifish.aeroboard/Matches" swift test -j 2` ran 81 cases in 76.7 seconds. 76 passed, including 14 network tests. The five tests that coordinate external UI runners require the separate scripts. Eight existing Mac games including six signed histories verified read-only. A separate run of the network filter passed all 14 cases.
- Guest tests exercised denied invitations between free clients, a purchase during discovery, loss of access while inviting and an invalidated departure. An existing same-device match survived revocation and a restart. A new local table and a local rematch stayed locked until access returned. Nearby guests completed games and rematches with the original group. Two, three and four airlines settled in 21, 17 and 14 rounds in the deterministic network fixtures.
- The five external peer tests all passed separately through `scripts/test-ios.sh nearby`, `fleet` and `route`, and `scripts/test-mac.sh fleet` and `route`. This covers all 81 Swift cases across the runs.
- Mac and iPhone simulator home switching and local AeroRoute passed. The iPhone simulator also passed the controls, offline AI match and same-device Reversi tests. Mac Reversi completed under the network-denied test policy. No financial or scoring rules changed in the purchase integration.
- For the Mac migration check a development-signed copy of the release was assigned a clean test identifier. A disposable previous-format Application Support folder contained one saved same-device Reversi game from the UI tests. A migration entry targeting only the nested Matches path failed to show Resume. Migrating `${ApplicationSupport}/${BundleId}` restored the expected game ID and all four opening moves. The original test directory moved. Keep a backup and test the actual distribution identity before upgrading an existing installation.

### Remaining checks

Verify the configured product in Apple’s sandbox and TestFlight, including restoration on a different device signed in to the same account and cold launch with radios disabled after purchase. Test a free guest reconnecting to a Mac and joining AeroRoute. Recheck iPad layouts in both orientations, a full physical two-iPhone game and three- and four-device play. Record radio states, permission state, discovery and recovery times. The earlier physical results below apply to their recorded builds. Same-Mac peers, a simulator and a network-denied process do not establish airplane-mode performance.

## AeroRoute 0.6.0 (8) · One choice per round

19 December 2026, Singapore time. M4 MacBook Air on macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2 and the running iPhone 18 Pro simulator on iOS 27.2. New AeroRoute games use [rules 2](aeroroute.md). Upgrade every device in a group before playing or resuming. The 0.5 games recorded later in this document used the original economy.

### Physical two-player game with rules 2

We upgraded the M4 MacBook Air and an iPhone 16 Pro running iOS 27.2.1 in place from 0.5.0 (7) to development-signed release 0.6.0 (8). Both retained their signing identities and app identifier. The iPhone invited the Mac in **AeroRoute → Nearby**. Both players compared all 12 pairing characters before accepting. Game `BE7C` ran from approximately 18:20:50 to 18:22:40 Singapore time. We saw no pause or reconnect during play. Both screens showed 20 rounds, all 91 passengers seated, the same two scores and result code `6C01D6`.

| Player | Device | Ticket fares | Airport fees | Score | Last round |
| --- | --- | ---: | ---: | ---: | ---: |
| P1 | iPhone 16 Pro | $91.33 | $36 | $55.33 | +$2.67 |
| P2 | MacBook Air | $90.67 | $38 | $52.67 | −$0.67 |

The game continued beyond round 15. At the start of round 20 one passenger still needed a seat between Singapore and Kuala Lumpur. P2 already had one plane there. Both players sent a plane. The four passengers' $8 in fares split one third to P1 and two thirds to P2. P1 overtook P2 on this last flight.

Both libraries gained one matching game. The seven previous Mac saves retained their SHA-256 hashes. The six previous iPhone saves retained their filenames, sizes and modification times. The read-only Mac library check verified all eight matches including six signed histories.

The Mac had Wi-Fi on with an active interface. CoreDevice reported a local network transport for iPhone installation. Nearby discovery and play succeeded. We did not independently check the permission settings, Bluetooth, airplane mode, Wi-Fi association, cable, hotspot, internet access or the path chosen for gameplay. Router-free operation remains unverified for this build.

### Two ways to finish

- **Everyone passed.** Run `scripts/test-mac.sh route-local` or `scripts/test-ios.sh route-local`. The three players start in Hong Kong. P1 flies to Bangkok twice, P2 builds Bangkok and Kuala Lumpur, then P2 enters the full Bangkok–Hong Kong market. P1 loses $4 and P2 gains $4. P3 cannot enter without Bangkok. All three pass on round four. The result shows 82 people still waiting, a shared $5 victory and $0 for P3. Rematch resets all 91 passengers. The Mac run denied network access.
- **All passengers seated.** Run `scripts/test-mac.sh route` or `scripts/test-ios.sh route`. The app invites three independent Swift clients on the Mac. P1 passes, quits, resumes with that choice sealed and flies next round. A different player disconnects before round three. Input pauses and resumes. All four stores agree on all nine rows, the full digest and scores of $2.67, $7.67, $7.67 and $15. The app shows P1 and fourth place separately, keeps P1 on rematch and joins another group as P3. Each new match has a different digest.
- **Simulations.** The [release simulation](aeroroute.md#equal-policy-checks) used 3,000 seeds at each group size. All 9,000 games ended, 7,894 with every passenger seated and 1,106 by unanimous pass. The test compares the total of all scores plus airport fees with twice the number of passengers seated. This policy runs only in tests. It gives no estimate of human play time.

### Replay and recovery

- The independent-client suite used Bonjour and TLS on one Mac with separate keys and stores. Two, three and four players played 21, 17 and 14 rounds (result codes `AE89DC`, `AE6C64`, `B757BE`). In a rematch, every player except the last passed. Each group stayed at round zero until the last explicit pass, then agreed on a draw with 91 still waiting. The tests also cover declining a rematch, an interrupted guest, restarting the inviter, all four players restarting in reverse order, crossed invitations and a changed lobby.
- The signed long-game fixture completed 62 rounds with 248 signed choices. One framed history measured 58,126 bytes. The group parser accepted it one byte at a time and replay from disk agreed. The ordinary parser rejected that length. A padded heartbeat exceeding 32 KiB and an AeroRoute length exceeding 96 KiB were both rejected.
- The read-only library check verified all seven existing Mac saves, five of them signed. In a separate test, two new clients opened two test saves from a rules 1 match with rotated starting cities, 14 completed rounds and one sealed choice. Both finished under Classic rules. Rematch preserved the previous result, keys and player numbers, issued a new ID and started both airlines at Hong Kong.

### Interface checks

| App | Home | Same device | Nearby with three peers | Nearby result |
| --- | ---: | ---: | ---: | --- |
| Mac | 47.7 s | 56.8 s | 73.9 s | `F92029` |
| iPhone 18 Pro simulator | 37.6 s | 40.5 s | 68.3 s | `BB596B` |

The first Mac run exposed a stale selection. The card showed Bangkok–Hong Kong but ⌘Return submitted Shanghai–Tokyo after closing a sheet. The test now checks the actual flight in the ledger. It also verifies that tapping Hong Kong lists only connecting routes. The first phone run exposed an inaccessible explanation on an unavailable route. The corrected label describes the missing airport. After a pass, the locked screen explains unanimous settlement and hides the hypothetical flight income, including after relaunch.

The iPhone tests reused one running simulator with a separate test app and save directory. Timings include XCTest. The group runs used local Mac peers. These checks do not establish wireless range, router-free discovery, airplane-mode behavior or real-world input latency.

### Builds and test commands

The [standard checks](../README.md#verification) passed strict swift-format lint, the warnings-as-errors SwiftPM build, and debug builds for macOS, iOS Simulator and unsigned iOS devices. Both development-signed release builds passed `codesign --verify --deep --strict` with the previous identities. The Mac build includes arm64 and x86_64. We extracted the local Mac ZIP, compared its contents byte for byte and verified the signature again. The iOS 17+ build declares both device families, portrait on iPhone and all four orientations on iPad.

The final default suite passed 59 cases and skipped 17 opt-in cases. We used `AEROBOARD_NETWORK_TESTS=1` and `AEROBOARD_VERIFY_LIBRARY` set to the original Mac Matches directory with `swift test --skip-build -j 2`. That run passed 69 cases and skipped five peer UI cases. Two cases were added afterward. The signed Classic rematch ran separately with `AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter RouteNetworkTests/testResumeClassicGroupThenRematchWithCurrentRules`. The default and release suites checked that two airlines can seat the final passenger and enter a different full route in the same round, in either seat order.

Fleet Duel retained its original frame limit. Both `scripts/test-mac.sh fleet` and `scripts/test-ios.sh fleet` verified matching signed records after 21 shots, in 85.9 s and 85.5 s respectively. The Reversi test `scripts/test-ios.sh nearby` passed in 93.4 s. The same position at move two survived three interruptions. From activation or selecting Resume, recovery took 1.39 s, 1.47 s and 1.28 s. The two clients agreed on Black 19 and White 45 after 62 actions.

All 76 distinct SwiftPM cases passed across these runs, including all five peer UI cases. Home and same-device checks ran separately through XCTest. We removed only the two simulator test bundles created during this run and left the original simulator running.

### Still to verify on devices

Check the unanimous pass ending and interruption recovery on iPhone and Mac. Perform the [group checklist](#aeroroute-on-three-and-four-physical-devices) for both endings with three and four devices. Repeat the iPhone–Mac game without a shared network and the two-iPhone airplane-mode test with Wi-Fi on and no network joined. Recheck iPad rotation, touch targets and VoiceOver on the new map. No iPad simulator was started for this pass.

## Home controls · 0.5.0 (7)

18 December 2026, Singapore time. Switching from Reversi to Fleet Duel used to recenter the whole menu because Fleet Duel has fewer actions. In a 482 × 577 Mac window the middle tab moved down 14.5 points and right 8.5 points when the scroll bar disappeared. The old layout also left gaps between the buttons in the game picker.

- **Mac and iPhone.** `scripts/test-mac.sh home` reproduced the vertical shift before the fix. The final run under a network-denying sandbox passed in 46.2 s. `scripts/test-ios.sh home` passed in 38.6 s on the running iPhone 18 Pro simulator with iOS 27.2. Each test tapped the edges of the three tabs once per selection and checked that the tab, Nearby and Resume frames stayed fixed. Tests repeated after creating a shared game and opening the save list. The Mac run also checked the wide layout. Both opened rules from the Fleet Duel card and the help button. The iOS `testControls` case also passed in 19.5 s, using the same test app and `xcodebuild test-without-building` for that single case. It checked difficulty, Play AI, New game and Resume.
- **Simulator selection.** With `SIM_ID` unset, the script used the existing simulator, the testing bundle and a fresh save directory. Six shell checks covered missing, single and multiple iOS devices, a paired watch and explicit overrides. The tests did not boot a second simulator. We removed the two newly installed test bundles afterward and verified the original simulator was still running.
- **AeroRoute recovery.** `scripts/test-ios.sh route` reused the same iPhone simulator. It completed in 97.8 s. The full four-player run that timed out on build 6 passed without a timeout change. The saved row showed “You · P1 SIN”. Selecting it restored the locked first plan with an $8 flight estimate. P1 finished fourth, kept the same number in Beijing on rematch and joined another group as P3. The app and three Swift clients on the Mac agreed on $365, $444, $446 and $456 after 15 rounds, code `9DEA7C`. This checks one simulator and three local peers. Four physical devices remain untested.
- **Builds.** Strict formatting, the SwiftPM warnings-as-errors build and debug builds for Mac, iOS Simulator and unsigned iOS passed. The default suite passed 49 cases with 16 opt-in tests skipped. With `AEROBOARD_NETWORK_TESTS=1` and `AEROBOARD_VERIFY_LIBRARY` pointing to the Mac Matches directory, `swift test --skip-build -j 2` passed 60 of 65 cases and skipped the five peer UI cases. The iPhone simulator AeroRoute peer case ran separately above. The remaining four peer UI cases passed with build 6 and were outside this focused home check.
- **Installed builds.** Both signed release bundles passed deep strict signature validation with their previous signing identities. The M4 MacBook Air on macOS 27.2.1 launched build 7 with all seven JSON save hashes unchanged. The read-only library test verified all seven records, including five signed matches. The eighth file was the `.writer` lock. CoreDevice reported 0.5.0 (7) on the iPhone 16 Pro running iOS 27.2.1. All six visible save files kept their relative names, sizes and modification dates.

For a physical touch check, switch games repeatedly on the iPhone, including near the lower edge of each label. Confirm that a single tap selects the intended game and that Nearby and Resume stay in place. Repeat on iPad in both orientations when available. Physical touch behavior and VoiceOver remain to be checked.

## AeroRoute 0.5.0 (6) · Learn while playing

18 December 2026, Singapore time. The two physical games below exposed two questions that remained after 30 rounds of play. Which airline am I running? Why did six people on the map produce four dollars of profit? Build 6 keeps rules 1, the existing group protocol and the format 4 saves.

### Checks against the two games

- Replayed both recorded plans using the updated settlement code. The totals remained $408 and $518 in `0960` and $493 and $494 in `E58D`. For P1 in `E58D`, the new forecast before and after buying a plane with the last action showed $495 and $493. Replaying each alternative against the other player's actual orders produced those same values.
- On an M4 MacBook Air running macOS 27.2.1 and an iPhone 16 Pro running iOS 27.2.1 we upgraded the signed 0.5.0 (5) release in place. Both new release signatures passed deep strict verification with the previous signing identity. CoreDevice reported version 0.5.0 (6) on the iPhone. All five iPhone saves kept the same name, size and modification time. All seven original Mac saves retained their SHA-256 hashes. This included the unfinished `90ED` game.
- On the installed Mac release, **Resume** listed P2 with Beijing in `0960` and Singapore in `E58D`. The reopened `E58D` results showed “You · P2 · Singapore”, first place and $494 separately from P1's $493. Installation and file metadata alone cannot verify how the new controls look on the physical iPhone.

### Automated checks

- Strict Swift formatting, the SwiftPM warnings-as-errors build and Mac, simulator and unsigned device debug builds passed. The default suite ran 49 of 65 tests. The opt-in network run passed ten more, including 15 rounds at each player count. The read-only library check verified seven local files including five signed histories. The [release simulation](aeroroute.md#classic-starting-offices) reran 3,000 games for each player count. All nine mean asset values and victory shares matched the published table at its displayed precision.
- The rules tests verify the $4, $8 and $6 profits with one, two and three planes, a purchase that leaves service unchanged, changed competition, both seats needed by a transfer, rotating shared demand and a final idle purchase. History tests cover the local player's sealed orders before and after restoration and the absence of those orders on shared screens.
- Early captures of the short Mac window and iPhone SE showed the lower edge of **Lock plan** clipped. A wide Mac screenshot also caught a truncated amount even though the accessibility value was correct. The map now uses the remaining height after controls and the receipt reserves the width of its amounts.
- **Mac.** The network-denied local UI test took 59.5 s. Starting without opening the guide, it checked P1, P2 and P3, then put three planes on SIN–BKK. Six filled seats and three empty ones gave $6 instead of $8. Undo restored $8. The four-player UI run took 104.7 s, including a quit with a locked plan, rejoin, another peer dropping out, rematch and joining a new group as P3. The four histories and scores agreed at $365, $444, $446 and $456, code `2B3750`. The second capture showed the full $6 less $2 and $12 less $4 calculations. A final Mac run with extra identity checks passed in 107.6 s (code `D9AA10`). It checked “You · P1 SIN” and $29 in the save list, P1 after rejoining, the player number and fourth place in the same visible result, and P1 in Beijing on rematch.
- **iPhone SE (3rd generation) simulator.** The local UI pass took 65.9 s after launch. The 375-point layout kept both end airports, the new identity label, the estimate, Open and Lock plan inside the screen. The test confirmed that buying a plane left the $4 flight estimate unchanged, assigning a plane changed it to $8 and Undo brought back $4. This pass preceded the extra third-plane UI assertions.
- **11-inch iPad Air (M4) simulator.** Local play took 145.6 s. We checked that rotating to landscape kept the two-plane plan at $8 and that Undo returned it to $4. The third plane and Undo were checked again in portrait. The four-player test took 157.2 s, including relaunch with locked orders, recovery and a rematch. The app and three independent Swift clients agreed on $365, $444, $446 and $456, code `805E05`. The result read “You · P1 · Singapore” and “4th place · $365”. The rematch kept P1 and moved the office to Beijing. The test then joined another group as P3.

The iPhone 16 Pro simulator exposed a test startup issue. On the first cold run of `scripts/test-ios.sh route`, XCTest reported a stalled waiter in UITests-Runner before test setup. After rebooting that simulator, the next attempt hit the 180 s test rendezvous limit before the runner published `AeroBoard.ready`. Neither attempt reached an invitation. In a third run the simulator invited three peers and quit with its plan locked. The peers' 30 s wait expired during relaunch. A simulator capture showed the saved game row “Round 1 · Nearby · You · P1 SIN” and $29. We did not observe selection of that row before the timeout, so this run gives no measurement of recovery time after selection. No game or test timeout was changed. We stopped another SE simulator during installation as the Mac's load rose. We shut down and removed only the temporary simulators. We completed the same test with the extra identity checks on an already running simulator in build 7.

### Test coverage and devices

Across runs, all 65 SwiftPM tests passed on at least one configuration. The simulator peer cases passed on iPad. We used `--skip-build` for the opt-in network tests after building the debug test bundle. On the Mac we used `scripts/test-mac.sh` with `route-local`, `route` and `fleet`. On the iPhone SE and 11-inch iPad simulators we used `SIM_ID="$SIM_ID" scripts/test-ios.sh route-local`. On the iPad simulator we reused the isolated install with the [compiled XCTest command](#aeroroute-interface) for `testRouteSimulatorAgainstGroup`, `testFleetSimulatorAgainstMac` and `testSimulatorAgainstMac`. These timings include UI automation. The three other AeroRoute participants ran as Swift clients on the Mac.

Both Mac and iPad simulator Fleet Duel runs verified the same 21 shots on both sides, in 90.2 s and 99.7 s respectively. Nearby Reversi on the iPad simulator took 114.8 s. The position after two moves survived three interruptions, with 2.00 s, 1.28 s and 1.26 s from activation or Resume to recovery. The final result matched at Black 19, White 45 after 62 actions.

### Next physical playtest

Have a new player open **AeroRoute** without opening the guide. Ask them to identify their number and city, point to the price of a ticket and flight cost, compare a second plane with a third, and distinguish a purchase from a deployed flight. Confirm the same seat and new city after a rematch. Check VoiceOver, legibility, hit targets and understanding of estimated versus final income on the phone. Repeat with three and four devices using the [physical group checklist](#aeroroute-on-three-and-four-physical-devices).

## AeroRoute 0.5.0 (5)

18 December 2026, Singapore time. Development machine running macOS 27.2.1 (26B131), Xcode 27.2 (27B52) and Swift 6.4.2 on Apple silicon. The [original PDF](AeroRoute.pdf) supplies the route map and the example earnings. The [rules](aeroroute.md) specify the multi-airline economy and starting-office measurements.

### Builds and compatibility

The Mac, generic simulator and unsigned iOS debug builds succeeded, as did the Mac and unsigned iOS release builds. All five contained the three bundled covers, the shared Bonjour service, the new usage description and version 0.5.0 (5). The iOS builds target iOS 17 or later, device families 1 and 2, portrait on iPhone and all four orientations on iPad. The unsigned iOS release contained 7,370,224 bytes before signing or store processing. Both Mac builds and the generic simulator build passed `codesign --verify --deep --strict`. The Mac release included arm64 and x86_64. We unpacked the local ZIP, compared it byte-for-byte to the build and verified the ad hoc signature again. The [physical game](#physical-aeroroute-between-iphone-and-mac) used development-signed release builds.

Strict Swift formatting and the SwiftPM build with warnings treated as errors passed. The default run executed 46 of 62 tests. With `AEROBOARD_NETWORK_TESTS=1` and `AEROBOARD_VERIFY_LIBRARY` pointing at the existing Mac Matches directory, 57 ran with no failures. The read-only check verified four earlier records including two signed matches. All five remaining tests passed with the UI runners. Together the runs cover 62 distinct SwiftPM tests. We repeated the 57-test group on the final compiled test bundle and verified the same four existing saves again.

### Airline rules and recovery

- Six rules tests check two-action plans, airport ownership, all six actions, the page 4 profits, all 256 possible four-airline deployments on one route across demand 3 through 10, hub priority, available seats, ties and the round limit. The release-mode simulation ran 3,000 games for each group size. The policy is confined to tests.
- Five history and local-engine cases cover locking before disclosure, verifying a missing suffix, idempotent and out-of-order updates, conflicting valid signatures, wrong identities and seats, bad openings, storage conflicts, damaged files and 15-round local games for every group size. The tests feed a full four-player signed game into the frame parser a byte at a time and verify the saved final result. One such history of 60 signed orders occupied 15,132 bytes including framing, within the 32 KiB payload limit.
- Six independent-client network cases passed over actual Bonjour and TLS on this Mac. Two, three and four players completed 15 rounds with equal boards and digests at every settlement. Tests exercised refusal, crossed invitations, a guest leaving a full lobby and rejoining in a different seat, rejection of the old roster, guest suspension, an inviter restart with a sealed plan, unanimous and declined rematches and reverse-order restart of all four clients after two plans locked.
- In the network suite the two-player game settled at $469 and $482 (digest `019F10`), the three-player game at $503, $397 and $489 (`3F9404`), and the four-player game at $318, $447, $419 and $437 (`5F4212`). The test compares full digests and boards. These six-character abbreviations are the values the players would see.
- The automated network cases verified deterministic replay and agreement across separate engines and stores on one Mac. See [physical group checks](#aeroroute-on-three-and-four-physical-devices) for the remaining router-free discovery and recovery tests.

### AeroRoute interface

The UI suites use the separate `.testing` app, a new save directory and the procedures in [Verification](../README.md#verification). Both simulators run iOS 27.2. Durations include XCTest gestures and waits. They do not measure network latency or family play time.

- In **Same device**, three players shared one screen. We checked 12 city buttons and 16 markets, opened two routes, changed a draft, handed the game to P2, reopened that handoff through Resume, bought a plane, skipped P3's turn and inspected the standings. We also exercised hub upgrades, closing a link, moving a plane and Undo. The Mac test ran with network access denied.
- In **Nearby**, the app invited three independent Swift clients, verified the three pairing codes and started with four airlines. After P1 locked the first plan, XCTest terminated the app. The three remaining players saw the disconnection. Opening the saved game restored the same four seats with only P1 locked. A second interruption during round three suspended P4 and froze submission until that guest returned. The three clients and UI app had to agree on every saved order, asset total and final digest, and rotate offices for the rematch. The app then joined a new group as P3 in Hong Kong. Its two aircraft carried six passengers from Shanghai to Hong Kong, earning $8 in the first round. One UI test initially lost its final signal when the runner cleaned up. The two test processes now confirm completion before removing their files.
- First screenshots revealed cropped airport codes, a clipped Lock plan control on short windows and final scores below the fold. Short windows now reserve space for controls. The phone shows a compact ranking above the itemized accounts. The wide layout puts all four accounts beside the winning airline. Each group test checks that all four totals are in the window.
- A cold iPad simulator boot took 41 s before app installation and additional time to start XCTest. The first landscape attachment caught the rotation animation. A later four-player run stopped in round four when XCTest reported a transient width of 460.37 pt after the orientation event. The test now waits for two stable readings at native size with the same minimum dimension check. It also verifies the position of the bottom airport and the lock button.
- On Mac, two runs stopped on Home before the first invitation. The mid-height drag coincided with the scroll indicator on the right side of a 482 × 577 window and the window stayed narrow. The test now drags beside the title bar, verifies that the width changed and reports an early exit of the UI runner separately from a missing coordination file. No network timeout was changed.

| App and hardware | Three people sharing a screen | Four-player Nearby test | Final digest |
| --- | ---: | ---: | --- |
| iPhone SE (3rd generation) simulator | 42.2 s | 100.2 s | `FFB746` |
| 11-inch iPad Air (M4) simulator | 55.3 s | 124.1 s | `6E3CC4` |
| M4 MacBook Air | 45.7 s | 111.6 s | `E76A03` |

All three runs used the same plan sequence. The final assets in seat order were $365, $444, $446 and $456. The Kuala Lumpur airline won. A new group has fresh keys. Each match has its own ID and every locked Nearby plan has a fresh salt. Compare the digest across participants in the same game.

For the iPad repeat we kept the installed test app, rebuilt the test runner with the `xcodebuild build-for-testing` step in [test-ios.sh](../scripts/test-ios.sh), and invoked the compiled SwiftPM test directly while the Mac tested Fleet Duel. This used the same test function without waiting on the SwiftPM build lock.

```sh
AEROBOARD_SIMULATOR_TEST=1 SIM_ID="$SIM_ID" xcrun xctest \
    -XCTest AeroBoardCoreTests.PeerUITests/testRouteSimulatorAgainstGroup \
    .build/debug/AeroBoardCoreTests.xctest
```

### Reversi and Fleet Duel regression checks

On the iPhone SE simulator, the three offline tests passed in 111.9 s. Nearby Reversi finished with Black 19 and White 45 after 62 actions. The same position at move two survived a background interruption and two terminations. Recovery after activation or selecting the save took 1.51 s, 1.87 s and 1.31 s. The peer test took 96.7 s. Fleet Duel verified identical records on the two clients after 21 shots in 99.0 s.

The three offline iPad Reversi tests passed in 194.2 s. During shared play the test rotated through all four orientations, reopened the game on White’s turn, completed the board and started a rematch. The iPad Nearby test passed in 108.4 s. It recovered after activation or selecting the save in 2.03 s, 1.96 s and 1.30 s. Both players agreed on Black 19 and White 45 after 62 actions.

The network-denied Mac Reversi test passed in 83.6 s. It included offline computer play and a shared board with pointer and keyboard input. The Mac Fleet Duel test passed in 89.6 s. It verified both signed histories after 21 shots.

On the iPad simulator, Fleet Duel passed in 107.1 s. Both charts were visible in landscape. Rotating to portrait kept the F2 target. The game resumed from disk after four shots. The clients verified matching records after 21 shots, with the iPad winning 9–2. Both temporary simulators were shut down and deleted after the checks.

### Physical AeroRoute between iPhone and Mac

On 18 December 2026 at about 22:18 Singapore time, we upgraded an iPhone 16 Pro running iOS 27.2.1 and an M4 MacBook Air running macOS 27.2.1 in place from 0.3.0 to 0.5.0 (5). Both release builds came from `e4325da` and passed strict signature verification. Developer Mode was enabled on the phone. Local Network access worked on both devices.

The iPhone invited the Mac through **Nearby**. Both players compared all 12 pairing characters and accepted. Game `0960` ran from about 22:19 to 22:22:43, including planning and explanations. All 15 rounds finished without a manual reconnect. Both players confirmed the same asset totals and result code `150629`.

| Player | Office | Cash | Planes | Airports | Routes | Total assets |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| P1 · iPhone | Singapore | $338 | $51 | $8 | $11 | $408 |
| P2 · Mac | Beijing | $454 | $48 | $7 | $9 | $518 |

Both devices saved the game. The Mac's four previous files retained their SHA-256 digests. The two previous iPhone saves retained their names, sizes and modification times. The read-only Mac library test verified five matches, including three signed histories. Replaying the 15 rounds reproduced both totals.

The first-time player finished the game but still needed an explanation of the numbers on the map. In the first round, six people wanted to fly SIN–BKK. One plane sold three $2 tickets and cost $2 to fly, earning $4 before one-time purchases. By round four, five of the eight planes were idle. The distinction between buying an aircraft and assigning it to a route is worth checking in the next playtest.

In rematch `E58D` the iPhone remained P1 and switched to Beijing. The Mac remained P2 and switched to Singapore. The players finished 15 more rounds at 22:32:09, about five minutes after the rematch opened. The agreed Mac archive and screen showed Beijing $493 and Singapore $494, code `788060`. The phone's result code was not checked separately. The player could not tell which number identified their seat.

In the last round P1 added a plane to SIN–CGK and then bought another plane. We replayed the public orders in memory twice. The recorded plans reproduced $493 and $494. Omitting only the final $5 purchase left P1 with $495 and P2 with $494. Both runs earned the same $56 and $60 on flights. The last idle plane added just $3 to fleet value. No save was changed.

We did not record Wi-Fi association, Bluetooth, airplane mode, cellular, hotspot, internet or cable status, or the path used by the game. Router-free operation, deliberate interruption and recovery, and three- and four-device groups remain unverified on physical hardware.

## iPad and same-device Reversi 0.4.0 (4)

18 December 2026, Singapore time. The Mac, simulator and unsigned device debug builds succeeded. All iOS products declare device families 1 and 2. The processed plist keeps iPhone in portrait and lists all four iPad orientations. The 0.3.0 baseline had only family 1 and opened in an iPhone compatibility window on the 11-inch iPad Air simulator.

`PROFILE=release scripts/apple.sh device` also produced an unsigned universal build with a minimum OS of 17.0, the iPad icon entry and both cover illustrations. Its files totaled 5,041,789 bytes before signing or store processing.

### Rules and saves

Strict formatting and compilation with warnings treated as errors passed. The default SwiftPM suite ran 35 of 43 tests. With network tests and the read-only library check enabled, 40 ran with no failures. Three peer UI tests use separate runners. The library check replayed all four original Mac games, including two signed games.

The shared-board test rejected illegal and stale input, suspended and reopened on White’s turn, and finished the game with forced passes. Each move was checked against the rules. Replaying the save reconstructed the exact position. A rematch created a new ID with Player 2 as Black and kept the completed game intact. A separate test left a computer game during search and played both colors on the new board.

### Simulator and desktop procedure

The host was an M4 MacBook Air on macOS 27.2.1 with Xcode 27.2 and Swift 6.4.2. The 11-inch iPad Air (M4) simulator ran iOS 27.2. All UI tests used the separate `.testing` bundle with disposable libraries. No physical device was updated for this milestone.

We used the build, install and test steps in [the verification scripts](../README.md#verification) separately so the simulator could reuse compiled products. We ran individual UI cases with `xcodebuild test-without-building` and ran peer tests with `swift test --skip-build` after `swift build -j 2 --build-tests`. The simulator and a second local Swift client share the host network. Timings include UI automation and do not measure network latency.

On the first iPad run we stopped the simulator during installation under high host load. A later Fleet Duel attempt stalled in XCTest before the app launched. On Mac a previous test had left the window at its minimum width, so a relative shrink had no effect. The resize test now establishes a wide starting layout.

Changing the simulator destination from iPad to iPhone exposed a build cache problem. Xcode replaced `Assets.car` and the previous signature failed strict verification. `scripts/apple.sh sim` now builds for the generic simulator destination. `SIM_ID` still selects the test and launch device. Building for the phone, tablet and phone again retained the same catalog SHA-256 hash and passed `codesign --verify --strict` each time.

### Shared Reversi

All three offline iPad UI tests passed in 399.1 seconds. They exercised rules, Easy and Hard restarts, a Medium game with a cold resume (Black 7, White 57), and a full same-device game. The test logs recorded all four interface orientations.

The tester opened Home in portrait, rotated to landscape, played C4 in Same device, switched to opposite-facing scores and returned to portrait. Both edges showed the player numbers and scores. Turning the iPad upside down preserved White’s turn and kept all four corners inside the window. After termination the saved game showed White to play. Playing C3 and rotating to the other landscape orientation preserved both moves. After 60 placements White won 45–19. Rematch started at 2–2 with Player 2 as Black.

On the iPhone SE (3rd generation) simulator with iOS 27.2, `scripts/test-ios.sh` passed all three offline tests in 159.3 seconds. The compact layout kept all four corners in view. Medium finished 7–57. The local game accepted C4, resumed on White’s turn after termination, accepted C3 and allowed a restart.

On Mac, `scripts/test-mac.sh offline` ran the game under a sandbox denying network access. The test played a full Medium game (Black 10, White 54), reopened it during play, and used both click and Return for a two-player opening. C4 and C3 left three discs on each side with Black to play. Dragging the window edges from wide to narrow and back kept the board visible and moved the status panel to the right in the wide layout. The test took 100.6 seconds.

### Nearby Reversi

The iPad simulator played the Mac engine over Bonjour and TLS. At move two the UI test backgrounded the app once and terminated it twice. Reopening the board recovered the same signed position and legal squares on all three attempts. From activation or the Resume action to the peer observing agreement took 2.38, 2.92 and 2.56 seconds respectively. Launching and selecting the save before the two cold resumes took another 25.37 and 12.41 seconds under host load. Both sides finished on action 62 with Black 19 and White 45. The peer test passed in 226.7 seconds including rematch and the separate local continuation.

### Fleet Duel

On the iPad simulator, game `C111` finished 9–3 after 21 shots with digest `4EFA57`. The peer test took 125.3 seconds and verified both saved histories. During setup the left chart showed only untried water. Dragging the Scout on the right changed its position. With the fleets locked, both charts stayed visible and only Targets accepted shots. Tapping B2 on My fleet left the F2 aim intact. Rotation to portrait switched to a single chart and back to landscape restored both charts without losing F2.

The test terminated the app after shot four, resumed from disk, checked the saved ripple at E1 and sank the Flagship. After shot twelve, portrait showed My fleet on request. Rotating back restored both charts and the Fire control. Rematch reversed the first player. The test also checked a disconnected rematch and reopening the completed game. An earlier test read stale window bounds immediately after the orientation event. The test now waits for the new bounds before checking the charts. No networking timers changed.

The Mac UI and a second Swift client verified matching histories after 21 shots in 107.9 seconds. The wide layout showed 36 target squares and 36 private squares. Only the right chart accepted deployment and only the left accepted shots. The test used a drag, keyboard aiming and Space to fire. It terminated and resumed after four shots, shrank the window to inspect My fleet, then widened it to continue with both charts visible. The UI reported Victory, 9–2. Rematch reversed the first player and leaving the second game produced a paused save.

On the iPhone SE simulator, game `38BB` used the two chart buttons. Deployment, a cold resume, switching to My fleet, returning to Targets and firing all worked. The two clients verified their signed histories after 21 shots. The result was 9–3 with digest `9C49A3`. The peer test took 99.0 seconds. Both temporary simulators were shut down and removed after testing.

## Fleet Duel 0.3.0 (3)

18 December 2026, Singapore time. Same M4 MacBook Air, Xcode 27.2, Swift 6.4.2 and iOS 27.2 simulator as the Swift build below. Test clients use temporary identities and their own libraries. The simulator and Mac share host networking.

### Installed development builds

Both Release builds of `org.minifish.aeroboard` passed strict code-signature checks with the existing development team. The sum of file sizes inside the signed app bundles was 4,504,575 bytes for iPhone (arm64) and 7,759,246 bytes for Mac (arm64 and x86_64).

- At 17:01 the iPhone 16 Pro on iOS 27.2.1 accepted the in-place upgrade from 0.2.0 (2). CoreDevice listed 0.3.0 (3) afterwards. The existing E82D game still matched the Mac’s full match ID. Its filename, size and modification time were unchanged. The phone’s private save stayed on the device. A launch request while locked returned CoreDevice error 10002. The player later opened the app on the phone and played the match below.
- At 17:02 the signed Mac app was installed at `~/Applications/AeroBoard.app`. The three existing saves were byte-for-byte unchanged. On launch, Resume listed E82D at move 42, Black 30 and White 12, plus both completed AI games. The Fleet Duel home screen offered Nearby, Resume and rules without an AI option.

### Physical Fleet Duel between iPhone and Mac

At 17:12 the iPhone 16 Pro (iOS 27.2.1) invited the M4 MacBook Air (macOS 27.2.1). The player used the phone and Codex operated the installed Mac app through its regular controls. Both sides compared all 12 characters before accepting. The Mac shuffled and locked its ships, the phone fired first at A2 and the Mac responded at C3. The Mac sank the Flagship at E3, the Scout at F6 and the Cutter at A1.

At 17:16 both players confirmed the same result for game `0C3E`. The Mac still displayed Connected after the final shot and required no manual reconnection.

| Screen | Own hits | Opponent hits | Shots | Displayed digest |
| --- | ---: | ---: | ---: | --- |
| iPhone, reported by the player | 7 | 9 | 26 | `787C72` |
| Mac, observed in the app | 9 | 7 | 26 | `787C72` |

The Mac saved the game at 17:16:12 (17,926 bytes). The [read-only library check](../README.md#verification) then replayed all four Mac games, including both signed matches, with zero failures. The phone’s final result was confirmed on screen only.

Local Network access worked on both devices. Wi-Fi association, Bluetooth, cellular, airplane mode and the actual network path were not recorded. The elapsed time includes the players’ decisions and UI operation. This run verifies a complete physical match. Router-free play, deliberate interruption and recovery still need controlled tests.

### Two-player tests

- Two Swift clients using the app’s Bonjour and TLS path invited at the same time. The second player locked first. The first client suspended during setup, resumed, fired, then closed after two shots. A new client loaded the private save and rejoined. Both sides verified the 19-shot result, compared signed histories, swapped starting roles on rematch and preserved the previous game. Leaving did not create an AI copy.
- On the iPhone SE (3rd generation) simulator, the Fleet Duel UI declined an incoming invitation, invited again and compared the 12 characters with a Mac engine client. The screen exposed 36 target squares and no unplayed opponent ships. The test fired a miss and a ripple, terminated the app at four total shots and reopened the saved game. It checked a sunk ship and both charts. The two private saves had identical signed public histories after 21 shots, with a matching final digest. The rematch changed who fired first. The other player left and the UI offered reconnection with no AI. Both the new game and archived victory remained available.
- The Mac UI passed the same 21-shot scenario in a compact 376 × 597 point window against a second Mac engine client. The test dragged a ship, shuffled and rotated with S and R, aimed with the arrow keys and Return, fired with Space, and checked that inspecting an old shot disarmed Fire. Both platforms exercised recovery from disk and opened the finished game offline.
- The Reversi simulator suite rejoined the same two-action position after a background interruption and two cold launches. The measured times from reactivation or tapping the save to a connected Mac client were 3.16, 1.70 and 1.97 s respectively. The two cold launches before tapping the save took an additional 21.72 and 23.71 s on a heavily loaded host. The game finished after 62 actions with Black 19 and White 45. Histories matched. The rematch and separate Medium copy remained independent. These are simulator automation measurements.

### Regression checks

- Strict Swift formatting, the Swift build with warnings as errors and the three debug app builds (Mac, simulator and device) passed. SwiftPM and the macOS Xcode core test target each ran 33 of 41 tests by default with zero failures. With `AEROBOARD_NETWORK_TESTS=1` and `AEROBOARD_VERIFY_LIBRARY` set to the original Mac library, SwiftPM ran 38 with zero failures and read all three existing games, including one signed game. The three UI peer tests skipped by SwiftPM ran separately via the [UI scripts](../README.md#verification).
- Fragmented 13-byte reads, lost messages and acknowledgments, conflicting histories, forged results, final disclosures and simultaneous rematch requests were exercised. A 71-shot game produced 146 signed entries. The largest measured history frame was 25,508 bytes against a 32,768-byte limit.
- Reversi controls, termination, resume and rematch passed on the iPhone SE simulator. The offline UI tests reused the Fleet test build with `xcodebuild test-without-building`. The game ended at Black 7, White 57. On Mac, `scripts/test-mac.sh offline` denied network access to the app and exercised pointer input, keyboard input, resize, resume, a complete game (Black 10, White 54) and rematch.

### Test environment

An initial simultaneous simulator startup placed the host under memory pressure. The test simulator was stopped before its runner started. A subsequent run on the dedicated simulator completed. A separate macOS WidgetRenderer crash dialog intercepted a desktop test click before the game opened. The Mac UI driver needed a writable rendezvous directory inside its runner container, the window frame for pointer positioning and support for accessibility values as well as labels. The final desktop run passed with those changes.

The [physical test checklist](#physical-checks-still-required) covers two iPhones and an iPhone with a Mac. No simulator or same-host test can establish router-free play.

## Swift build 0.2.0 (2)

18 December 2026, Singapore time. The host was an Apple M4 MacBook Air (Mac16,12, 16 GB), macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2 in Swift 6 mode and iOS SDK 27.2. The iPhone SE (3rd generation) simulator ran iOS 27.2 (24B8117). Simulator networking uses the host. These checks cannot establish router-free discovery or airplane-mode operation.

### Signed apps and physical recovery

Both Release apps passed `codesign --verify --strict`. Adding the file sizes inside each development app bundle gave 2,772,749 bytes on iPhone (arm64) and 5,021,928 bytes on Mac (arm64 and x86_64). These measurements include assets and signing files. Store download sizes and runtime memory were not measured.

The registered iPhone 16 Pro on iOS 27.2.1 accepted an in-place development update of `org.minifish.aeroboard` from 0.1.0 (1) to 0.2.0 (2). CoreDevice returned the new version after installation. A background launch request while the phone was locked returned CoreDevice error 10002. After unlock, the launch succeeded and the running executable matched the updated app’s container. The phone’s separate UI comparison app was left alone.

The one shared save had the same filename, byte count and modification time before installation, after installation and after launch. Its full match ID matched the Mac’s 42-action save. The phone’s private key stayed on the phone.

At 16:06 both updated devices opened that game. The Mac’s first search had already paused while waiting for the phone. With the phone opening Resume and the Mac using Reconnect, the Mac went from Reconnecting to Connected at action 42, Black 30 and White 12, last placement White E7. The app enables play only after checking the saved opponent key, signed history and matching ready stamp. No pairing prompt or new move was needed. The Mac file remained format 1 with 42 actions. This checks recovery across the upgrade, including the phone’s original key. It does not measure connection latency.

Local Network access worked on both devices. A Mac `nettop` sample showed the established connection on `en0`. Radio settings and association on the phone were not controlled. This run gives no evidence of router-free discovery, airplane mode or a full physical game on protocol 2.

Xcode rejected selecting its managed provisioning profile in Manual mode. The command-line local signing path uses Xcode’s unsigned output, the matching installed Apple Development identity, the supplied profile and the app and team identifiers. Strict signature and entitlement checks passed before installation. No portal registration was needed for this device.

### Automated checks

Strict Swift formatting and a SwiftPM build with warnings treated as errors passed. The three default `scripts/apple.sh` builds produced a native macOS app, an unsigned iPhone app and a universal simulator app. Xcode listed two matching Mac destinations. The built executable’s load commands confirmed macOS 14 as the minimum target.

The Mac Xcode scheme and plain `swift test -j 2` each ran 25 core tests and skipped five opt-in cases with zero failures. SwiftPM with `AEROBOARD_NETWORK_TESTS=1` and `AEROBOARD_VERIFY_LIBRARY` ran 29 tests with zero failures in 42.253 s. The remaining case runs separately on an iOS simulator.

- Rules and AI passed opening, invalid action, wraparound, eight-direction capture, pass, early termination, draw, cancellation and deterministic self-play at all three budgets. The independent coordinate-based implementation checked both sides at every position along 24 generated games. A C4 opening on Medium received E3.
- Storage tests passed full legal replay including passes, three canonical digest vectors, exact version 1 import, upgrade on a successful change, key continuity, stale writer rejection, wrong checksum, incompatible format and invalid replay with a recomputed checksum. A read-only check of the existing Mac library verified three games, including all signatures of the 42-action human game. The test uses `AEROBOARD_VERIFY_LIBRARY` and prints only counts.
- In-memory framed sessions passed fragmented transfers, duplicates, stale frames, invalid signatures and moves, lost moves and receipts, incompatible versions, failed writes, mismatched identities, conflicting signed histories and simultaneous rematches. A full game interrupted repeatedly still produced identical signed histories. Separate AI copies did not contain network identities.
- `AEROBOARD_NETWORK_TESTS=1 swift test -j 2 --filter NetworkTests` ran the production browser, listener, TLS and two engines on this Mac. Three cases passed. One pair resumed at move 2, completed 62 actions with Black 34 and White 30 and verified both signed histories on disk. A second pair crossed invitations, remained connected for six idle seconds, then resumed with a newly created client loading the old save. A mismatched confirmation followed by cancellation left both libraries empty.
- `scripts/test-mac.sh offline` passed in 72.283 s of XCTest time. The same sandboxed process had networking denied throughout. It opened an empty profile, used the pointer and keyboard, resized the window, checked all corners, returned Home, resumed, finished Black 10 and White 54 after 65 actions, then started a color-swapped rematch. The sandbox simulates denial at the process boundary. The Mac’s radios remained enabled.
- `SIM_ID="$SIM_ID" scripts/test-ios.sh` passed both SwiftUI tests on the SE. The controls test took 53.707 s. The full game took 117.789 s including UI automation, termination and relaunch. The tests checked rules, level switching, restart, 64 visible squares, four legal targets, the C4 reply, resume, Black 7 and White 57, then rematch. The home screenshot showed the bundled illustration and Nearby first. The resumed screenshot showed E3, Black 3 and White 3, four targets and the full board. XCTest runtimes include waits and application launches and do not measure move latency.
- `SIM_ID="$SIM_ID" scripts/test-ios.sh nearby` passed the remaining SwiftPM case and the iOS Nearby UI test. All 30 core and integration cases ran successfully across the suites, with four UI cases on iOS and Mac combined.

Reproduce these runs with the [build and verification commands](../README.md#verification). Both UI suites use a separate debug application identifier and a fresh save directory. The simulator peer test exchanges user-visible labels, pairing codes and test progress in the test runner’s container. All gameplay uses the app’s TLS channel. The harness reads the test saves independently to compare the histories.

### Simulator to Mac recovery

The SE simulator and a Mac client of the production Swift engine discovered each other, declined an invitation, invited in reverse and verified the same code. After two moves, the simulator went to the Home Screen once and terminated the app twice. Each time the Mac observed the disconnection, recovered the exact position and the simulator showed the same legal moves. Neither side needed a new pairing code or a manual Reconnect.

| Interruption at action 2 | From observed loss to UI recovery action | From UI recovery action to Mac Connected |
| --- | ---: | ---: |
| Return from Home Screen | 0.003 s | 2.100 s |
| First relaunch and game selection | 15.222 s | 1.858 s |
| Second relaunch and game selection | 18.906 s | 2.603 s |

The UI runner wrote a timestamp immediately before activating the background app or tapping the saved game. The second interval includes XCTest input, app work, discovery, TLS and synchronization. None of these values measure individual moves.

Both sides finished after 62 actions with Black 19 and White 45. The two on-disk signed histories and confirmed stamps matched for the completed game and the color-swapped rematch. Leaving the rematch paused input. The iOS player explicitly created a local AI copy, verified two separate Nearby saves and one copy and reopened the original final score without starting discovery.

Two earlier attempts failed under heavy host load. The first passed background recovery but the test driver stopped waiting after 30 seconds during a cold launch. In the second the XCTest runner stalled before the game started. The scripts now prebuild the test targets and the Mac client before the test, reduce simulator lookups and allow the app’s existing 45-second recovery window. The successful UI test took 160.509 s. The outer SwiftPM test took 296.072 s including runner startup. The app’s recovery deadline was unchanged.

## Earlier physical evidence, protocol 1 only

The following measurements are from 17–18 December on the same M4 Mac and an iPhone 16 Pro running iOS 27.2.1 (24B156). They inform the current heartbeat policy. The Swift implementation uses a new handshake and still needs the same physical direct-path test.

- Developer Mode, device trust and development signing were enabled. Local Network worked on both devices. The original invitation occurred over a shared LAN. After unplugging USB and leaving Wi-Fi enabled on the phone without joining the home network, the saved game resumed on a direct path. The Mac retained its internet connection. Initial local permission states and the phone’s airplane mode, cellular, Bluetooth and hotspot settings were not fully recorded.
- The first direct session repeatedly stalled. The Mac observed eight drops and 2.09–2.57 s of idle time before the direct interface disappeared. Two move confirmations took roughly 19 and 14 seconds including recovery.
- With a one-second heartbeat on the Mac, one established direct connection lasted from 00:04:27 through 00:09:28 without a reconnect. A move arrived after 117.34 s of thinking time. The players reached action 42, including four forced passes. The Mac’s read-only observer sampled its atomic saves approximately every 3 ms. Pending-to-confirmed time includes remote validation, storage and the reply. It excludes user and automation time before the move.

| Previous direct session | Samples | Min | Median | Max |
| --- | ---: | ---: | ---: | ---: |
| White placements, actions 10–42 | 13 | 44 ms | 60 ms | 342 ms |
| Manually played subset | 10 | 47 ms | 60 ms | 342 ms |
| Automatic White passes | 4 | 38 ms | 74 ms | 361 ms |

## Physical checks still required

Use the [installation procedure](../README.md#install-on-a-physical-iphone-or-ipad) to put the current build on all participating devices. Keep the same signing team for upgrades and use dedicated test devices for clean installs. Never remove an installation containing someone’s games.

### AeroRoute on three and four physical devices

- Use 0.6 on every device. Log model, OS, build, Local Network permission, Bluetooth, airplane mode, Wi-Fi association and whether a cable, hotspot, LAN or internet connection is present. Record each invitation, recovery time and unexpected disconnect. Keep live pairing codes and private saves out of the report.
- First try **Same device** with all radios off. Choose three players. Send P1 to Bangkok from Hong Kong, then hand off to P2. Check that P2 sees the initial 91 passengers and cannot read P1's choice. Have P2 fly Bangkok–Kuala Lumpur. Force quit before P3 plays, then use **Resume** and pass as P3. Expect 85 waiting and scores of $3, $1 and $0. Check the map and bottom controls in portrait, landscape and a narrow window. Check VoiceOver, touch, large text and Reduce Motion.
- Repeat **Nearby** with two, three and four devices. Include a group of iPhones and a mixed iPhone, iPad and Mac group. Where permitted, put iOS devices in airplane mode and then enable Wi-Fi without joining a network. Use no router, internet, hotspot or cable for the direct test. Disconnect the Mac from any LAN while keeping Wi-Fi enabled. Verify actual association on each device before recording router-free evidence.
- Have one player invite each other player individually. Decline once, then compare every fresh 12-character code in person and accept only if equal. Check that the group number and seat count agree, and that each device shows a different seat. Start with all intended players present.
- Pass on one device before the others choose. Confirm that only readiness appears elsewhere. Take a guest to the background and check that the whole group pauses. Resume and verify the locked choice on the returning device. Terminate the first inviter, reopen the same saved game and check the other players recover. Leave the group idle for at least two minutes and record any unsolicited pause.
- In one game, have everyone pass except a player who waits before flying. Confirm that the game continues and a player who passed can fly next. Have everyone pass together with passengers still waiting. In another game seat all 91 passengers. In both, compare the ending reason, ticket fares, airport fees, scores, winners and six-character result digest. Decline one rematch, then have everyone accept the next. Check that all players keep their number and start from Hong Kong, and the prior game stays in Resume. For a Classic save, finish under the old rules and check that a rematch starts the new game. Ask first-time players what the numbers and checkmarks mean and why their score changed when a rival entered.

### iPad

- Use a development profile covering the iPad. Check a full-size window in portrait, upside-down portrait and both landscape orientations, then resize a window across the point where two charts become one. Verify the home cover, help, saved games and Nearby controls stay reachable. Check VoiceOver and Reduce Motion.
- With radios off, start **Reversi → Same device**, play C4, rotate while White is to move, then terminate and resume. Try **Face to face** from opposite seats. Check that a pass hands the turn back, both edges show the same result, and **Rematch** makes Player 2 Black.
- Pair iPad with iPhone or Mac for **Fleet Duel**. During landscape deployment, drag a ship on the right. Lock both fleets and select a target on the left. Rotate without firing, then return to landscape. Check that the selected square survives and that tapping the right chart cannot fire. Check the app switcher and VoiceOver for unintended disclosure. Interrupt the link, reconnect, complete the match and compare the displayed results.

### Offline and Nearby

1. **Cold offline play.** Before the first launch disable cellular, Wi-Fi and Bluetooth. Verify the title art, Play AI without a Local Network prompt, easy and hard restarts and a full Medium match. Terminate during a turn, resume, verify score, legal targets, pass and final status. Check touch, safe areas, VoiceOver and Reduce Motion. Repeat controls on Mac with pointer, arrows, Return and Escape.
2. **Two physical iPhones.** Enable airplane mode where permitted, then manually enable Wi-Fi in Settings. Keep both phones unassociated, with no hotspot, wired networking or internet. Record Bluetooth on each. Grant Local Network when prompted. Check fresh discovery, matching names, decline, re-invite and in-person comparison of all 12 characters. Never confirm a mismatch. Play a full game and verify both colors, final scores, move number and digest.
3. **Interruption.** Leave both boards idle in the foreground for two minutes and play another move. Separately lock one phone, terminate the app and temporarily disable Wi-Fi. Check paused input and automatic recovery. If needed open Resume, select the same match and choose Reconnect. Check matching signed history and the absence of duplicate moves. Confirm that an unrelated third identity cannot resume. Rematch and leave. For Reversi, also create a separate AI copy.
4. **iPhone and Mac.** Repeat the full Nearby run without a shared LAN. Leave the Mac’s Wi-Fi enabled but unassociated and disconnect Ethernet, USB networking and internet sharing. Check an upgraded shared save on both devices as well as a new invitation. Do not use a wired debugging path as evidence of wireless discovery.
5. **Recovery UI.** Test Local Network denial and later authorization, Wi-Fi off, a disappearing player and two simultaneous invites. Record both device models, OS and app builds, permissions, exact radio and network state, discovery and confirmation times, interruptions, recovery times and scores. Follow applicable airline and crew rules.
6. **Fleet Duel on both pairs.** First choose different games and check that the other player is absent. Then open Fleet Duel → Nearby on both devices. Accept only matching codes. Move and rotate each ship, shuffle and let the second player tap Ready first. Interrupt before the first player locks. Reopen the same four-character game and check both deployments, including which one is editable. Check private charts in the app switcher, VoiceOver labels and the response to hits and sinking a ship. Interrupt again just after Fire. Verify the target resolves exactly once and the turn passes. Finish and compare the game ID, shot count, digest, mirrored hit totals, winner and both revealed layouts with their owners. Rematch to check the other player fires first. Leave during deployment and check that only reconnect or returning home is offered. No computer should enter a Fleet Duel.

No current physical result establishes airplane-mode compatibility.
