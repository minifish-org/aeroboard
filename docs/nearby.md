# Nearby and saved matches

Reversi requires AeroBoard 0.2 or later on both devices. Fleet Duel requires 0.3 or later. AeroRoute requires 0.6 on every device in a group, including players resuming a Classic save. All three use protocol 2 over the same Apple transport. The earlier app used a different TLS handshake. Its version 1 advertisements are deliberately invisible to this version. Upgrade **both** apps to resume an old match. The Reversi rules, move digests and Ed25519 identities retain their original meaning.

## Who can start a game

Every Mac can start any game. The iOS and iPadOS app starts with free access while StoreKit looks up the latest signed transaction for the one non-consumable. The app’s root owns a cancellable listener for purchases, approvals and revocations. A foreground refresh checks for account changes. A stale lookup cannot replace a later transaction. Only the purchase sheet requests product metadata. Restore explicitly calls `AppStore.sync()`.

The game queue checks access on each outgoing invite, a group departure, a local AeroRoute start and a local AeroRoute rematch. Reversi has no purchase checks. A free mobile participant can browse and accept any invitation. If the inviter loses access before a premium table starts, the unstarted lobby closes. Existing matches stay playable. Rematches with the same connected players still require their consent. Everyone can recover valid earlier saves. No one gets an unlock by accepting, replaying or restoring a match.

This is a local feature gate in the distributed app. No peer tries to verify the other player’s purchase. Neither the license, the Apple Account nor a receipt enters a Bonjour advertisement, message, digest or save. A custom build or a pre-1.0 client may issue invitations without buying. Every peer still checks identity, roster, legal actions and history. This keeps joining independent of the App Store and leaves the transport unchanged.

## Scope and lifetime

The SwiftUI app sends typed commands to [Engine](../Sources/AeroBoardCore/Engine.swift). One serial queue owns the current match, saves, [Session](../Sources/AeroBoardCore/Protocol.swift) and [Radio](../Sources/AeroBoardCore/Radio.swift). Only immutable snapshots return to the main actor. A detached search receives a board copy. A search ID and a full position stamp guard its answer. Restart, navigation and suspension cancel the task.

Only Nearby, Reconnect or resuming an unfinished shared match starts discovery. Opening a confirmed final score stays offline. Network.framework browses and listens for `_aeroboard._tcp` and dials Bonjour endpoints with `includePeerToPeer` enabled. This follows Apple's [Network framework guidance](https://developer.apple.com/documentation/technotes/tn3213-moving-from-multipeer-connectivity-to-network-framework). The OS chooses the route, which can use an existing LAN. There is no router, service account, hotspot or remote server prerequisite in the protocol.

One search publishes a fresh name, even when reopening a saved match. A short bird name and six hex characters help the players find each other. A duplicate short label disables both choices. Search again to rotate names. A missing endpoint cannot be selected from a stale screen. Incoming links are bounded to four total connections, including the selected link. For simultaneous invitations both devices keep the stream dialed by the lexicographically smaller full service label. On recovery only that peer dials. Listener and browser stop once the match is agreed. Neither endpoint is authoritative.

Network callbacks use weak owners and a unique link ID on the game queue. Closing a link removes the ID before cancellation. Going Home sends a best-effort leave, while suspension closes the radio without depending on background execution. An unexpected disconnection pauses input and starts recovery for active games. A deliberate leave, verification failure or divergent history pauses the game for a decision. The paused player can reconnect to the same game. Only Reversi offers an independent Medium AI copy with a new ID and no pairing key.

## Authentication

[Identity.swift](../Sources/AeroBoardCore/Identity.swift) creates a temporary P-256 key and a short-lived self-signed certificate in memory. A small fixed X.509 encoder packages CryptoKit's public key and signature for Security.framework. Network.framework provides mutually authenticated TLS 1.3 over TCP. Session tickets and TLS resumption are disabled. Device development signing and game identities are independent.

1. A service name contains a mode prefix (`p2-` and `r2-` for Reversi discovery and recovery, `f2-` and `d2-` for Fleet Duel, `a3-` and `g3-` for AeroRoute), 32 lowercase hex characters for the first 16 bytes of SHA-256 of the certificate DER, and 28 for the first 14 bytes of SHA-256 of the ASCII prefix, the 16 certificate bytes and the Ed25519 public key concatenated in that order. Fleet Duel recovery also appends the original 16-byte match ID to the hashed input to distinguish rematches with the same opponent. The complete label is 63 ASCII bytes. No personal name, match ID or stable raw public key is advertised.
2. The dialer pins the advertised certificate fingerprint. The listener requires exactly one matching discovered peer, restricted to any pending selection. Each verification callback rejects a missing, ambiguous or mismatched leaf. The temporary certificate supplies a public key for this handshake. No public CA or trust-on-first-use database is involved.
3. The first encrypted message proves possession of the advertised Ed25519 identity. Its signature covers UTF-8 `AeroBoard/Proof/v2` followed by a zero byte, the sender's full service name and the 32-byte [TLS channel binding](https://www.rfc-editor.org/rfc/rfc9266.html) from `EXPORTER-Channel-Binding`. Both endpoints check the commitment and signature. Reconnect also requires the exact opponent key pinned in the save, before sharing history. A replay on a different channel fails.
4. Bonjour is unauthenticated. For a new match both people compare **all 12 hex characters** in person. These are the first six bytes of a separate 32-byte TLS export labeled `EXPORTER-AeroBoard-Verification-v2`. The app checks the current code when accepting a tap. Both people explicitly confirm the pairing. In a duel this also confirms the proposed initial position. Decline or cancel on any mismatch. The short name and the board checksum cannot authenticate an opponent.
5. In a duel, a rematch reuses the authenticated identities, switches first player and generates a new match ID. If both request it simultaneously, the previous first player's proposal wins. The original result remains in the library.

## Framing and recovery

Every frame starts with a four-byte unsigned big-endian JSON byte count, from 1 through 32,768. Only an AeroRoute history on an AeroRoute link can use up to 98,304 bytes. This accommodates games with long sequences of individual passes. The UTF-8 body is a Codable packet with version 2 and one message. The incremental parser handles split and coalesced reads, caps a single callback at 128 messages and rejects unsupported versions, invalid lengths and malformed data. Each link has at most 16 sends in flight.

- A connection has 12 seconds to authenticate. Partial frames expire after 10 seconds. An invitation expires after 90 seconds. Recovery discovery lasts up to 45 seconds. Early failed dials keep the same advertisement while asynchronous discovery catches up.
- While connected, a one-second timer sends a probe after at least 0.5 seconds without incoming traffic. A pending signed action is retried once after one second. Four seconds without its receipt, five silent seconds, or a path still unavailable for 250 ms on a timer check triggers reconnection. Ordinary moves and heartbeats do not redraw the board continuously.

The following rules apply to Reversi and Fleet Duel.

- The inviter plays first. The offer includes a match ID, rules version and ordered public keys. Reversi also sends its initial board. The receiver checks both roles and keys. Both endpoints wait for matching `ready` stamps.
- Each action carries the player, game-specific order, Ed25519 signature over the resulting digest and the resulting stamp. A stamp contains the 16-byte match ID, sequence number and digest. The receiver validates the exact turn, legality, signature, sequence and digest and atomically saves before acknowledging. Matching retransmissions return the original receipt. A signed reply also confirms the exact prefix if a separate receipt was lost.
- Peers exchange signed action logs and the head and confirmed stamps. Replay checks every action, signature and checkpoint. At most the last local action may be unconfirmed. Both logs must share their entire shorter prefix. Each endpoint retains its longer valid history or appends a verified suffix. Only matching ready stamps release input. Disagreement preserves the local save. A peer cannot submit a replacement board.

## Canonical Reversi digest

A1 is bit 0, H1 bit 7 and H8 bit 63. Black is byte 0, White byte 1. All integers below are unsigned big-endian. A board is the two 64-bit bitboards, Black first, followed by the turn byte.

- The initial digest is SHA-256 of the UTF-8 bytes of `AeroBoard/Reversi/v1`, one zero byte, the 16-byte ID, 16-bit rules version 1, starting board and, for Nearby only, the two 32-byte public keys in Black then White order.
- Each following digest is SHA-256 of the previous 32 bytes, 16-bit sequence starting at 1, acting side byte, square byte (255 for pass) and resulting board. Forced passes count. The replay limit is 120 actions.
- [Fixed vectors](../Tests/AeroBoardCoreTests/StoreTests.swift) cover the opening, C4 and E3. The chain detects inconsistent play. The signatures authenticate it.

## Private Fleet Duel setup and play

[Fleet](../Sources/AeroBoardCore/Fleet.swift) keeps a private layout and an independent random 32-byte seed per player per game. Ship lengths 4, 3 and 2 identify the Flagship, Cutter and Scout. Each occupies one straight horizontal or vertical span. The 36 squares are in row-major order from A1 (0) to F6 (35). An orthogonal neighbor of any ship is a ripple if the square is empty. This reading never changes, even after the neighboring ship sinks.

- Each player arranges and locks locally in any order. The first player sends the first seal. The second player's seal follows as soon as it is their turn and they have locked their layout. Neither can fire until both seals exist. An interruption restores a locked or editable fleet from the local file.
- A seal is the concatenation of 36 SHA-256 values in square order. For square `i`, derive a 16-byte salt from the first 16 bytes of SHA-256 over UTF-8 `AeroBoard/Fleet/Salt/1`, the private seed and the index byte. Its opening is one reading byte followed by the salt. Clear water is 0, ripple 1 and a ship is its length. Hash UTF-8 `AeroBoard/Fleet/Cell/1`, the match ID, owner byte, index byte and opening to obtain that square’s value.
- A legal shot selects one untried index. The defender automatically returns just that opening. The other device checks the seal and both record the result. The defender fires next regardless of outcome. Repeated taps, repeated messages and recovery never count a shot twice.
- The ninth hit starts verification. The defeated side opens its full layout and seed first. The winner does so only after checking the losing layout and all 36 values. Both clients validate shape, bounds, overlaps and the full seal before showing the result. A seal binds the answers in advance. It cannot prove an unopened fleet obeys every placement rule. A modified client could decline the final check or disconnect. An unfinished verification stays unresolved. There is no server to force disclosure.
- Only signed public actions travel during recovery. Until the final checks the remote party receives neither the private layout nor seed. The device's own deployment and signing key are never read from a peer snapshot. Rematches get independent layouts and seeds.

### Canonical Fleet Duel digest

[FleetMatch](../Sources/AeroBoardCore/FleetMatch.swift) starts the chain with SHA-256 over the UTF-8 bytes of `AeroBoard/Fleet/1`, a zero byte, the 16-byte ID, 16-bit big-endian rules version 1 and the two 32-byte public keys in first-to-fire order. Each new digest hashes the previous digest, one-byte sequence starting at 1, one-byte actor (first player 0, second 1), tag and payload. The actor signs the new digest with Ed25519. Signatures and byte payloads use base64 in the JSON frame.

| Tag | Payload |
| --- | --- |
| 0 | 1,152-byte seal |
| 1 | Target index byte |
| 2 | 17-byte opening |
| 3 | 32-byte seed, then three ship start bytes in descending length order. Add 36 to each vertical start. |

Two seals, at most 71 shots and replies and two final disclosures give a maximum of 146 actions. A [full-length test](../Tests/AeroBoardCoreTests/FleetTests.swift) checks both frame and save limits.

## AeroRoute groups

For two through four players, [RouteRoom](../Sources/AeroBoardCore/RouteRoom.swift) owns one existing Radio per invitation. The first inviter keeps up to three verified links. Other devices have one link to that player. The inviter relays signed orders between players. Each device independently calculates the outcome. There is no permanent host, account, external server or leader election.

Discovery uses `a3-`. Older AeroRoute peers use different prefixes. Invitations and new rosters must specify rules 2. After each successful pairing the inviter can browse again with a fresh certificate and the same per-group signing key. Every pair compares the standard 12-character channel code. Invited players rely on the inviter to verify the other invitees. The lobby shows seat numbers, the group size and six hex characters of the proposed setup digest. Compare this group label before starting. It helps catch different rosters. Only the pairwise code authenticates a new link. An invitation ending in the lobby can change the proposed group and its identifier. Starting fixes the ordered keys and stops all discovery. Check the displayed number of airlines before starting. An interruption before everyone has a save may require forming a new group.

Each round has two phases.

1. Locking an order atomically saves its 16-byte random salt, actions and signed SHA-256 commitment. Each rules 2 submission explicitly sends one plane to a route or passes. A missing entry has no action. It cannot end a round. Selecting a route alone only changes the preview. Only signed commitments travel while any seat is missing.
2. After every seat has committed, each device opens its own commitment and persists the public version. An opening has to match the commitment and pass the airline rules for the previous settled round. The app rejects early reveals. Once all openings verify, every replica applies all choices to the previous map and computes [fares, airport fees and both end conditions](aeroroute.md). Same-device games skip keys and network commitments. Their ordered handoff uses the same validation and settlement.

A history contains one row per simultaneous decision and at most four seat entries per row. For rules 2, a line with demand D accepts at most floor((D − 1) / 3) planes before the round that fills it, followed by at most one additional plane per airline including that round. The sum across the map plus one unanimous pass bounds incoming histories at 52, 68 and 84 rows for two, three and four players. These are defensive input bounds. The game ends only on full coverage or unanimous pass. Classic games retain 15 rounds. The relay distributes the union of the signed rows. A receiver verifies the remote history and head before merging. It can reuse the already verified settled prefix when all its entries match exactly. It rechecks the open row and every new row. A partial or complete row after settlement ended the game is invalid. Only empty seats, unopened commitments or a missing suffix can advance. Older packets cannot remove entries. Conflicting entries stop play. A history also acknowledges that exact head. Explicit receipts are sent after saving. The sender retries a pending history once using the same timer as the two-player games. The relay releases a settled position when every seat is connected and has acknowledged the same history. Players can draft independently while other commitments arrive. Only confirmed final results allow a rematch. Everyone must vote yes. A rematch has a fresh ID, the same ordered keys and rules 2 with Hong Kong as the common starting airport.

An interruption freezes group input. The affected pair browses `g3-` with both the original 16-byte match ID and the guest's 32-byte public key appended to the hash input for the service label. Both endpoints require the original peer key. Other functioning links can stay open. A returning first inviter recovers all missing links. There is no substitute seat or host migration. Losing a device or its private opening permanently can make a game impossible to complete. If recovery times out, reopen the same saved game everywhere and tap **Reconnect** on paused devices. A player can interrupt delivery or withhold an opening. The protocol provides agreement checks for a local group, without guaranteeing availability against a hostile participant.

### AeroRoute digests

All domain strings below are UTF-8 without a terminator. Indices start at zero. Numbers occupy one unsigned byte unless specified. SHA-256 always yields 32 bytes. Signatures use Ed25519.

- The starting digest hashes `AeroBoard/AeroRoute`, rules, count, rotation, 16-byte game ID and ordered public keys. Local games have no public keys.
- A plan hashes `AeroRoute/plan/1`, the salt (empty locally) and the ordered actions. Tags 0 through 5 mean open, buy, add, move, close and hub. Open, add and close include a route index. Move includes the source and destination with 255 meaning reserve. Hub includes the city index. Buy has no argument. These six tags are valid only in Classic saves. Rules 2 uses exactly one tag, 6 followed by the route index for a flight, or 7 with no argument for a pass. Map and city order are in [AeroRoute.swift](../Sources/AeroBoardCore/AeroRoute.swift).
- A signature covers `AeroRoute/order/1`, the previous settled digest, the completed round count, the seat and the plan commitment. Reusing a signature in a different seat, round, roster or game fails verification.
- Each row starts with the previous digest, then seat order. An empty entry contributes 0. A sealed entry contributes 1 and its commitment. An opened entry contributes 2 and its commitment. For a settled Classic row append each company's headquarters, total planes, 16 per-link plane counts, 12 airport flags (0 absent, 1 present, 2 hub), cash and 16 cumulative per-link profits. Cash and profits are signed big-endian 32-bit values. Hash this entire row input.
- For a settled rules 2 row, append the ending code (0 playing, 1 all passengers seated, 2 everyone passed), the waiting passenger count, then each company in seat order. Each company contributes 16 flight counts, 12 airport flags (0 absent, 1 present) and the exact score in sixtieths of a dollar as a signed big-endian 32-bit integer. Hash this entire row input. Rotations are zero in rules 2.
- The public head uses the game ID, the sum of entry progress values over all rows and the latest row digest. The playable position uses the completed round count and the latest settled digest. A draft's input token binds that position and the player. A changing partial row cannot invalidate another airline's draft.

## Disk format

Format 4 stores AeroRoute's initial roster, public rows and head, final agreement flag, local key and any outstanding private plan. Loading verifies the private opening and reconstructs the board from the entire log. No peer can request an archive or its secret. The maximum is 160 KiB for a format 4 archive, including possible slash escaping in base64. The sorted JSON checksum still covers the complete archive. The embedded rules byte selects the original or current replay engine.

Same-device Reversi uses format 2 with the `sameDevice` opponent. The stored color belongs to Player 1. Both players use the same action validation, including automatic passes. These games have no peer keys, signatures, search level or confirmation exchange. They cannot be used to start a network session. Rematches create a fresh ID and exchange the colors after a completed game.

The primary app stores one private file per game in `Library/Application Support/org.minifish.aeroboard/Matches/` under the application's home. Files use the 32-character lowercase match ID plus `.json`. Format 2 hashes the compact sorted-key encoding of the local match record, including the initial setup, log, final board, digest, local color, opponent, and local confirmation and key where applicable. Format 3 stores Fleet Duel using the same checksum and size rules. It includes the local deployment, lock state, private seed and key, the signed public log, derived sea, digest and confirmation. Each change must extend the saved history and preserve a locked fleet. Reversi and Fleet Duel files are limited to 64 KiB. The private Ed25519 seed is stored in the local owner-only file. Treat saves like credentials. Never publish, sync between players or include them in diagnostics. A device compromise or copying the entire private save can compromise that player's identity.

[Store.swift](../Sources/AeroBoardCore/Store.swift) verifies the format 1 checksum on the original compact payload and imports the old Ed25519 key only after checking its public component. Reading never converts a file. The first accepted change to a version 1 Reversi save writes version 2. Older apps cannot read the upgraded file. Loading any format requires legal replay, the exact final board and digest, valid signatures and consistent ownership and confirmation.

Writes take an advisory lock, check the old file against memory, synchronize a 0600 temporary file in the same directory, atomically rename it and request a directory sync. Initial creation cannot clobber an existing file. On failure the previous in-memory position stays intact and no receipt is sent. Damaged and incompatible files remain on disk with a count on Home.
