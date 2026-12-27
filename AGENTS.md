# AeroBoard

Build one offline-first SwiftUI app for travelers. A fresh install must play solo Reversi without internet. Design Nearby for travel without accounts, a router, a hotspot or a backend. Keep the [three games and their modes](README.md#play) fixed. AeroRoute is the airline game within AeroBoard.

## Architecture

- Use Swift 6 for the app and tests. Target iOS/iPadOS 17+ and macOS 14+. Keep one shipping target in [AeroBoard.xcodeproj](AeroBoard.xcodeproj). [SwiftPM](Package.swift) tests the same [core](Sources/AeroBoardCore). Prefer Apple SDKs and value types. Add targets or dependencies only for a concrete need. Limit scripts to builds, signing, launches and tests. No generic plugin system.
- Keep [SwiftUI and observation](Sources/AeroBoard) on the main actor. Send typed commands to [Engine](Sources/AeroBoardCore/Engine.swift) and return immutable screens. Its serial queue owns mutations, storage and networking. Keep rules and search independent of views and transport. Cancel stale work on restart, navigation and suspension.
- Bundle all assets and both privacy texts. No WebView, JavaScript runtime, game engine, telemetry, remote resources, model downloads or online activation.
- Keep iPhone portrait and support all four iPad orientations. Size iPad and Mac layouts to the window. Start Mac wide. Preserve touch, pointer, keyboard, safe areas, VoiceOver, non-color cues and Reduce Motion. Avoid continuous rendering while idle.

## Invariants

- Only [Reversi](docs/nearby.md#reversi) has AI. Keep search bounded and deterministic. Continuing a paused Nearby match against AI requires an explicit choice and a separate save. [Fleet Duel](docs/nearby.md#fleet-duel) requires two devices and private fleets. [AeroRoute](docs/aeroroute.md) supports 2–4 humans, simultaneous private choices and rules 2 for new games and rematches.
- Use one [Nearby lobby and transport](docs/nearby.md#discovery). Local play never starts discovery. Require mutual verification, pin identities and pause on disconnect or disagreement. Replay locally and save atomically before acknowledging. Preserve [legacy saves](docs/nearby.md#disk-format), keys and signed histories.
- Enforce [access](docs/nearby.md#access) in controls and engine. Mac and all Reversi modes stay free. Compile StoreKit and purchase UI only for mobile. On mobile, one verified non-consumable covers sending Fleet Duel and AeroRoute invitations and starting same-device AeroRoute. Keep joining, recovery and same-group Nearby rematches free.

## Verification and release

- [Build and test](docs/validation.md) on Mac with Xcode. Record measured results, substitutions and pending [physical checks](docs/validation.md#physical-checks). Only controlled device runs can establish router-free play.
- Follow the [release checklist](docs/release.md). Keep signing material, device IDs, saves and test artifacts out of Git. Preserve original history and [name and artwork exclusions](RIGHTS.md).
