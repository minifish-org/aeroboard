import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

func temporaryStore() throws -> Store {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return Store(directory: directory)
}

final class StoreTests: XCTestCase {
    #if os(macOS)
        func testExistingLibraryReadOnly() throws {
            guard let path = ProcessInfo.processInfo.environment["AEROBOARD_VERIFY_LIBRARY"] else {
                throw XCTSkip("Set AEROBOARD_VERIFY_LIBRARY to an existing library for read-only validation.")
            }
            let store = Store(directory: URL(filePath: path))
            let library = try store.list()
            XCTAssertFalse(library.games.isEmpty)
            XCTAssertEqual(library.damaged, 0)
            for item in library.games {
                let record = try store.loadRecord(XCTUnwrap(Bytes(hex: item.id)))
                XCTAssertEqual(record.kind, item.kind)
                XCTAssertEqual(record.summary.sequence, item.sequence)
            }
            print(
                "Verified \(library.games.count) existing matches, \(library.games.filter { $0.level == nil }.count) signed."
            )
        }
    #endif

    func testCanonicalDigests() throws {
        var match = try Match(.medium, id: Array(0..<16))
        XCTAssertEqual(match.stamp.digest.hex, "3dff9236ac90f26a7c36c4d6595ded08b18752babbb1465002525c061d3760ac")
        try match.play(.place(26))
        XCTAssertEqual(match.stamp.digest.hex, "182b39ac9271842085fa4bf2720008667a8e1bed6d6c3b8dd075b9259f08a1f3")
        try match.play(.place(20))
        XCTAssertEqual(match.stamp.digest.hex, "f4f82811a2430fb75284ab55b047094e40793a60b230698519130ae61e2a87d6")
    }

    func testRoundTripAndStaleWriter() throws {
        let store = try temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        var match = try Match(.hard)
        let id = match.setup.id
        try store.create(match)
        XCTAssertThrowsError(try store.create(match))
        var stale = try store.load(id)
        try store.update(&match) { try $0.play(.place(26)) }
        XCTAssertEqual(try store.load(id), match)
        XCTAssertThrowsError(try store.update(&stale) { try $0.play(.place(19)) })
        XCTAssertTrue(stale.log.isEmpty)
        XCTAssertEqual(try store.load(id), match)
        XCTAssertEqual(try store.list().games.first?.sequence, 1)
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: store.url(id).path)[.posixPermissions] as? Int, 0o600)
    }
}
