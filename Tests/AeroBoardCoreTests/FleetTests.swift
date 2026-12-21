import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

// Last occupied cell is F6. Scanning in reading order forces the longest legal game.
let testHarbor = FleetLayout([
    .init(start: 0, vertical: false, length: 4),
    .init(start: 12, vertical: true, length: 3),
    .init(start: 34, vertical: false, length: 2),
])!

final class FleetTests: XCTestCase {
    typealias Duel = FleetMatch

    func testLayoutBoundsMovesRotationAndEchoes() throws {
        for _ in 0..<100 {
            let layout = FleetLayout.shuffled()
            XCTAssertEqual(layout.ships.map(\.length), [4, 3, 2])
            XCTAssertEqual(Set(layout.ships.flatMap(\.cells)).count, 9)
            XCTAssertEqual(try JSONDecoder().decode(FleetLayout.self, from: JSONEncoder().encode(layout)), layout)
        }
        XCTAssertEqual(FleetLayout.coordinate(0), "A1")
        XCTAssertEqual(FleetLayout.coordinate(35), "F6")
        XCTAssertEqual(testHarbor.reading(at: 0), .hit(4))
        XCTAssertEqual(testHarbor.reading(at: 4), .ripple)
        XCTAssertEqual(testHarbor.reading(at: 6), .ripple)
        XCTAssertEqual(testHarbor.reading(at: 11), .water)  // left of A3 in memory only
        XCTAssertEqual(testHarbor.reading(at: 10), .water)  // diagonal
        XCTAssertNil(testHarbor.placing(0, at: -1, vertical: false))
        XCTAssertNil(testHarbor.placing(1, at: 36, vertical: true))
        XCTAssertNil(testHarbor.placing(2, at: 1, vertical: true))
        XCTAssertEqual(testHarbor.placing(0, at: 11, vertical: false)?.ships[0].cells, [8, 9, 10, 11])
        XCTAssertEqual(testHarbor.rotated(2)?.ships[2].cells, [28, 34])
        XCTAssertEqual(testHarbor.rotated(0)?.ships[0].vertical, true)
        XCTAssertNil(FleetLayout([]))
        XCTAssertTrue(FleetLayout.Ship(start: 5, vertical: false, length: 2).cells.isEmpty)
        XCTAssertTrue(FleetLayout.Ship(start: Int.max, vertical: true, length: 4).cells.isEmpty)
    }

    private func exchange(_ from: inout Duel, _ to: inout Duel, _ action: FleetAction) throws {
        let step = try from.play(action)
        XCTAssertTrue(from.pending)
        let ack = try to.receive(step)
        XCTAssertEqual(try to.receive(step), ack)
        try from.acknowledge(ack)
        XCTAssertEqual(from.stamp, to.stamp)
    }

    private func pair(ready: Bool = true) throws -> (Duel, Duel) {
        let a = SigningKey()
        let b = SigningKey()
        let setup = FleetSetup(players: [a.pin, b.pin])
        var first = try Duel(setup, us: .black, key: a, peer: b.pin)
        var second = try Duel(setup, us: .white, key: b, peer: a.pin)
        if ready {
            try second.arrange(testHarbor)
            try second.lock()
            XCTAssertNil(second.automatic)
            try first.arrange(testHarbor)
            try first.lock()
            let one = try XCTUnwrap(first.automatic)
            try exchange(&first, &second, one)
            let two = try XCTUnwrap(second.automatic)
            try exchange(&second, &first, two)
        }
        return (first, second)
    }

    func testScopeAndInvitationCannotMixGamesOrRematches() throws {
        let key = SigningKey()
        let peer = SigningKey()
        let name = Peer(certificate: .randomID(), pin: key.pin, scope: .lobby)
        XCTAssertEqual(Peer(name: name.name, scope: .lobby), name)
        XCTAssertNil(Peer(name: name.name, scope: .resumeFleet(.randomID())))
        let id = Bytes.randomID()
        let resume = Peer(certificate: .randomID(), pin: key.pin, scope: .resumeFleet(id))
        XCTAssertTrue(resume.matches(key.pin))
        XCTAssertFalse(try XCTUnwrap(Peer(name: resume.name, scope: .resumeFleet(.randomID()))).matches(key.pin))
        var session = Session(local: key, remote: peer.pin, kind: .fleet)
        var current: GameRecord?
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        XCTAssertThrowsError(
            try session.receive(.fleetInvite(FleetSetup(rules: 2, players: [peer.pin, key.pin])), store, &current))
        XCTAssertNil(try session.receive(.fleetInvite(FleetSetup(players: [peer.pin, key.pin])), store, &current))
        XCTAssertThrowsError(try session.receive(.invite(Setup(players: [peer.pin, key.pin])), store, &current))
        XCTAssertThrowsError(try session.receive(.route(.verified), store, &current))
        XCTAssertTrue(try store.list().games.isEmpty)
    }

    func testShotSoundsOnlyFollowNewVerifiedResults() throws {
        func screen(_ match: Duel) -> Screen {
            Screen(
                table: nil, nearby: Nearby(state: .connected), games: [], damaged: 0, note: "",
                fleet: FleetTable(match, playable: true))
        }
        var (a, b) = try pair()
        for (target, sound) in [
            (5, GameSound.splash), (4, .ripple), (0, .hit), (0, .hit), (1, .hit), (1, .hit), (2, .hit), (2, .hit),
            (3, .sink), (3, .sink),
        ] {
            let before = screen(a)
            try exchange(&a, &b, .fire(target))
            let fired = screen(a)
            XCTAssertEqual(GameSound.changes(from: before, to: fired), [.fire])
            let answer = try XCTUnwrap(b.automatic)
            try exchange(&b, &a, answer)
            let after = screen(a)
            XCTAssertEqual(GameSound.changes(from: fired, to: after), [sound])
            XCTAssertEqual(GameSound.changes(from: before, to: after), [.fire, sound])
            XCTAssertEqual(GameSound.changes(from: after, to: after), [])
            swap(&a, &b)
        }
    }

    func testLockBeforeFiringAndCellProofPrivacy() throws {
        var (a, b) = try pair(ready: false)
        try a.arrange(testHarbor)
        XCTAssertThrowsError(try a.play(.fire(0)))
        try a.lock()
        XCTAssertThrowsError(try a.arrange(.shuffled()))
        XCTAssertThrowsError(try a.lock())
        XCTAssertThrowsError(try a.play(.fire(0)))
        let seal = try XCTUnwrap(a.automatic)
        try exchange(&a, &b, seal)
        XCTAssertThrowsError(try b.play(.fire(2)))
        try b.arrange(testHarbor)
        try b.lock()
        let other = try XCTUnwrap(b.automatic)
        XCTAssertNotEqual(seal, other)
        try exchange(&b, &a, other)
        XCTAssertThrowsError(try b.play(.fire(0)))
        for i in [-1, 36, Int.max] { XCTAssertThrowsError(try a.play(.fire(i))) }
        try exchange(&a, &b, .fire(4))
        XCTAssertNil(a.automatic)
        XCTAssertThrowsError(try b.play(.reveal(FleetSecret())))
        let report = try XCTUnwrap(b.automatic)
        guard case .report(let proof) = report else { return XCTFail() }
        XCTAssertEqual(proof.count, 17)
        let step = try b.play(report)
        var wrong = proof
        wrong[0] = 0
        let fake = FleetEntry(action: .report(wrong), signature: step.entry.signature)
        let before = a.stamp
        XCTAssertThrowsError(try a.receive(FleetStep(player: .white, entry: fake, after: step.after)))
        XCTAssertEqual(a.stamp, before)
        try b.acknowledge(a.receive(step))
        XCTAssertEqual(a.sea.shots.last?.reading, .ripple)
        XCTAssertNil(FleetTable(a, playable: true).opponent)
        let publicLog = try Frames.encode(.fleetHistory(b.history()))
        let text = String(decoding: publicLog, as: UTF8.self)
        for field in ["seed", "layout", "secret", "ships", "key", "reveal"] {
            XCTAssertFalse(text.contains("\"\(field)\""))
        }
        try exchange(&b, &a, .fire(0))
        let answer = try XCTUnwrap(a.automatic)
        try exchange(&a, &b, answer)
        XCTAssertThrowsError(try a.play(.fire(4)))
        XCTAssertEqual(b.sea.shots.last?.reading, .hit(4))
    }

    func testOpeningsAreBoundToThePlayerGameAndSquare() throws {
        let secret = FleetSecret(layout: testHarbor)
        let id = Bytes.randomID()
        let opening = secret.opening(at: 0)
        let hash = FleetSecret.hash(opening, id: id, owner: .black, square: 0)
        XCTAssertNotEqual(hash, FleetSecret.hash(opening, id: id, owner: .white, square: 0))
        XCTAssertNotEqual(hash, FleetSecret.hash(opening, id: .randomID(), owner: .black, square: 0))
        XCTAssertNotEqual(hash, FleetSecret.hash(opening, id: id, owner: .black, square: 1))
        var sea = FleetSea()
        XCTAssertThrowsError(try sea.apply(.seal(Data()), id: id))
        try sea.apply(.seal(secret.commitment(id: id, owner: .black)), id: id)
        try sea.apply(.seal(secret.commitment(id: id, owner: .white)), id: id)
        XCTAssertThrowsError(try sea.apply(.reveal(secret), id: id))
        try sea.apply(.fire(0), id: id)
        let original = sea
        for wrong in [Data(), secret.opening(at: 1), FleetSecret(layout: testHarbor).opening(at: 0)] {
            XCTAssertThrowsError(try sea.apply(.report(wrong), id: id))
            XCTAssertEqual(sea, original)
        }
        XCTAssertThrowsError(try sea.apply(.report(opening), id: .randomID()))
        try sea.apply(.report(opening), id: id)
        XCTAssertEqual(sea.hits(.black), 1)
        XCTAssertThrowsError(try sea.apply(.report(opening), id: id))
    }

    func testReplayLostShotLostReplyForkAndTampering() throws {
        var (a, b) = try pair()
        var fork = a
        let shot = try a.play(.fire(7))
        let altered = FleetStep(
            player: .black, entry: shot.entry,
            after: Stamp(id: a.setup.id, seq: shot.after.seq, digest: []))
        XCTAssertThrowsError(try b.receive(altered))
        XCTAssertThrowsError(try b.receive(FleetStep(player: .white, entry: shot.entry, after: shot.after)))
        let recent = try a.history()
        let stale = try b.history()
        _ = try b.reconcile(recent)
        _ = try a.reconcile(stale)
        XCTAssertTrue(a.pending)
        try a.acknowledge(b.stamp)
        XCTAssertEqual(try b.receive(shot), a.stamp)
        XCTAssertNotNil(b.automatic)
        let reply = try b.play(XCTUnwrap(b.automatic))
        XCTAssertThrowsError(try b.play(.fire(5)))
        _ = try a.reconcile(b.history())
        _ = try b.reconcile(a.history())
        XCTAssertEqual(try a.receive(reply), b.stamp)
        XCTAssertEqual(try a.history(), try b.history())
        _ = try fork.play(.fire(1))
        let head = a.stamp
        XCTAssertThrowsError(try a.reconcile(fork.history()))
        let bad = FleetHistory(setup: a.setup, log: a.log, head: head, confirmed: shot.after)
        XCTAssertThrowsError(try b.reconcile(bad))
        XCTAssertEqual(a.stamp, head)
    }

    func testPrivateSaveStaleWriterAndSeparateLibrary() throws {
        var (a, _) = try pair(ready: false)
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.create(.fleet(a))
        let solo = try Match(.medium)
        try store.create(solo)
        var copy = a
        try store.update(&a) {
            try $0.arrange(testHarbor)
            try $0.lock()
        }
        XCTAssertThrowsError(try store.update(&copy) { try $0.arrange(.shuffled()) })
        XCTAssertFalse(copy.locked)
        let id = a.setup.id
        let restored = try XCTUnwrap(store.loadRecord(id).duel)
        XCTAssertTrue(restored.locked)
        XCTAssertEqual(restored.layout, testHarbor)
        XCTAssertEqual(restored.key, a.key)
        XCTAssertThrowsError(try store.load(id))
        let files = try store.list()
        XCTAssertEqual(files.games.count, 2)
        XCTAssertEqual(files.games.filter { $0.kind == .fleet }.count, 1)
        let url = store.url(id)
        let attr = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attr[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let bad = Data("corrupted".utf8)
        try bad.write(to: url)
        XCTAssertEqual(try store.list().damaged, 1)
        let action = try XCTUnwrap(a.automatic)
        XCTAssertThrowsError(try store.update(&a) { try $0.play(action) })
        XCTAssertEqual(try Data(contentsOf: url), bad)
        XCTAssertEqual(try store.load(solo.setup.id), solo)
    }

    func testLongestGameAndVerifiedFinalRevealFitInOneFrame() throws {
        var (a, b) = try pair()
        for i in 0..<36 {
            try exchange(&a, &b, .fire(i))
            let report = try XCTUnwrap(b.automatic)
            try exchange(&b, &a, report)
            if i == 35 { break }
            try exchange(&b, &a, .fire(i))
            let reply = try XCTUnwrap(a.automatic)
            try exchange(&a, &b, reply)
        }
        XCTAssertEqual(a.sea.shots.count, 71)
        XCTAssertEqual(a.sea.winner, .black)
        XCTAssertFalse(a.sea.finished)
        XCTAssertNil(FleetTable(b, playable: true).opponent)
        XCTAssertThrowsError(try b.play(.reveal(FleetSecret())))
        let reveal = try XCTUnwrap(b.automatic)
        try exchange(&b, &a, reveal)
        let last = try a.play(XCTUnwrap(a.automatic))
        XCTAssertFalse(FleetTable(a, playable: true).finished)
        _ = try b.reconcile(a.history())
        try a.acknowledge(b.stamp)
        XCTAssertEqual(a.stamp.seq, 146)
        XCTAssertEqual(try b.receive(last), a.stamp)
        XCTAssertTrue(a.sea.finished)
        XCTAssertEqual(FleetTable(a, playable: true).opponent, testHarbor)
        XCTAssertEqual(a.sea.hits(.black), 9)
        XCTAssertEqual(b.sea.hits(.white), 8)
        XCTAssertEqual(a.sea.shots.filter { $0.shooter == .black && $0.sunk }.count, 3)
        XCTAssertThrowsError(try a.play(.fire(1)))
        let history = try a.history()
        let frame = try Frames.encode(.fleetHistory(history))
        XCTAssertLessThan(frame.count, Frames.limit)
        var reader = Frames()
        XCTAssertEqual(try reader.push(frame), [.fleetHistory(try b.history())])
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        try store.create(.fleet(a))
        XCTAssertEqual(try store.loadRecord(a.setup.id).duel?.history(), history)
        print("Fleet maximum history frame \(frame.count) bytes.")
    }
}
