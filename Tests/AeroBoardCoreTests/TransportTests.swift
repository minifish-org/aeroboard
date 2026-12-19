import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class TransportTests: XCTestCase {
    func testSharedLobbyExcludesOlderSearchesAndRecovery() throws {
        let key = SigningKey()
        let lobby = Peer(certificate: .randomID(), pin: key.pin, scope: .lobby)
        let group = Peer(certificate: .randomID(), pin: key.pin, scope: .assembling)
        XCTAssertEqual(Peer.Scope.lobby.discover(lobby.name), lobby)
        XCTAssertEqual(Peer.Scope.lobby.discover(group.name), group)
        XCTAssertEqual(Peer.Scope.assembling.discover(lobby.name), lobby)
        XCTAssertNil(Peer.Scope.assembling.discover(group.name))
        XCTAssertEqual(Peer.choices([group, lobby]).map(\.token), [lobby.name])
        for prefix in ["p2-", "f2-", "a3-"] {
            XCTAssertNil(Peer.Scope.lobby.discover(prefix + lobby.name.dropFirst(3)))
        }
        for scope in [Peer.Scope.resumeReversi, .resumeFleet(.randomID()), .resumeRoute(.randomID() + key.pin)] {
            let saved = Peer(certificate: .randomID(), pin: key.pin, scope: scope)
            XCTAssertNil(Peer.Scope.lobby.discover(saved.name))
            XCTAssertNil(scope.discover(lobby.name))
            XCTAssertNil(scope.discover(group.name))
            XCTAssertEqual(scope.discover(saved.name), saved)
        }
    }

    func testEachSplitAndCoalescing() throws {
        let messages: [Message] = [.ping, .invite(Setup(players: [SigningKey().pin, SigningKey().pin])), .leave]
        let data = try messages.reduce(into: Data()) { $0.append(try Frames.encode($1)) }
        for offset in 0...data.count {
            var parser = Frames()
            let first = try parser.push(data.prefix(offset))
            let last = try parser.push(data.dropFirst(offset))
            XCTAssertEqual(first + last, messages)
            XCTAssertFalse(parser.incomplete)
        }
        var parser = Frames()
        var decoded: [Message] = []
        for byte in data { decoded += try parser.push(Data([byte])) }
        XCTAssertEqual(decoded, messages)
    }

    func testBadLengthsUnknownVersionAndMalformedInput() throws {
        let wrong = try JSONEncoder().encode(Packet(version: 1, message: .ping))
        for bytes in [
            Data([0, 0, 0, 0]), Data([0, 0, 128, 1]), Data(repeating: 255, count: 4),
            Data([0, 0, 0, 2, 123, 125]), Data([0, 0, 0, 1, 0]),
            Data([0, 0, 0, UInt8(wrong.count)]) + wrong,
        ] {
            var parser = Frames()
            XCTAssertThrowsError(try parser.push(bytes))
        }
        let valid = try Frames.encode(.pong)
        var parser = Frames()
        XCTAssertThrowsError(try parser.push(Data(Array(repeating: valid, count: 129).joined())))
        var partial = Frames()
        XCTAssertTrue(try partial.push(valid.dropLast()).isEmpty)
        XCTAssertTrue(partial.incomplete)
    }

    func testMaximumRecoveryFits() throws {
        let setup = Setup(players: [SigningKey().pin, SigningKey().pin])
        let head = Stamp(id: setup.id, seq: 120, digest: Bytes(repeating: 255, count: 32))
        let play = Ply(action: .place(63), signature: String(repeating: "f", count: 128))
        let history = History(setup: setup, log: Array(repeating: play, count: 120), head: head, confirmed: head)
        let encoded = try Frames.encode(.history(history))
        XCTAssertLessThan(encoded.count, Frames.limit)
        var parser = Frames()
        XCTAssertEqual(try parser.push(encoded), [.history(history)])
        let over = History(setup: setup, log: Array(repeating: play, count: 240), head: head, confirmed: head)
        XCTAssertThrowsError(try Frames.encode(.history(over)))
    }

    func testProofRejectsReplaySubstitutedKeysAndWrongOpponent() throws {
        let alice = SigningKey()
        let bob = SigningKey()
        let attacker = SigningKey()
        let first = try Identity()
        let second = try Identity()
        XCTAssertNotEqual(first.certificate, second.certificate)
        let binding = Bytes.randomID().sha256
        let peer = Peer(certificate: first.certificate, pin: alice.pin, scope: .resumeReversi)
        let another = Peer(certificate: second.certificate, pin: alice.pin, scope: .resumeReversi)
        XCTAssertEqual(Peer(name: peer.name, scope: .resumeReversi), peer)
        XCTAssertEqual(peer.name.utf8.count, 63)
        XCTAssertNil(Peer(name: peer.name, scope: .lobby))
        XCTAssertNil(Peer(name: peer.name + "x", scope: .resumeReversi))
        XCTAssertNil(Peer(name: "p1-" + String(repeating: "a", count: 60), scope: .lobby))
        XCTAssertFalse(peer.matches(bob.pin))
        XCTAssertNotEqual(peer.prefersOutgoing(to: another), another.prefersOutgoing(to: peer))
        let proof = try Proof(key: alice, peer: peer, binding: binding)
        try proof.verify(peer, binding: binding, expected: alice.pin)
        XCTAssertThrowsError(try proof.verify(peer, binding: .randomID(), expected: alice.pin))
        XCTAssertThrowsError(try proof.verify(another, binding: binding, expected: alice.pin))
        XCTAssertThrowsError(try proof.verify(peer, binding: binding, expected: bob.pin))
        let forged = try Proof(key: attacker, peer: peer, binding: binding)
        XCTAssertThrowsError(try forged.verify(peer, binding: binding, expected: nil))
        XCTAssertThrowsError(try forged.verify(peer, binding: binding, expected: alice.pin))
    }

    func testDuplicateLabelsAndDisappearingPeers() throws {
        let alice = Peer(certificate: .randomID(), pin: SigningKey().pin, scope: .lobby)
        var next = Array(alice.name.utf8)
        next[8] = next[8] == 97 ? 98 : 97
        let clone = try XCTUnwrap(Peer(name: String(decoding: next, as: UTF8.self), scope: .lobby))
        XCTAssertNotEqual(alice.name, clone.name)
        XCTAssertEqual(alice.label, clone.label)
        let duplicate = Peer.choices([alice, clone])
        XCTAssertEqual(duplicate.count, 1)
        XCTAssertNil(duplicate.first?.token)
        XCTAssertEqual(Peer.choices([clone]).first?.token, clone.name)
        XCTAssertTrue(Peer.choices([]).isEmpty)

        let history = Radio.LocalServices()
        _ = history.register(alice)
        let fresh = Peer(certificate: .randomID(), pin: SigningKey().pin, scope: .lobby)
        let excluded = history.register(fresh)
        XCTAssertTrue(excluded.contains(alice.name))
        XCTAssertTrue(excluded.contains(fresh.name))
        XCTAssertFalse(excluded.contains(clone.name), "Never exclude a peer by the short display label")
        XCTAssertFalse(Radio.LocalServices().register(clone).contains(alice.name))
    }

    func testIdleRetryAndPathHandover() {
        typealias Policy = Radio.Maintenance
        XCTAssertEqual(Policy.next(silent: 0.49, down: nil, pending: nil), .wait)
        XCTAssertEqual(Policy.next(silent: 0.5, down: nil, pending: nil), .ping)
        XCTAssertEqual(Policy.next(silent: 1.5, down: 0.249, pending: nil), .wait)
        XCTAssertEqual(Policy.next(silent: 1.5, down: 0.25, pending: nil), .reconnect)
        XCTAssertEqual(Policy.next(silent: 5, down: nil, pending: nil), .reconnect)
        XCTAssertEqual(Policy.next(silent: 0, down: nil, pending: (1, false)), .retry)
        XCTAssertEqual(Policy.next(silent: 0, down: nil, pending: (2, true)), .wait)
        XCTAssertEqual(Policy.next(silent: 0, down: nil, pending: (4, true)), .reconnect)
    }
}
