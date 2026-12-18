# AeroBoard validation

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

The Mac Xcode scheme and plain `swift test -j 2` each ran 25 core tests and skipped five opt-in cases with zero failures. SwiftPM with `AEROBOARD_NETWORK_TESTS=1` and `AEROBOARD_VERIFY_LIBRARY` ran 29 tests with zero failures in 42.253 s. The remaining case uses a dedicated iOS simulator and runs separately.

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

Use the [installation procedure](../README.md#install-on-a-physical-iphone) to put the current build on both devices. Keep the same signing team for upgrades and use dedicated test devices for clean installs. Never remove an installation containing someone’s games.

1. **Cold offline play.** Before the first launch disable cellular, Wi-Fi and Bluetooth. Verify the title art, Play AI without a Local Network prompt, easy and hard restarts and a full Medium match. Terminate during a turn, resume, verify score, legal targets, pass and final status. Check touch, safe areas, VoiceOver and Reduce Motion. Repeat controls on Mac with pointer, arrows, Return and Escape.
2. **Two physical iPhones.** Enable airplane mode where permitted, then manually enable Wi-Fi in Settings. Keep both phones unassociated, with no hotspot, wired networking or internet. Record Bluetooth on each. Grant Local Network when prompted. Check fresh discovery, matching names, decline, re-invite and in-person comparison of all 12 characters. Never confirm a mismatch. Play a full game and verify both colors, final scores, move number and digest.
3. **Interruption.** Leave both boards idle in the foreground for two minutes and play another move. Separately lock one phone, terminate the app and temporarily disable Wi-Fi. Check paused input and automatic recovery. If needed open Resume, select the same match and choose Reconnect. Check matching signed history and the absence of duplicate moves. Confirm that an unrelated third identity cannot resume. Rematch and leave. For Reversi, also create a separate AI copy.
4. **iPhone and Mac.** Repeat the full Nearby run without a shared LAN. Leave the Mac’s Wi-Fi enabled but unassociated and disconnect Ethernet, USB networking and internet sharing. Check an upgraded shared save on both devices as well as a new invitation. Do not use a wired debugging path as evidence of wireless discovery.
5. **Recovery UI.** Test Local Network denial and later authorization, Wi-Fi off, a disappearing player and two simultaneous invites. Record both device models, OS and app builds, permissions, exact radio and network state, discovery and confirmation times, interruptions, recovery times and scores. Follow applicable airline and crew rules.
6. **Fleet Duel on both pairs.** First choose different games and check that the other player is absent. Then open Fleet Duel → Nearby on both devices. Accept only matching codes. Move and rotate each ship, shuffle and let the second player tap Ready first. Interrupt before the first player locks. Reopen the same four-character game and check both deployments, including which one is editable. Check private charts in the app switcher, VoiceOver labels and the response to hits and sinking a ship. Interrupt again just after Fire. Verify the target resolves exactly once and the turn passes. Finish and compare the game ID, shot count, digest, mirrored hit totals, winner and both revealed layouts with their owners. Rematch to check the other player fires first. Leave during deployment and check that only reconnect or returning home is offered. No computer should enter a Fleet Duel.

No current physical result establishes airplane-mode compatibility.
