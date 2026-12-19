import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

/// Test-only client of the exact command and screen interface used by SwiftUI.
final class Client {
    private final class Inbox: @unchecked Sendable {
        let condition = NSCondition()
        var current: Screen?
        var offered = Set<String>()
        var offeredToGroup = Set<String>()
        func accept(_ screen: Screen) {
            condition.lock()
            current = screen
            // Record even a one-frame invitation that a waiter might miss.
            let lobby = screen.nearby
            for peer in lobby?.peers ?? [] { offered.insert(peer.label) }
            if screen.route?.canStart == true {
                offeredToGroup.formUnion(lobby?.peers?.compactMap(\.token) ?? [])
            }
            condition.broadcast()
            condition.unlock()
        }
    }

    private let inbox = Inbox()
    private let engine: Engine
    let store: Store

    init(using existing: Store? = nil, access: GameAccess = .free) throws {
        store = try existing ?? temporaryStore()
        engine = Engine(store: store, access: access) { [inbox] in inbox.accept($0) }
    }

    func updateAccess(_ value: GameAccess) { engine.updateAccess(value) }

    func send(_ command: Command) { engine.send(command) }

    var offeredNames: Set<String> {
        inbox.condition.lock()
        defer { inbox.condition.unlock() }
        return inbox.offered
    }

    var groupInvitations: Set<String> {
        inbox.condition.lock()
        defer { inbox.condition.unlock() }
        return inbox.offeredToGroup
    }

    func close(keepFiles: Bool = false) {
        send(.stop)
        if !keepFiles { try? FileManager.default.removeItem(at: store.directory) }
    }

    func stayConnected(for duration: TimeInterval) throws {
        let deadline = Date().addingTimeInterval(duration)
        inbox.condition.lock()
        defer { inbox.condition.unlock() }
        while inbox.current?.nearby?.state == .connected {
            if !inbox.condition.wait(until: deadline) { return }
        }
        throw GameError.unavailable
    }

    @discardableResult
    func wait(
        _ reason: String, timeout: TimeInterval = 12, file: StaticString = #filePath, line: UInt = #line,
        _ predicate: (Screen) -> Bool
    ) throws -> Screen {
        let deadline = Date().addingTimeInterval(timeout)
        inbox.condition.lock()
        defer { inbox.condition.unlock() }
        while true {
            if let screen = inbox.current, predicate(screen) { return screen }
            guard inbox.condition.wait(until: deadline) else {
                let last = inbox.current
                let progress =
                    last?.table?.sequence ?? last?.fleet?.position.seq ?? last?.route?.table?.position.seq ?? -1
                let status = last?.nearby
                let detail =
                    last?.route.map {
                        " P\($0.seat + 1)/\($0.count), \($0.note), waiting \($0.waiting), locks \($0.table?.locked ?? [])"
                    } ?? ""
                let description =
                    "\(reason), last state \(status?.state.rawValue ?? "offline") "
                    + "at move \(progress), \(last?.note ?? "")\(detail)"
                XCTFail(description, file: file, line: line)
                throw GameError.timeout
            }
        }
    }

    func table(_ sequence: Int, playable: Bool = false) throws -> Table {
        try XCTUnwrap(
            wait("move \(sequence)") {
                guard let board = $0.table else { return false }
                return board.sequence >= sequence && (!playable || board.legal != 0)
            }.table)
    }

    func lobby(_ state: Nearby.State, timeout: TimeInterval = 12) throws -> Nearby {
        try XCTUnwrap(wait(state.rawValue, timeout: timeout) { $0.nearby?.state == state }.nearby)
    }

    func invitation(_ game: GameKind, incoming: Bool, timeout: TimeInterval = 16) throws -> Nearby {
        let screen = try wait("Compare \(game.rawValue) invitation", timeout: timeout) {
            $0.kind == game && $0.nearby?.state == .comparing && $0.nearby?.incoming == incoming
        }
        return try XCTUnwrap(screen.nearby)
    }

    func find(_ name: String) throws -> String {
        let screen = try wait("Bonjour discovery") { $0.nearby?.peers?.contains { $0.label == name } == true }
        return try XCTUnwrap(screen.nearby?.peers?.first { $0.label == name }?.token)
    }

    func duel(_ reason: String, timeout: TimeInterval = 15, _ predicate: (FleetTable) -> Bool) throws -> FleetTable {
        try XCTUnwrap(
            wait(reason, timeout: timeout) { screen in
                guard let table = screen.fleet else { return false }
                return predicate(table)
            }.fleet)
    }

    func invite(_ other: Client, simultaneous: Bool = false, game: GameKind = .reversi) throws {
        let command: Command = .nearby(game)
        send(command)
        other.send(command)
        let me = try XCTUnwrap(lobby(.browsing).name)
        let them = try XCTUnwrap(other.lobby(.browsing).name)
        let one = try find(them)
        let two = try other.find(me)
        send(.invite(game, one))
        if simultaneous { other.send(.invite(game, two)) }
        let incoming = simultaneous && two > one
        let code = try XCTUnwrap(wait("verify first") { $0.nearby?.incoming == incoming }.nearby?.code)
        let theirCode = try XCTUnwrap(other.wait("verify second") { $0.nearby?.incoming == !incoming }.nearby?.code)
        guard code == theirCode else { throw GameError.identity }
        send(.confirm(code))
        other.send(.confirm(theirCode))
        _ = try lobby(.connected)
        _ = try other.lobby(.connected)
    }
}
