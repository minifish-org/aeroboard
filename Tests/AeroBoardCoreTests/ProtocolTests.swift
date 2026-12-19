import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

private final class Endpoint {
    let store: Store
    var current: GameRecord?
    var match: Match? {
        get { current?.discs }
        set { current = newValue.map(GameRecord.reversi) }
    }
    var session: Session
    var frames = Frames()

    init(_ key: SigningKey, _ other: SigningKey, kind: GameKind) throws {
        store = try temporaryStore()
        session = Session(local: key, remote: other.pin, kind: kind)
    }

    deinit { try? FileManager.default.removeItem(at: store.directory) }

    func open(outgoing: Bool) throws -> Message? {
        session = Session(local: session.local, remote: session.remote, kind: session.kind)
        return try session.start(outgoing: outgoing, saved: current)
    }

    func receive(_ message: Message) throws -> Message? {
        let bytes = try Frames.encode(message)
        var decoded: [Message] = []
        for part in stride(from: 0, to: bytes.count, by: 13) {
            decoded += try frames.push(bytes[part..<min(part + 13, bytes.count)])
        }
        guard decoded == [message] else { throw GameError.invalid }
        return try session.receive(decoded[0], store, &current)
    }

    func confirm() throws -> [Message] { try session.confirm(store, &current) }

    func play(_ action: Action) throws -> Message {
        var copy = try XCTUnwrap(match)
        let step = try store.update(&copy) { try $0.play(action) }
        match = copy
        return .action(step)
    }

    func deploy() throws {
        var duel = try XCTUnwrap(current?.duel)
        try store.update(&duel) {
            try $0.arrange(testHarbor)
            try $0.lock()
        }
        current = .fleet(duel)
    }

    func order(_ square: Int? = nil) throws -> Message {
        var duel = try XCTUnwrap(current?.duel)
        let action = try XCTUnwrap(square.map(FleetAction.fire) ?? duel.automatic)
        let step = try store.update(&duel) { try $0.play(action) }
        current = .fleet(duel)
        return .fleetStep(step)
    }

    func reload() throws {
        current = try store.loadRecord(XCTUnwrap(current?.stamp.id))
    }

    func rematch() throws -> Message { try session.rematch(store, &current) }
}

final class ProtocolTests: XCTestCase {
    func testFirstInvitationBindsGameUntilBothVerify() throws {
        let inviter = SigningKey()
        let guest = SigningKey()
        let a = try Endpoint(inviter, guest, kind: .route)
        let b = try Endpoint(guest, inviter, kind: .reversi)
        let invite = try XCTUnwrap(a.open(outgoing: true))
        XCTAssertNil(try b.open(outgoing: false))
        XCTAssertThrowsError(try b.receive(.route(.verified)))
        XCTAssertThrowsError(try b.receive(.route(.invite(rules: 0))))
        XCTAssertEqual(b.session.kind, .reversi)
        XCTAssertNil(try b.receive(invite))
        XCTAssertEqual(b.session.kind, .route)
        XCTAssertThrowsError(try b.receive(.invite(Setup(players: [inviter.pin, guest.pin]))))
        XCTAssertThrowsError(try b.receive(.fleetInvite(FleetSetup(players: [inviter.pin, guest.pin]))))
        XCTAssertThrowsError(try b.receive(.verified(Stamp(id: .randomID(), seq: 0, digest: []))))
        XCTAssertNil(try b.receive(XCTUnwrap(a.confirm().first)))
        XCTAssertEqual(b.session.phase, .verify(incoming: true, confirmed: false))
        XCTAssertThrowsError(try a.confirm())
        XCTAssertNil(try a.receive(XCTUnwrap(b.confirm().first)))
        XCTAssertEqual(a.session.phase, .joinedRoute(inviter: true))
        XCTAssertEqual(b.session.phase, .joinedRoute(inviter: false))
        XCTAssertTrue(try a.store.list().games.isEmpty)
        XCTAssertTrue(try b.store.list().games.isEmpty)
    }

    private func pair(accepted: Bool = true, kind: GameKind = .reversi) throws -> (Endpoint, Endpoint) {
        let black = SigningKey()
        let white = SigningKey()
        let a = try Endpoint(black, white, kind: kind)
        let b = try Endpoint(white, black, kind: kind)
        XCTAssertNil(try b.open(outgoing: false))
        XCTAssertNil(try b.receive(XCTUnwrap(a.open(outgoing: true))))
        guard accepted else { return (a, b) }
        let first = try a.confirm()
        XCTAssertEqual(first.count, 1)
        XCTAssertNil(try b.receive(first[0]))
        XCTAssertNil(a.current)
        XCTAssertNil(b.current)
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
        XCTAssertEqual(try a.current?.duel?.history(), try b.current?.duel?.history())
    }

    func testFleetFramesRecoverEveryPhaseAndCrossedRematch() throws {
        let (a, b) = try pair(kind: .fleet)
        func deliver(_ sender: Endpoint, _ receiver: Endpoint, _ square: Int? = nil) throws {
            let message = try sender.order(square)
            let ack = try XCTUnwrap(receiver.receive(message))
            XCTAssertNil(try sender.receive(ack))
        }
        try b.deploy()
        try reconnect(a, b)
        XCTAssertEqual(a.current?.duel?.locked, false)
        XCTAssertEqual(b.current?.duel?.locked, true)
        try a.deploy()
        try deliver(a, b)
        let seal = try b.order()
        try reconnect(a, b)
        XCTAssertEqual(try a.receive(seal), .ack(try XCTUnwrap(b.current?.stamp)))
        for (i, square) in testHarbor.ships.flatMap(\.cells).enumerated() {
            try deliver(a, b, square)
            if i == 1 { try reconnect(a, b) }  // A target is pending.
            try deliver(b, a)
            if i == 8 { break }
            try deliver(b, a, 15 + i)
            try deliver(a, b)
        }
        XCTAssertEqual(a.current?.duel?.sea.winner, .black)
        let opening = try b.order()
        _ = try a.receive(opening)  // Drop the first disclosure receipt.
        try reconnect(a, b)
        XCTAssertFalse(try XCTUnwrap(a.current).finished)
        _ = try a.order()  // Drop the final disclosure before delivery.
        try reconnect(a, b)
        let result = try XCTUnwrap(a.current?.duel)
        XCTAssertTrue(result.sea.finished)
        XCTAssertEqual(result.confirmed, result.log.count)
        let x = try a.rematch()
        let y = try b.rematch()
        XCTAssertNil(try a.receive(y))
        let ready = try XCTUnwrap(b.receive(x))
        XCTAssertNil(try b.receive(XCTUnwrap(a.receive(ready))))
        XCTAssertEqual(a.current?.us, .white)
        XCTAssertEqual(b.current?.us, .black)
        XCTAssertNotEqual(a.current?.stamp.id, result.setup.id)
        XCTAssertEqual(a.current?.stamp, b.current?.stamp)
        XCTAssertThrowsError(try a.receive(opening))
        XCTAssertEqual(try a.store.loadRecord(result.setup.id).duel, result)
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
        XCTAssertThrowsError(try imposter.start(outgoing: false, saved: x.current))
        var fresh = Session(local: a.session.local, remote: a.session.remote)
        var current: GameRecord?
        let right = [a.session.remote, a.session.local.pin]
        for setup in [
            Setup(rules: 2, players: right), Setup(players: Array(right.reversed())),
            Setup(players: [right[0], right[0]]), Setup(players: []), Setup(players: nil),
            Setup(id: [1], players: right),
        ] {
            XCTAssertThrowsError(try fresh.receive(.invite(setup), a.store, &current))
        }
        XCTAssertNil(current)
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
