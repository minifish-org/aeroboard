# Nearby on Apple devices

## Transport and lifetime

The Mac [probe](../examples/probe.rs) and the NSH app use the same [radio](../src/nearby/mod.rs). Each player can browse, listen and dial. Only an explicit Nearby action, a resume of an unfinished or unconfirmed shared game, or a reconnect starts discovery. Opening a completed, acknowledged result is offline. Opening Play AI does no network work.

- Use Network.framework TCP and Bonjour service `_aeroboard._tcp` in `local.`. The browser, listener and outgoing connection parameters all enable peer-to-peer networking. A dial uses the discovered, interface-scoped endpoint. The listener uses Apple’s default inbound scope. An incoming TCP socket still has to authenticate against a scoped discovery result. The extra local-only listener option reset Mac-to-simulator connections during validation. No manual IP, hotspot, internet service, BLE or relay is involved.
- The OS selects the path, which may include an existing LAN. Enabling peer-to-peer networking does not establish that a particular device pair can communicate without infrastructure. See [Apple TN3151](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api) and the [physical test protocol](validation.md).
- [Info.plist](../apple/Info.plist) declares this service and explains Local Network access. If access is denied, check Privacy & Security → Local Network, then retry. With no discoveries the UI asks both players to turn Wi-Fi on and open Nearby together. An empty list alone cannot distinguish a disabled radio, a missing peer and a permission issue. See [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy).
- [native.rs](../src/nearby/native.rs) contains the Network.framework C declarations used here. The SDK's public functions and constants cover NWBrowser, NWListener, NWConnection and scoped endpoints. The available network-framework-sys 0.1 binding lacked NWBrowser. block2 owns the copied blocks and dispatch2 provides the serial queue and data. Create, copy and retain each own one release. Dropping the owning objects cancels them. Callbacks carry a link ID and bounded sender, never a borrowed worker or UI object. Each new radio has its own mailbox. A late callback cannot affect a later radio.
- A single worker serializes all TLS, protocol, disk and match work. NSH receives changed, non-secret screen values on its UI executor. A separate cancellable search thread runs only for the local AI. Closing a screen or entering the background stops discovery and drops live connections. Accepted actions are already on disk. Reopening an active game uses the saved identities. No background execution time is assumed.

## Identity and pairing

Each new Nearby visit generates a local Ed25519 key. A successful pairing keeps the key with the shared save and its rematches. Every advertising period, including a reconnect, chooses a fresh eight-byte salt. The instance label is `p1-` for new play or `r1-` for recovery, followed by lowercase hex of the salt and the first 20 bytes of `SHA256(mode || salt || public_key)`. Mode is one byte, 0 or 1. The app puts no contact details, saved game ID, device name or stable user identifier in the label. A previously paired player with the public key could recognize its salted advertisements.

1. Choose the other screen's bird name and six hex digits. This is a display hint. The button selects the full service ID. Ambiguous short labels require a refresh. When invitations cross, keep the connection dialed by the lower full ID. A different player cannot displace a chosen peer. On resume, only the lower ID dials.
2. All application bytes travel in rustls TLS 1.3 records over the Network.framework TCP stream. The Network.framework TLS layer is disabled to avoid double wrapping. Both ends require [RFC 7250 raw public keys](https://www.rfc-editor.org/rfc/rfc7250.html). The verifier requires an Ed25519 SubjectPublicKeyInfo matching a discovered advertisement, with no chain, and rustls verifies proof of possession in the handshake. On reconnect the stored 32-byte opponent key must also match exactly. There is no accept-all certificate path. The pinned ring provider uses classical key exchange.
3. An advertisement alone cannot identify a person. Both displays show the first six bytes of the 32-byte [RFC 9266 tls-exporter](https://www.rfc-editor.org/rfc/rfc9266.html) channel binding as 12 uppercase hex characters. Check **all 12 characters in person**. Decline if they differ. The app never sends that string on the wire. A confirmation refers to the currently displayed channel. A changed channel requires another comparison.
4. The inviter proposes the match ID, rules, opening and both identities, with the inviter Black. Both people must explicitly confirm the comparison. Each sends `verified` with the initial digest. Save the match only after both confirmations, then send `ready`. Enable play only on matching `ready`. A listener has no special game authority.

The PoC relies on human verification and has had no independent security audit. A user who skips comparison can accept the wrong peer. The per-pairing private key is inside the private local save, without an additional Keychain layer. Anyone with a copy of that key could impersonate that player in related games. Protect the files and backups. Never send them as diagnostic logs. Exporting only history excludes the private key.

## Wire version 1

A four-byte unsigned big-endian length precedes each UTF-8 Serde JSON packet. Valid payloads are 1 through 32,768 bytes. The outer fields are `version` and `message`. See the [message definitions](../src/protocol.rs) and [stream decoder](../src/framing.rs). There is no byte-stream resynchronization after a malformed frame. Unknown versions, illegal actions, bad signatures, inconsistent positions and unexpected protocol transitions pause the session.

The radio limits its directory to 64 peers, pending or active connections to four, and the callback queue to 128 items. After pairing, only the selected connection remains and advertising stops. While active the room checks timeouts once per second. Handshake and partial frame limits are 12 and 10 seconds. Pings are six seconds apart. A silent established connection is interrupted after 20 seconds. Verification and initial synchronization have a 90-second limit. Reconnect discovery allows 45 seconds, including retries when the two browsers rediscover each other at different times.

### Canonical Reversi digest

All unsigned integers are big-endian, regardless of host or JSON representation. A1 is bit 0 at top left. H1 is bit 7 and H8 is bit 63. Side is one byte with Black 0 and White 1. Board bytes are black u64, white u64, then side to move. A match ID is 16 random bytes. Shared identities are the two raw 32-byte Ed25519 public keys in Black then White order. Offline games omit both keys.

```text
D0 = SHA256(ASCII("AeroBoard/Reversi/v1") || 0x00 || match_id
            || rules_u16 || initial_board || identities)
Dn = SHA256(Dn-1 || sequence_u16 || acting_side || action_byte || resulting_board)
```

The current rules version is 1. The first action has sequence 1. A placement byte is the square index 0 through 63 and a forced pass is 255. A stamp is match ID, sequence and digest. No display text, timestamps, signatures, difficulty or acknowledgment counters enter the digest. The first six hex digits shown on a connected board help people compare positions. The protocol checks all 32 bytes. [Independent digest vectors](../src/game.rs) cover the opening, C4 and E3.

### Commit and recovery

- A shared action sends the acting player, placement or pass, resulting stamp and a hex Ed25519 signature on the resulting digest. The signature covers the complete prefix through the digest chain. The local worker validates and persists before sending. At most one local action can be unconfirmed.
- The receiver checks ID, sequence, player, legal action, signature and computed digest. It commits before replying with the stamp as an acknowledgment. An identical duplicate returns the same receipt without adding a ply. Conflicting duplicates are rejected. A valid signed reply commits to the same prefix, so it can confirm a previous action even if its separate receipt was lost. The sender persists the acknowledgment and retries an unacknowledged action every three seconds up to three times before reconnecting.
- Reconnect exchanges the setup, ordered signed log, head stamp and confirmed stamp. Each peer replays the other's legal actions from the standard opening, verifies every signature and both checkpoints, and compares the entire overlapping prefix. A shorter peer can reproduce a missing suffix. A longer peer retains its own valid log. Both must persist and agree on the same head before play. The action bound is 120, including passes. Neither peer sends a replacement board snapshot.
- A different ID, incompatible log or conflicting prefix pauses play. Choose the matching save on each device and retry, go back, or explicitly make a Medium AI copy of an unfinished game. The copy has a new ID and unsigned local replay, with the original ID recorded only as its source. It never rejoins the human game. A rematch requires mutual consent, switches colors and creates a new file. If requests cross, the old Black player's proposed ID wins.

## Save format 1

Each match is a JSON envelope under `~/Library/Application Support/org.minifish.aeroboard/Matches/` in the app's home directory. The filename is the match ID in hex. There is a 64 KiB read and write bound. A SHA-256 checksum covers the compact typed Serde serialization of the data. It detects corruption and provides no protection against a local attacker rewriting the file. Restore verifies version, file ID, checksum, legal replay, signed plies where applicable, final bitboards, turn, digest and confirmation state.

The worker applies a change to a copy, checks the previous save under an advisory writer lock and writes a mode-0600 temporary file in the same directory. It syncs the file, atomically installs it, then syncs the directory. A new ID cannot overwrite an existing file. An incompatible, damaged or externally changed file is preserved. Reopen after a failed write to reconcile what reached disk. No autosave cleanup deletes old games.
