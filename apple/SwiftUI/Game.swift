// Values decoded on the Rust worker. Only immutable display data reaches SwiftUI.
import SwiftUI

enum Side: String, Decodable, Sendable {
    case black, white

    var name: String { rawValue.capitalized }
}

enum Level: String, CaseIterable, Decodable, Sendable {
    case easy, medium, hard

    var name: String { rawValue.capitalized }
}

func coordinate(_ index: Int) -> String {
    String(UnicodeScalar(65 + index % 8)!) + String(1 + index / 8)
}

struct Table: Decodable, Sendable {
    let id, digest, position: String
    let sequence: Int
    let black, white, legal: UInt64
    let turn, us: Side
    let level: Level?
    let last: Int?
    let lastSide, passed: Side?
    let finished, pending: Bool

    func score(_ side: Side) -> Int {
        (side == .black ? black : white).nonzeroBitCount
    }

    func disc(at index: Int) -> Side? {
        let mask = UInt64(1) << index
        if black & mask != 0 { return .black }
        if white & mask != 0 { return .white }
        return nil
    }

    func canPlay(_ index: Int) -> Bool {
        legal & (UInt64(1) << index) != 0
    }
}

struct Player: Decodable, Sendable {
    let label: String
    let token: String?
}

struct Nearby: Decodable, Sendable {
    enum State: String, Decodable, Sendable {
        case browsing, contacting, comparing, synchronizing, reconnecting, paused
        case connected, offered, offering
    }
    let state: State
    let name, code: String?
    let peers: [Player]?
    let incoming, confirmed: Bool?
}

struct SavedGame: Identifiable, Decodable, Sendable {
    let id: String
    let us: Side
    let level: Level?
    let branch, finished: Bool
    let black, white, sequence: Int

    var title: String {
        let opponent = level.map { $0.name + " AI" } ?? "Nearby"
        return branch ? "Local copy · " + opponent : opponent
    }
}

struct Screen: Decodable, Sendable {
    let table: Table?
    let nearby: Nearby?
    let games: [SavedGame]
    let damaged: Int
    let note: String
}

// A single main-actor owner calls ab_send. Deinit only enqueues Stop, never
// waiting for a search, the filesystem or an in-flight callback.
private final class Session {
    let handle: OpaquePointer
    init(_ handle: OpaquePointer) { self.handle = handle }
    deinit { ab_stop(handle) }
}

@MainActor @Observable
final class Game {
    enum Page { case main, rules, saves, copy }
    var page = Page.main
    var level = Level.medium
    private(set) var screen = Screen(table: nil, nearby: nil, games: [], damaged: 0, note: "")
    private(set) var failure: String?
    @ObservationIgnored private var session: Session?

    init() {
        let directory = Self.saveDirectory
        let handle = ab_start(directory) { @Sendable [weak self] bytes, count in
            // The Rust slice is borrowed for this callback only. Decoding here
            // keeps work off the main actor and preserves the worker's order.
            let snapshot = try? JSONDecoder().decode(Screen.self, from: Data(bytes: bytes, count: count))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let snapshot else {
                    self.failure = "Couldn’t read the game state. Reopen AeroBoard."
                    return
                }
                self.screen = snapshot
            }
        }
        if let handle {
            session = Session(handle)
        } else {
            failure = "Couldn’t open the game library."
        }
    }

    private static var saveDirectory: String {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["AEROBOARD_SAVES"] {
            return override.hasPrefix("/") ? override : NSHomeDirectory() + "/" + override
        }
        #endif
        return URL.applicationSupportDirectory
            .appending(path: "org.minifish.aeroboard.swiftui/Matches").path
    }

    func send(_ command: String, _ argument: String = "", square: Int = 0) {
        guard let session, ab_send(session.handle, command, argument, UInt8(square)) else {
            failure = "Couldn’t send that action. Reopen AeroBoard."
            return
        }
    }

    func back() {
        if page != .main { page = .main }
        else { send("home") }
    }
}
