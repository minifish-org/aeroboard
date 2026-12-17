# AeroBoard validation

## Physical acceptance protocol

Record each run separately. Use a debug build with a distinct test save directory or a fresh install. Preserve existing games. Obtain consent from both testers and follow airline rules.

1. Record hardware models, OS builds, build identifier, prior Local Network permission, elapsed times and radio states. On each phone turn on airplane mode, then turn Wi-Fi back **on** manually. Forget or leave nearby networks for this test. Check that neither device joined a network, neither is a hotspot, and neither has internet. Record Bluetooth state on both. Repeat with one Mac, with Ethernet unplugged and other network links disabled. Record prerequisites rather than assuming a particular radio combination works.
2. Open Nearby on both, allow Local Network when prompted, time discovery and compare each player's short identifier. Invite, decline, invite again. Accept only after comparing the **entire** verification code in person on both displays. Check cancellation, simultaneous invites, refusal of a mismatched code, denial of Local Network, Wi-Fi off and a peer leaving the list. Record exact errors and recovery.
3. Play through a forced pass to game end. Interrupt midway by locking one device, terminating the app and toggling Wi-Fi. Confirm play pauses. Resume the same saved game on both. Check that another player cannot resume it. Compare the board, side to move, action count, digest and final scores. Test rematch. Separately branch a paused game to AI and make sure the original is still available on both devices.
4. For the offline test start fresh with **all** radios off and no wired link. Play AI must launch without a permission prompt. Complete a game, kill and resume after a move, try all difficulties and rematch. Check small-screen taps, safe areas, VoiceOver and Reduce Motion. On Mac resize the window and play with both pointer and keyboard.

| Test | Hardware, OS | Permission, network and radios | Timing and observations |
|---|---|---|---|
| Offline fresh install | Physical iPhone pending | All radios off | Pending |
| Nearby | Two physical iPhones pending | Airplane mode, Wi-Fi on, no infrastructure | Pending |
| Nearby | Physical iPhone and Mac pending | No shared network, no internet | Pending |

A simulator, a shared LAN or two instances on one Mac cannot establish airplane-mode or router-free compatibility.

## Development host

On 2026-12-17, Apple silicon MacBook Air, macOS 27.2.1 (26B131), Xcode 27.2 (27B52), iOS SDK 27.2, rustc 1.100.1. No physical iPhone or Apple Development identity was available. The Mac's existing network and radio settings were left in place.

- `cargo run --locked --example probe` in a terminal on this Mac found both Bonjour instances at 991 ms, matched the TLS channel codes at 1.018 s and received pong at 1.019 s from process start. No app-specific permission state was inferred from the terminal. This is single-host evidence only.
- Built and launched a minimal NSH root with both package commands. The iPhone SE (3rd generation) iOS 27.2 simulator showed the native screen at 375 × 667 pt. The first Mac process lacked a visible window. Switching to an explicit NSH desktop window produced a visible 548 × 748 pt content area. An install attempted while the test simulator was shut down failed with CoreSimulator 405. Booting it with `simctl bootstatus -b` before install worked.
- iPhone SE (3rd generation), iOS 27.2, clean isolated save folder. The first `scripts/test-ios.sh` run took 59.181 s. The real NSH buttons accepted Play AI and C4, the Medium AI answered E3 (3–3), and after termination and relaunch Resume restored the game. The test tapped legal squares through a 7–57 final score, then tapped Rematch and found three legal White replies. No Local Network prompt appeared. The simulator used normal host networking. A double-digit score caused a wrapped player label in the first screenshot, so the player cards were adjusted.
- On Mac the accessibility tree listed the four legal opening buttons. Pointer C4 received E3 for 3–3, then arrow navigation and Return produced a second move followed by the AI's C5 (3–5). A longer automated keyboard run was interrupted by the desktop controller.
