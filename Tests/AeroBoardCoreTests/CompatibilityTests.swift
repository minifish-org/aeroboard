import CryptoKit
import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class CompatibilityTests: XCTestCase {
    func testFirstFormatAndExplicitUpgrade() throws {
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let match = try Match(.medium, id: Array(0..<16))
        let payload =
            #"{"game":{"setup":{"id":[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15],"rules":1,"initial":{"black":34628173824,"white":68853694464,"turn":"black"},"players":null},"log":[],"board":{"black":34628173824,"white":68853694464,"turn":"black"},"digest":[61,255,146,54,172,144,242,106,124,54,196,214,89,93,237,8,177,135,82,186,187,177,70,80,2,82,92,6,29,55,96,172]},"us":"black","opponent":{"computer":{"level":"medium","source":null}}}"#
        let checksum = Bytes(payload.utf8).sha256.map(String.init).joined(separator: ",")
        let bytes = Data("{\"format\":1,\"data\":\(payload),\"checksum\":[\(checksum)]}".utf8)
        let url = store.url(match.setup.id)
        try bytes.write(to: url)
        var loaded = try store.load(match.setup.id)
        XCTAssertEqual(loaded, match)
        XCTAssertEqual(try store.list().games.count, 1)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        try store.update(&loaded) { try $0.play(.place(26)) }
        XCTAssertEqual(try store.load(match.setup.id), loaded)
        let value = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        XCTAssertEqual(value?["format"] as? Int, 2)
    }

    func testSavedKeyIdentityAndLegacySignedHistory() throws {
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let local = SigningKey()
        let other = SigningKey()
        let setup = Setup(players: [local.pin, other.pin])
        var match = try Match(setup, us: .black, key: local, peer: other.pin)
        try match.play(.place(26))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let seed = try JSONDecoder().decode(Bytes.self, from: encoder.encode(local))
        let prefix = try XCTUnwrap(Bytes(hex: "3051020101300506032b657004220420"))
        let oldKey = prefix + seed + [0x81, 0x21, 0] + local.pin
        let encoded = String(decoding: try encoder.encode(match), as: UTF8.self)
        let payload = try encoded.replacingOccurrences(
            of: String(decoding: encoder.encode(seed), as: UTF8.self),
            with: String(decoding: encoder.encode(oldKey), as: UTF8.self))
        XCTAssertNotEqual(payload, encoded)
        let checksum = Bytes(payload.utf8).sha256.map(String.init).joined(separator: ",")
        let raw = Data("{\"format\":1,\"data\":\(payload),\"checksum\":[\(checksum)]}".utf8)
        try raw.write(to: store.url(setup.id))
        #if os(macOS)
            let destination = try temporaryStore()
            defer { try? FileManager.default.removeItem(at: destination.directory) }
            XCTAssertEqual(try destination.importGames(from: store.directory).imported, 1)
            XCTAssertEqual(try Data(contentsOf: destination.url(setup.id)), raw)
            XCTAssertEqual(try destination.load(setup.id), match)
        #endif
        var restored = try store.load(setup.id)
        XCTAssertTrue(restored.pending)
        XCTAssertEqual(try restored.history(), try match.history())
        let signature = try XCTUnwrap(restored.key?.sign(restored.stamp.digest))
        try SigningKey.verify(signature, for: match.stamp.digest, pin: local.pin)
        try store.update(&restored) { try $0.acknowledge(match.stamp) }
        XCTAssertFalse(try store.load(setup.id).pending)
        var bad = oldKey
        bad[82] ^= 1
        XCTAssertThrowsError(try JSONDecoder().decode(SigningKey.self, from: encoder.encode(bad)))
    }

    func testCorruptIncompatibleAndForgedSavesArePreserved() throws {
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var match = try Match(.medium)
        try match.play(.place(26))
        try store.create(match)
        let path = store.url(match.setup.id)
        let good = try Data(contentsOf: path)
        let json = String(decoding: good, as: UTF8.self)

        // A valid checksum cannot make an illegal replay or a forged final board legal.
        func rehashed(_ from: String, _ to: String) throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let original = String(decoding: try encoder.encode(match), as: UTF8.self)
            let edited = original.replacingOccurrences(of: from, with: to)
            XCTAssertNotEqual(original, edited)
            let checksum = Bytes(edited.utf8).sha256.map(String.init).joined(separator: ",")
            return Data("{\"checksum\":[\(checksum)],\"data\":\(edited),\"format\":2}".utf8)
        }
        for damaged in [
            Data("broken".utf8), Data(repeating: 0, count: 65537),
            Data(json.replacingOccurrences(of: "\"format\":2", with: "\"format\":5").utf8),
            Data(json.replacingOccurrences(of: "medium", with: "hard").utf8),
            try rehashed("\"place\":26", "\"place\":1"),
            try rehashed("\"turn\":\"white\"", "\"turn\":\"black\""),
        ] {
            try damaged.write(to: path)
            XCTAssertThrowsError(try store.load(match.setup.id))
            XCTAssertEqual(try store.list().damaged, 1)
            XCTAssertThrowsError(try store.create(match))
            let before = match
            XCTAssertThrowsError(try store.update(&match) { try $0.play(.place(20)) })
            XCTAssertEqual(match, before)
            XCTAssertEqual(try Data(contentsOf: path), damaged)
        }
    }

    func testEveryMoveRoundTripsIncludingPasses() throws {
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var match = try Match(.easy)
        try store.create(match)
        while !match.board.finished {
            let action = match.board.mustPass ? Action.pass : .place(match.board.legal.trailingZeroBitCount)
            try store.update(&match) { try $0.play(action) }
            XCTAssertEqual(try store.load(match.setup.id), match)
        }
        XCTAssertTrue(match.log.contains { $0.action == .pass })
        XCTAssertEqual(try store.list().games.first?.finished, true)
    }
}
