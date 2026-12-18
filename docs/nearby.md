# Nearby and saved matches

Both players run AeroBoard 0.2 or later with protocol 2. The earlier app used a different TLS handshake. Its version 1 advertisements are deliberately invisible to this version. Upgrade **both** apps to resume an old match. The Reversi rules, move digests and Ed25519 identities retain their original meaning.

## Scope and lifetime

The SwiftUI app sends typed commands to [Engine](../Sources/AeroBoardCore/Engine.swift). One serial queue owns the current match, saves, [Session](../Sources/AeroBoardCore/Protocol.swift) and [Radio](../Sources/AeroBoardCore/Radio.swift). Only immutable snapshots return to the main actor. A detached search receives a board copy. A search ID and a full position stamp guard its answer. Restart, navigation and suspension cancel the task.

Only Nearby, Reconnect or resuming an unfinished shared match starts discovery. Opening a confirmed final score stays offline. Network.framework browses and listens for `_aeroboard._tcp` and dials Bonjour endpoints with `includePeerToPeer` enabled. This follows Apple's [Network framework guidance](https://developer.apple.com/documentation/technotes/tn3213-moving-from-multipeer-connectivity-to-network-framework). The OS chooses the route, which can use an existing LAN. There is no router, service account, hotspot or remote server prerequisite in the protocol.

One search publishes a fresh name, even when reopening a saved match. A short bird name and six hex characters help the players find each other. A duplicate short label disables both choices. Search again to rotate names. A missing endpoint cannot be selected from a stale screen. Incoming links are bounded to four total connections, including the selected link. For simultaneous invitations both devices keep the stream dialed by the lexicographically smaller full service label. On recovery only that peer dials. Listener and browser stop once the match is agreed. Neither endpoint is authoritative.

Network callbacks use weak owners and a unique link ID on the game queue. Closing a link removes the ID before cancellation. Going Home sends a best-effort leave, while suspension closes the radio without depending on background execution. An unexpected disconnection pauses input and starts recovery for active games. A deliberate leave, verification failure or divergent history pauses the game for a decision. The paused player can reopen the same game or create an independent Medium AI copy with a new ID and no pairing key.

## Authentication

[Identity.swift](../Sources/AeroBoardCore/Identity.swift) creates a temporary P-256 key and a short-lived self-signed certificate in memory. A small fixed X.509 encoder packages CryptoKit's public key and signature for Security.framework. Network.framework provides mutually authenticated TLS 1.3 over TCP. Session tickets and TLS resumption are disabled. Device development signing and game identities are independent.

1. A service name contains a mode prefix (`p2-` for discovery, `r2-` for recovery), 32 lowercase hex characters for the first 16 bytes of SHA-256 of the certificate DER, and 28 for the first 14 bytes of SHA-256 of the ASCII prefix, the 16 certificate bytes and the Ed25519 public key concatenated in that order. The complete label is 63 ASCII bytes. No personal name, match ID or stable raw public key is advertised.
2. The dialer pins the advertised certificate fingerprint. The listener requires exactly one matching discovered peer, restricted to any pending selection. Each verification callback rejects a missing, ambiguous or mismatched leaf. The temporary certificate supplies a public key for this handshake. No public CA or trust-on-first-use database is involved.
3. The first encrypted message proves possession of the advertised Ed25519 identity. Its signature covers UTF-8 `AeroBoard/Proof/v2` followed by a zero byte, the sender's full service name and the 32-byte [TLS channel binding](https://www.rfc-editor.org/rfc/rfc9266.html) from `EXPORTER-Channel-Binding`. Both endpoints check the commitment and signature. Reconnect also requires the exact opponent key pinned in the save, before sharing history. A replay on a different channel fails.
4. Bonjour is unauthenticated. For a new match both people compare **all 12 hex characters** in person. These are the first six bytes of a separate 32-byte TLS export labeled `EXPORTER-AeroBoard-Verification-v2`. The app checks the current code when accepting a tap. Both people must explicitly confirm the same proposed initial position before the app creates a save. Decline or cancel on any mismatch. The short name and the board checksum cannot authenticate an opponent.
5. A rematch reuses the authenticated identities, swaps colors and generates a new match ID. If both request it simultaneously, the previous Black player's proposal wins. The original result remains in the library.

## Framing and recovery

Every frame starts with a four-byte unsigned big-endian JSON byte count, from 1 through 32,768. The UTF-8 body is a Codable packet with version 2 and one message. The incremental parser handles split and coalesced reads, caps a single callback at 128 messages and rejects unsupported versions, invalid lengths and malformed data. Each link has at most 16 sends in flight.

- A connection has 12 seconds to authenticate. Partial frames expire after 10 seconds. An invitation expires after 90 seconds. Recovery discovery lasts up to 45 seconds. Early failed dials keep the same advertisement while asynchronous discovery catches up.
- While connected, a one-second timer sends a probe after at least 0.5 seconds without incoming traffic. A pending signed action is retried once after one second. Four seconds without its receipt, five silent seconds, or a path still unavailable for 250 ms on a timer check triggers reconnection. Ordinary moves and heartbeats do not redraw the board continuously.
- The inviter starts as Black. The offer includes the match ID, rules version, starting position and ordered public keys. The receiver checks both colors and keys. Both endpoints wait for matching `ready` stamps.
- Each action carries the player, placement or pass, Ed25519 signature over the resulting digest and the resulting stamp. A stamp contains the 16-byte match ID, sequence number and digest. The receiver validates the exact turn, legality, signature, sequence and digest and atomically saves before acknowledging. Matching retransmissions return the original receipt. A signed reply also confirms the exact prefix if a separate receipt was lost.
- Peers exchange signed action logs and the head and confirmed stamps. Replay checks every action, signature and checkpoint. At most the last local action may be unconfirmed. Both logs must share their entire shorter prefix. Each endpoint retains its longer valid history or appends a verified suffix. Only matching ready stamps release input. Disagreement preserves the local save. A peer cannot submit a replacement board.

## Canonical Reversi digest

A1 is bit 0, H1 bit 7 and H8 bit 63. Black is byte 0, White byte 1. All integers below are unsigned big-endian. A board is the two 64-bit bitboards, Black first, followed by the turn byte.

- The initial digest is SHA-256 of the UTF-8 bytes of `AeroBoard/Reversi/v1`, one zero byte, the 16-byte ID, 16-bit rules version 1, starting board and, for Nearby only, the two 32-byte public keys in Black then White order.
- Each following digest is SHA-256 of the previous 32 bytes, 16-bit sequence starting at 1, acting side byte, square byte (255 for pass) and resulting board. Forced passes count. The replay limit is 120 actions.
- [Fixed vectors](../Tests/AeroBoardCoreTests/StoreTests.swift) cover the opening, C4 and E3. The chain detects inconsistent play. The signatures authenticate it.

## Disk format

The primary app stores one private file per game in `Library/Application Support/org.minifish.aeroboard/Matches/` under the application's home. Files use the 32-character lowercase match ID plus `.json`. Format 2 hashes the compact sorted-key encoding of the local match record, including the initial setup, log, final board, digest, local color, opponent, and local confirmation and key where applicable. Files are limited to 64 KiB. The private Ed25519 seed is stored in the local owner-only file. Treat saves like credentials. Never publish, sync between players or include them in diagnostics. A device compromise or copying the entire private save can compromise that player's identity.

[Store.swift](../Sources/AeroBoardCore/Store.swift) verifies the format 1 checksum on the original compact payload and imports the old Ed25519 key only after checking its public component. Reading never converts a file. The first accepted change writes version 2. Older apps cannot read the upgraded file. Loading any format requires legal replay, the exact final board and digest, valid signatures and consistent ownership and confirmation.

Writes take an advisory lock, check the old file against memory, synchronize a 0600 temporary file in the same directory, atomically rename it and request a directory sync. Initial creation cannot clobber an existing file. On failure the previous in-memory position stays intact and no receipt is sent. Damaged and incompatible files remain on disk with a count on Home.
