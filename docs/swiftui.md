# SwiftUI Reversi comparison

Try the same Reversi game through a second native UI on iPhone and Apple silicon Mac. The default command still builds NSH. Each app has its own bundle ID and private save directory. Starting this build leaves games in the original app alone. An existing pairing belongs to the installation that made it. Start a **new** Nearby game when switching apps.

## Run side by side

Use the [usual toolchain and targets](../README.md#build-and-launch). The SwiftUI variant uses the Swift 6 compiler from Xcode. The same iOS 17 and macOS 14 deployment targets apply.

```sh
AEROBOARD_UI=swiftui PROFILE=release scripts/apple.sh mac run
AEROBOARD_UI=swiftui SIM_ID="$SIM_ID" scripts/apple.sh sim run
AEROBOARD_UI=swiftui PROFILE=release scripts/apple.sh device
```

The Mac app is at `target/apple/swiftui/mac/release/AeroBoard SwiftUI.app`. The iPhone command above builds an unsigned app. To install on a registered iPhone, follow the [development signing steps](../README.md#install-on-a-physical-iphone). Use the separate identifier `org.minifish.aeroboard.swiftui` for this variant. Automatic signing may register that app ID and request its own development profile.

```sh
AEROBOARD_UI=swiftui PROFILE=release IOS_TEAM="$TEAM_ID" DEVICE_ID="$PHONE_UDID" scripts/apple.sh device run
```

An existing development profile that covers this ID and the phone also works. For manual signing, leave `IOS_TEAM` unset and pass the local profile and identity.

```sh
AEROBOARD_UI=swiftui PROFILE=release IOS_SIGN_IDENTITY="$IDENTITY" IOS_PROFILE="$PROFILE_PATH" DEVICE_ID="$PHONE_UDID" scripts/apple.sh device run
```

For a quick comparison, open Play AI on Medium and play C4. Both builds should answer E3. Leave the board and choose Resume. For Nearby, compare the temporary names and all 12 verification characters before accepting. Wi-Fi and Local Network access are required. Keep only the intended app on each device in Nearby. There is no discovery during a solo game.

## Ownership

- [Rust](../src/app.rs) owns the game worker, legal moves, bounded search, persistence, TLS and Apple peer-to-peer Wi-Fi. Both views use the same commands, signed actions, receipts and reconciliation. There is one Bonjour service and one wire protocol. The UI build adds no transport, server or model.
- [SwiftUI](../apple/SwiftUI/) owns presentation, focus, flip animation and navigation. The scene sends background and foreground events. The worker cancels stale searches and releases its radio on suspension. Returning to a shared game checks the saved peer and action history.
- [The C header](../apple/SwiftUI/AeroBoard.h) exposes three calls. The main actor owns one opaque handle. Rust copies the callback block once and invokes it serially on the worker when a display value changes. Swift decodes the borrowed UTF-8 JSON there and schedules immutable values on the main queue with a weak owner. No pairing secret is sent to Swift. Closing the owner enqueues Stop once. Already queued updates can safely outlive it.
- [The local view format](../src/swiftui.rs) carries bitboards as unsigned 64-bit values. Each tap returns the position stamp it was drawn from. Rust checks the match, sequence, digest and move before saving. The local bridge does not parse or create peer frames.
- Normal saves are in `Library/Application Support/org.minifish.aeroboard.swiftui/Matches` inside the app's home. Only debug builds accept the test-only `AEROBOARD_SAVES` path. Do not copy pairing files between apps.

## Repeat the checks

```sh
cargo test --locked --no-default-features --features swiftui --lib
cargo clippy --workspace --all-features --all-targets -- -D warnings
AEROBOARD_UI=swiftui SIM_ID="$SIM_ID" scripts/test-ios.sh
AEROBOARD_UI=swiftui SIM_ID="$SIM_ID" scripts/test-ios.sh nearby
AEROBOARD_UI=swiftui scripts/test-mac.sh offline
```

Use a dedicated simulator. Close the SwiftUI Mac app before the desktop test, which uses the foreground window, keyboard and pointer. macOS can ask for authorization to enter XCTest automation mode. Confirm that system prompt locally while the test runner is starting. This is only needed for the desktop UI test.

The Nearby harness starts a second player on the host through the normal Rust game worker. It compares the two stored histories after a full match. See [validation](validation.md#swiftui-comparison) for the configurations actually exercised and the outstanding hardware checks.

## Cover art

The [bundled illustration](../apple/SwiftUI/Alpine.jpg) was created with the built-in imagegen tool and packaged as a JPEG. The title, discs, board, controls and animation are native views. The app has no image-generation dependency.

<details>
<summary>Generation prompt</summary>

```text
Use case: illustration-story
Asset type: Original landscape artwork for the cover of the Reversi game in an offline travel board game app. This is just an illustration, edge to edge, no UI, no type.
Primary request: A breathtaking vintage Swiss alpine airline travel poster in LANDSCAPE format, horizontal 3:2 art, composed as an original luxurious mid-century lithographic illustration. Over a long sapphire turquoise lake in the Alps a single elegant small cream passenger airplane with burnt orange tail, subtle dark teal stripe, in a three quarter view banks gently toward the upper right. The airplane is a clear graphic silhouette high in the sky in the upper right third at about 70 percent across and 24 percent down, occupying 24 percent of image width. Its fine curved creamy contrail comes from the left. Make the shape of the airplane physically correct, with two wings, tailplane, dark cockpit and aligned tiny windows. No emblems. The landscape features graphic angular jagged glacier peaks in the middle distance on the left, layers of receding teal cliffs curving around brilliant jade water, a tiny lakeside alpine town with warm terra-cotta rooftops far away and a minuscule white sailboat. Large warm apricot circular sun in the upper LEFT quadrant against a light turquoise sky with a couple of sculpted thin ivory clouds. The lower right and bottom edge in deep petrol green are quiet and dark, framed by a few sharply detailed deep evergreen pines at the two lower side edges, with the lake in the middle.
Composition: high impact at thumbnail size, quiet, cinematic, sophisticated and joyful, strong depth, fine screen print texture on matte paper, confident simple flat shapes, warm honey highlights, saturated sea greens and dark ink blues, slightly grainy ink and diagonals of light and shadow. Distinct, legible mountains, sweeping valley. The top two thirds are the main focus.
No text, no numbers, no letters, no graphic badges or borders, no interface, no board game, no discs, no people, no logos, no watermark, no postcard frame, no gradients on the edges, no sketch outlines. Elegant limited color palette. Full bleed.
```

</details>
