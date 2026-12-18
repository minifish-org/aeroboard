import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

private final class Endpoint {
    let store: Store
    var match: Match?
    var session: Session
    var frames = Frames()

    init(_ key: SigningKey, _ other: SigningKey) throws {
        store = try temporaryStore()
        session = Session(local: key, remote: other.pin)
    }

    deinit { try? FileManager.default.removeItem(at: store.directory) }

    func open(outgoing: Bool) throws -> Message? {
        session = Session(local: session.local, remote: session.remote)
        return try session.start(outgoing: outgoing, saved: match)
    }

    func receive(_ message: Message) throws -> Message? {
        let bytes = try Frames.encode(message)
        var decoded: [Message] = []
        for part in stride(from: 0, to: bytes.count, by: 13) {
            decoded += try frames.push(bytes[part..<min(part + 13, bytes.count)])
        }
        guard decoded == [message] else { throw GameError.invalid }
        return try session.receive(decoded[0], store, &match)
    }

    func confirm() throws -> [Message] { try session.confirm(store, &match) }

    func play(_ action: Action) throws -> Message {
        var copy = try XCTUnwrap(match)
        let step = try store.update(&copy) { try $0.play(action) }
        match = copy
        return .action(step)
    }

    func reload() throws {
        match = try store.load(XCTUnwrap(match?.setup.id))
    }

    func rematch() throws -> Message { try session.rematch(store, &match) }
}

final class ProtocolTests: XCTestCase {
    private func pair(accepted: Bool = true) throws -> (Endpoint, Endpoint) {
        let black = SigningKey()
        let white = SigningKey()
        let a = try Endpoint(black, white)
        let b = try Endpoint(white, black)
        XCTAssertNil(try b.open(outgoing: false))
        XCTAssertNil(try b.receive(XCTUnwrap(a.open(outgoing: true))))
        guard accepted else { return (a, b) }
        let first = try a.confirm()
        XCTAssertEqual(first.count, 1)
        XCTAssertNil(try b.receive(first[0]))
        XCTAssertNil(a.match)
        XCTAssertNil(b.match)
        let both = try b.confirm()
        XCTAssertEqual(both.count, 2)
        let ready = try XCTUnwrap(a.receive(both[0]))
        XCTAssertNil(try a.receive(both[1]))
        XCTAssertNil(try b.receive(ready))
        XCTAssertEqual(a.session.phase, .playing)
        XCTAssertEqual(b.session.phase, .playing)
        return (a, b)
    }

    private func reconnect(_ a: Endpoint, _ b: Endpoint) throws {
        try a.reload()
        try b.reload()
        let first = try XCTUnwrap(a.open(outgoing: true))
        let second = try XCTUnwrap(b.open(outgoing: false))
        let one = try XCTUnwrap(a.receive(second))
        let two = try XCTUnwrap(b.receive(first))
        XCTAssertNil(try b.receive(one))
        XCTAssertNil(try a.receive(two))
        XCTAssertEqual(try a.match?.history(), try b.match?.history())
    }

    func testConsentAndWrongIdentities() throws {
        let (a, b) = try pair(accepted: false)
        let okay = try a.confirm()
        XCTAssertNil(try b.receive(okay[0]))
        XCTAssertThrowsError(try a.confirm())
        XCTAssertTrue(try a.store.list().games.isEmpty)
        XCTAssertTrue(try b.store.list().games.isEmpty)
        XCTAssertThrowsError(try b.receive(.ready(Stamp(id: .randomID(), seq: 0, digest: []))))
        let (x, _) = try pair()
        var imposter = Session(local: x.session.local, remote: SigningKey().pin)
        XCTAssertThrowsError(try imposter.start(outgoing: false, saved: x.match))
        var fresh = Session(local: a.session.local, remote: a.session.remote)
        var match: Match?
        let right = [a.session.remote, a.session.local.pin]
        for setup in [
            Setup(rules: 2, players: right), Setup(players: Array(right.reversed())),
            Setup(players: [right[0], right[0]]), Setup(players: []), Setup(players: nil),
            Setup(id: [1], players: right),
        ] {
            XCTAssertThrowsError(try fresh.receive(.invite(setup), a.store, &match))
        }
        XCTAssertNil(match)
    }

    func testInvalidStepCannotCommitOrGetReceipt() throws {
        let (a, b) = try pair()
        guard case .action(let valid) = try a.play(.place(26)) else { return XCTFail() }
        let original = try XCTUnwrap(b.match)
        let stamp = valid.after
        func bad(_ id: Bytes? = nil, _ seq: Int? = nil, _ digest: Bytes? = nil) -> Step {
            Step(
                player: .black, play: valid.play,
                after: Stamp(id: id ?? stamp.id, seq: seq ?? stamp.seq, digest: digest ?? stamp.digest))
        }
        for invalid in [
            bad(.randomID()), bad(nil, 2), bad(nil, -1), bad(nil, .max), bad(nil, 0), bad(nil, nil, []),
            Step(player: .white, play: valid.play, after: stamp),
            Step(player: .black, play: Ply(action: .pass, signature: valid.play.signature), after: stamp),
            Step(player: .black, play: Ply(action: .place(26), signature: nil), after: stamp),
            Step(
                player: .black, play: Ply(action: .place(26), signature: String(repeating: "0", count: 128)),
                after: stamp),
        ] {
            XCTAssertThrowsError(try b.receive(.action(invalid)))
            XCTAssertEqual(original, b.match)
            XCTAssertEqual(try b.store.load(original.setup.id), original)
        }
        XCTAssertThrowsError(try a.receive(.ack(bad(nil, 1, [1]).after)))
        XCTAssertTrue(a.match?.pending == true)
        XCTAssertThrowsError(try a.play(.place(20)))
        try Data("damaged".utf8).write(to: b.store.url(original.setup.id))
        XCTAssertThrowsError(try b.receive(.action(valid)))
        XCTAssertEqual(original, b.match)
    }

    func testRetransmissionAckLossSignedReplyAndRecovery() throws {
        let (a, b) = try pair()
        let c4 = try a.play(.place(26))
        let lost = try XCTUnwrap(b.receive(c4))
        XCTAssertEqual(try b.receive(c4), lost)
        XCTAssertTrue(a.match?.pending == true)
        let e3 = try b.play(.place(20))
        let ack = try XCTUnwrap(a.receive(e3))
        XCTAssertFalse(try XCTUnwrap(a.match).pending)
        XCTAssertNil(try a.receive(lost))
        XCTAssertNil(try b.receive(ack))
        XCTAssertEqual(try b.receive(c4), lost)
        XCTAssertEqual(try a.match?.history(), try b.match?.history())
        _ = try a.play(.place(13))  // Drop the whole frame and reload both processes.
        try reconnect(a, b)
        XCTAssertEqual(a.match?.log.count, 3)
        XCTAssertEqual(b.match?.confirmed, 3)
        let next = try b.play(.place(XCTUnwrap(b.match).board.legal.trailingZeroBitCount))
        _ = try a.receive(next)  // Drop only the receipt.
        try reconnect(a, b)
        XCTAssertEqual(b.match?.confirmed, 4)
        XCTAssertEqual(try a.receive(next), .ack(try XCTUnwrap(a.match).stamp))
    }

    func testGenuinelySignedForksAndFalseConfirmations() throws {
        let (a, b) = try pair()
        var alternative = try XCTUnwrap(a.match)
        _ = try a.play(.place(26))
        _ = try b.receive(.action(alternative.play(.place(19))))
        let before = try XCTUnwrap(a.match)
        let other = try XCTUnwrap(b.match).history()
        XCTAssertThrowsError(try a.match?.reconcile(other)) { error in
            guard case GameError.divergent = error else { return XCTFail() }
        }
        let bad = History(
            setup: other.setup, log: other.log, head: other.head,
            confirmed: Stamp(id: other.setup.id, seq: -1, digest: other.head.digest))
        XCTAssertThrowsError(try a.match?.reconcile(bad))
        XCTAssertEqual(a.match, before)
        XCTAssertEqual(try a.store.load(before.setup.id), before)
        let fork = try before.branch(.medium)
        XCTAssertEqual(fork.source, before.setup.id)
        XCTAssertNil(fork.key)
        XCTAssertTrue(fork.log.allSatisfy { $0.signature == nil })
        XCTAssertEqual(fork.board, before.board)
        try a.store.create(fork)
        XCTAssertEqual(try a.store.list().games.count, 2)
        XCTAssertThrowsError(try fork.history())
        XCTAssertThrowsError(
            try a.match?.reconcile(
                History(
                    setup: fork.setup, log: fork.log, head: fork.stamp,
                    confirmed: fork.stamp)))
    }

    func testInterruptionsForcedPassesAndCrossedRematch() throws {
        let (a, b) = try pair()
        var last: Message?
        for seq in 0..<120 {
            let board = try XCTUnwrap(a.match).board
            if board.finished { break }
            let (actor, recipient) = board.turn == .black ? (a, b) : (b, a)
            let action = board.mustPass ? Action.pass : .place(board.legal.trailingZeroBitCount)
            let message = try actor.play(action)
            last = message
            if seq.isMultiple(of: 13) { try reconnect(a, b) }
            let ack = try XCTUnwrap(recipient.receive(message))
            if seq.isMultiple(of: 11) { try reconnect(a, b) }
            XCTAssertNil(try actor.receive(ack))
            XCTAssertEqual(try a.match?.history(), try b.match?.history())
        }
        let first = try XCTUnwrap(a.match)
        XCTAssertTrue(first.board.finished)
        XCTAssertEqual(first.board, b.match?.board)
        XCTAssertTrue(first.log.contains { $0.action == .pass })
        let offer = try a.rematch()
        if case .action(let step) = last {
            let recipient = step.player == .black ? b : a
            XCTAssertEqual(try recipient.receive(.action(step)), .ack(step.after))
        }
        XCTAssertNil(try b.receive(offer))
        XCTAssertNil(try a.receive(b.session.declineRematch()))
        XCTAssertEqual(first, a.match)
        let x = try a.rematch()
        let y = try b.rematch()
        XCTAssertNil(try a.receive(y))
        let one = try XCTUnwrap(b.receive(x))
        let two = try XCTUnwrap(a.receive(one))
        XCTAssertNil(try b.receive(two))
        XCTAssertEqual(a.match?.us, .white)
        XCTAssertEqual(b.match?.us, .black)
        XCTAssertNotEqual(first.setup.id, a.match?.setup.id)
        XCTAssertEqual(try a.match?.history(), try b.match?.history())
        XCTAssertEqual(try a.store.load(first.setup.id), first)
    }
}
