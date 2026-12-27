# Nearby and saved matches

[Engine](../Sources/AeroBoardCore/Engine.swift) serializes commands, saves, [Session](../Sources/AeroBoardCore/Protocol.swift) and radio callbacks on one game queue. [Game](../Sources/AeroBoard/Game.swift) publishes [Screen](../Sources/AeroBoardCore/Screen.swift) on the main actor. Callbacks capture weak owners and check the live link ID. Remove the ID before cancellation. Home sends a best-effort decline or leave. Suspension closes radios and cancels search. Recovery cannot depend on background execution. While inactive on mobile, the [app root](../Sources/AeroBoard/AeroBoard.swift) covers Fleet Duel and AeroRoute tables and disables hit testing and accessibility for both.

[Feedback](../Sources/AeroBoardCore/Feedback.swift) compares consecutive public screens so redraws and resume do not repeat cues. Give sealed flights and passes the same sound. Wait for final agreement before the finish cue. [SoundPlayer](../Sources/AeroBoard/Sound.swift) plays bundled audio on a serial queue and uses the ambient audio session on mobile. Muting, returning Home or leaving the active scene cancels scheduled cues.

## Access

The [play guide](../README.md#play) defines the available modes. [GameStore](../Sources/AeroBoardCore/GameStore.swift) starts mobile users with free access. The app root listens to `Transaction.updates` while checking `Transaction.latest(for:)` and refreshes on activation. Only a verified, unrevoked transaction for the matching non-consumable grants access. A revision counter discards stale lookups. Never persist an unlock flag. The [purchase sheet](../Sources/AeroBoard/UnlockSheet.swift) alone loads product metadata and shows `displayPrice`. Only explicit restore calls `AppStore.sync()`.

Engine checks the selected game on invite and outgoing authentication, AeroRoute departure, and local AeroRoute start or rematch. Revocation cancels a pending premium invitation or unstarted group. It leaves existing saves and same-group Nearby rematches playable. A custom client can bypass its own purchase checks. Always verify identity and play independently of purchase status. Never include receipts, Apple Account data or entitlements in discovery, messages or saves.

## Discovery

[Radio](../Sources/AeroBoardCore/Radio.swift) uses Network.framework with Bonjour `_aeroboard._tcp` as declared in [Info.plist](../apple/Info.plist). Enable `includePeerToPeer` on browse, listen and connect. The OS selects the path, which may use a LAN. Use public APIs only. No manual IP or host selection, AWDL control, AirDrop, BLE, mesh or internet relay.

- Advertise only for Nearby or recovery. The shared lobby excludes the older per-game searches. Home sets the default invitation. Changing it preserves the search. An invite must still match the selected game and full service name. Only the first invitation on an authenticated link can set the receiver’s game. Validate rules and setup before showing the game, peer and code. One-sided confirmation creates no match.
- Each search has a fresh certificate and name. Filter the engine’s last 64 service names and seated guests before storing up to 64 endpoints. Retired Bonjour entries can outlive their search. Display a bird name and six hex characters. Disable ambiguous labels and reject stale taps.
- Each radio allows four links including the selected one. For crossed invites keep the connection dialed by the lexicographically smaller full name. On recovery only that side dials. Declining starts a fresh search with the previous game choice. Stop discovery on each paired link and retain the connection. A confirmed result opens offline.

## Authentication

[Identity](../Sources/AeroBoardCore/Identity.swift) uses a short-lived, self-signed P-256 certificate in memory for mutual TLS 1.3 or later over TCP. Disable tickets and resumption. The match identity is a separate [Ed25519 key](../Sources/AeroBoardCore/SigningKey.swift).

For all encodings below, `H` means SHA-256, `+` concatenates bytes and quoted strings are UTF-8 without terminators unless `\0` is shown. Integers are unsigned bytes unless marked otherwise. A `16` suffix marks a 16-bit field. Multibyte integers are big-endian. IDs are 16 bytes, public keys and digests 32 bytes, signatures 64 bytes. Indices start at zero.

The 63-byte Bonjour name is a three-byte prefix followed by lowercase hex for `cert` and `tag`. `cert` is the first 16 bytes of `H(certificate DER)`. `tag` is the first 14 bytes of `H(prefix + cert + publicKey + context)`. Personal names, raw keys and game IDs stay out of the advertisement.

| Prefix | Scope | Context |
| --- | --- | --- |
| `l1-` | Shared lobby, the only invitation candidates | Empty |
| `a4-` | AeroRoute inviter adding guests, visible for certificate checks only | Empty |
| `r2-` | Reversi recovery | Empty |
| `d2-` | Fleet Duel recovery | Match ID |
| `g3-` | AeroRoute recovery, one pair per guest | Match ID + guest public key |

1. The dialer pins the advertised fingerprint. The listener requires a single certificate matching exactly one discovered peer and any pending selection. If TLS arrives before Bonjour, hold at most four checks for three seconds. Resolve on discovery, timer or shutdown. Reject unmatched certificates.
2. Exchange `hello` proofs before game messages. Sign `"AeroBoard/Proof/v2\0" + fullServiceName + binding` with the sender’s Ed25519 key. The [TLS binding](https://www.rfc-editor.org/rfc/rfc9266.html) is the 32-byte `EXPORTER-Channel-Binding` output. Check the tag, signature and distinct keys. Recovery requires the saved opponent key before sending history.
3. Bonjour alone cannot establish identity. For new links compare the first six bytes of the separate 32-byte `EXPORTER-AeroBoard-Verification-v2` output as 12 hex characters in person. Check the current code on confirmation. Both players must consent. A short name, group label or position digest cannot authenticate a peer.

## Framing and recovery

Protocol 2 sends a 32-bit length followed by one UTF-8 Codable JSON packet with `version` and `message`. Allow 1–32,768 body bytes, or up to 98,304 only for AeroRoute histories on group links. Buffer split reads and parse coalesced frames. Reject malformed data, unknown versions, invalid lengths and more than 128 messages per read. Limit each link to 16 outstanding sends.

| Check | Limit or action |
| --- | --- |
| TCP connect / authentication / partial frame | 10 / 12 / 10 seconds |
| Invitation / recovery search | 90 / 45 seconds. Early failed recovery dials keep the advertisement. |
| One-second maintenance timer | Ping after 0.5 s without incoming traffic. Retry an outstanding action or group history once after 1 s. |
| Reconnect on a timer check | 4 s without a receipt, 5 s of silence or an unavailable path for at least 250 ms. |

For Reversi and Fleet Duel the inviter goes first. Both parties confirm the same setup stamp, save the new game and exchange matching `ready` stamps before play. A stamp covers match ID, sequence and digest. Both keys are ordered by first turn.

- Each step carries the actor, action, signature on the resulting digest and resulting stamp. Validate identity, turn, legality, sequence and digest. Save before sending a step or acknowledging it. Return the same receipt for an exact duplicate. A signed response confirms the preceding action if its receipt was lost.
- On link loss pause input and recover. Exchange setup, signed public log, head and confirmed stamps. Replay signatures, actions and checkpoints. Only the sender’s last action can be unconfirmed. Require the entire shorter log to match, append only a verified suffix and compare `ready` again. A deliberate leave or disagreement pauses for a decision. Preserve local history on failure.
- After final confirmation, a mutually accepted rematch uses the same keys in reverse order and a fresh ID. Crossed requests use the previous first player’s proposal. Keep the original result.

## Reversi

[Board](../Sources/AeroBoardCore/Reversi.swift) uses disjoint `UInt64` bitboards, row-major A1 = 0, H1 = 7, H8 = 63. Black starts at D5/E4, White at D4/E5. Black can play C4, D3, E6 or F5. All input goes through the same edge-masked eight-direction rules. Log a pass only when the other side alone can move. End when neither can move, even with empty squares.

[Search](../Sources/AeroBoardCore/Search.swift) uses iterative negamax with alpha-beta, corners, mobility and disc difference. Terminal scores prioritize the outcome. Easy searches up to depth 1 and 128 nodes, Medium 3 and 4,000, Hard 6 and 40,000. Keep the last complete iteration and first equal root move in index order. Search a board copy and require the live search ID and position stamp on return.

[Match](../Sources/AeroBoardCore/Match.swift) encodes a board as Black then White (64 bits each) and turn (Black 0, White 1). The [test vectors](../Tests/AeroBoardCoreTests/StoreTests.swift) cover the opening, C4 and E3.

- Start with `H("AeroBoard/Reversi/v1\0" + id + rules16 + initialBoard + keys)` using rules 1. Local games omit keys.
- Each of at most 120 actions uses `H(previous + sequence16 + actor + square + resultingBoard)`. Sequence starts at 1 and pass uses 255. Nearby signatures use hex.
- Same-device logs store Player 1’s color without AI, keys or receipts. A paused Nearby continuation replays only actions into a new Medium game with a fresh ID and a reference to the source ID. Never merge it back.

## Fleet Duel

[Fleet](../Sources/AeroBoardCore/Fleet.swift) indexes A1–F6 as 0–35 in row order. Validate straight horizontal or vertical ships of lengths 4, 3, 2 with nine distinct cells. Persist each local deployment and lock independently. Post seals in first-to-fire order, even if the other player locked first. Both seals must exist before firing.

- Generate a fresh 32-byte seed per fleet. For index `i` take the first 16 bytes of `H("AeroBoard/Fleet/Salt/1" + seed + i)` as salt. The opening is one reading byte plus salt. Water is 0, ripple 1 and a hit uses ship length. Orthogonal adjacency stays fixed even after sinking.
- Concatenate `H("AeroBoard/Fleet/Cell/1" + id + owner + i + opening)` for all 36 cells. Each shot must be new for that shooter. The defender opens just that cell and fires next regardless of outcome. Keep unopened opponent squares out of snapshots and accessibility labels.
- The ninth hit triggers full verification. The loser reveals first. Check layout and all 36 hashes before the winner reveals. Verify both fleets before showing the result. A seal binds answers but cannot establish legal placement until disclosure. A withheld reveal leaves the match unresolved.

[FleetMatch](../Sources/AeroBoardCore/FleetMatch.swift) starts with `H("AeroBoard/Fleet/1\0" + id + rules16 + keys)` using rules 1. Each entry uses `H(previous + sequence + actor + tag + payload)`. Sequence starts at 1, first player is 0. JSON encodes `Data` as base64. Two seals, up to 71 shots and reports, then two disclosures allow 146 entries.

| Tag | Canonical payload |
| --- | --- |
| 0 | 1,152-byte seal |
| 1 | Target index |
| 2 | 17-byte opening |
| 3 | Seed followed by three start bytes in descending ship length. Add 36 for vertical. |

## AeroRoute groups

[RouteRoom](../Sources/AeroBoardCore/RouteRoom.swift) transfers each mutually verified link and its parser from the lobby. The first inviter holds one link per guest and relays signed rows. Guests rely on the inviter to verify other guests. Each device computes its own board. New invitations and rosters require [current rules](aeroroute.md).

1. While seats remain, search with a new certificate and the same group key. Guests stop advertising. Compare the player count and first six hex digits of the setup digest before departure. A roster change produces a new proposal. Start fixes the seat order and keys. An interruption before all saves exist may require a new group.
2. Persist a signed commitment and private plan with a random 16-byte salt before sending. Disclose only after every seat commits. Reject premature or illegal openings. On a shared device, store plans directly in seat order with empty salts and no signatures. Keep prior choices out of handoff screens.
3. Verify incoming history and head before merging. Reuse only an identical verified settled prefix. Recheck the open row and suffix. Entries advance from empty to sealed to opened. Reject conflicting entries, incomplete interior rows and any row after the end. Save the union before forwarding or acknowledging. A matching history also acknowledges its exact head.
4. Release each settled position after all links agree on the head. Missing links freeze the group. Reconnect the original pairs, including all guests after an inviter restart. No seat substitution or host migration. Losing a private opening can prevent completion. Only an agreed result and unanimous votes start a Nearby rematch with the same ordered keys and a new ID.

### AeroRoute digests

[RouteMatch](../Sources/AeroBoardCore/RouteMatch.swift) uses [map order](aeroroute.md#map-order) throughout.

- Setup is `H("AeroBoard/AeroRoute" + rules + count + rotation + id + orderedKeys)`. Local games omit public keys. Rules version 2 requires zero rotation.
- Plan commitment is `H("AeroRoute/plan/1" + salt + actions)`. Version 2 uses `6,link` for one flight or `7` for pass. Classic uses `0,link` open, `1` buy, `2,link` add, `3,from,to` move (255 for reserve), `4,link` close and `5,city` hub.
- Sign `"AeroRoute/order/1" + previousSettledDigest + completedRounds + seat + commitment`.
- Hash the previous settled digest followed by each seat’s progress byte (0 empty, 1 sealed, 2 opened) and commitment if present. Append the canonical board before hashing only when all plans are open.
- A rules 2 board contains the end code (0 playing, 1 covered, 2 all passed), total waiting, then each airline’s 16 flight counts, 12 airport flags (0 absent, 1 present) and exact score in sixtieths of a dollar as a signed 32-bit integer.
- Classic appends each airline’s office, total planes, 16 flight counts, 12 airport flags (2 for hub), cash and 16 cumulative link profits. Cash and profits are signed 32-bit amounts.
- The public head contains the game ID, sum of all progress bytes and latest row digest. The playable position counts settled rounds and uses their digest. Bind a draft to that position and seat so another commitment cannot invalidate it.

## Disk format

[Store](../Sources/AeroBoardCore/Store.swift) keeps `Library/Application Support/org.minifish.aeroboard/Matches/<32 lowercase hex digits>.json` under the app home. Saves may contain private signing keys. Never send, publish or attach them to diagnostics. Share only verified public histories.

| Format | Limit | Data verified on load |
| --- | ---: | --- |
| 1 | 64 KiB | Original Reversi payload including explicit nulls. Verify the public part of the legacy 83-byte key. Upgrade to 2 only on a successful change. |
| 2 | 64 KiB | Reversi setup, log, board, digest, ownership and opponent, including local key and confirmations where applicable. |
| 3 | 64 KiB | Fleet Duel signed log, derived sea, digest, confirmation and local key, layout, lock and seed. |
| 4 | 160 KiB | AeroRoute setup, history, head, final agreement, local key and outstanding secret. Replay using the stored rules. |

Check the filename ID, SHA-256 checksum of `data`, legal replay, signatures and ownership. Format 1 hashes the original compact payload. Formats 2–4 require exact sorted-key JSON re-encoding. Reject stale writers, history rollback and edits to locked fleets. Under a writer lock, compare the previous record, sync a same-directory `0600` temporary file, atomically rename and request directory sync. Creation is exclusive. Failure leaves the prior position intact and sends no receipt. Count damaged or incompatible files without replacing them.

**Resume** takes verified saves newest first by modification date, then descending ID. Only the newest ordinary AI, shared board and shared map each occupy a local slot, even when finished or hidden. Nearby games and AI copies remain independent. Skip confirmed results, take three, then filter local `.hidden` markers without backfilling. Reopening removes the marker. Visibility changes leave save bytes and dates intact.

**Mac migration.** Release uses App Sandbox. Back up the old folder privately before switching builds. [Container migration](../apple/container-migration.plist) requests the whole app support folder. If needed, [import the old Matches folder](../SUPPORT.md#missing-older-games-on-mac). Hold read-only picker access only during import. Read bounded regular files without following symlinks. Copy only verified bytes with their original modification dates. Count identical files and conflicts separately. Never replace a destination, even if damaged.

Keep originals before downgrading. Pre-0.4 builds lack shared Reversi, pre-0.6 builds lack rules 2, and original format 1 clients cannot read upgraded saves. Update both participants for protocol 2 recovery.
