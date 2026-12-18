import Foundation

struct Table: Sendable {
    let id, digest: String
    let position: Stamp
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

struct Player: Sendable {
    let label: String
    let token: String?
}

struct Nearby: Sendable {
    enum State: String, Sendable {
        case browsing, contacting, comparing, synchronizing, reconnecting, paused
        case connected, offered, offering
    }
    let state: State
    var name, code: String?
    var peers: [Player]?
    var incoming, confirmed: Bool?
}

struct SavedGame: Identifiable, Sendable {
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

struct Screen: Sendable {
    let table: Table?
    let nearby: Nearby?
    let games: [SavedGame]
    let damaged: Int
    let note: String
}

extension Table {
    init(_ match: Match, playable: Bool) {
        let board = match.board
        let index = match.log.lastIndex {
            if case .place = $0.action { return true }
            return false
        }
        if let index, case .place(let square) = match.log[index].action {
            last = square
            lastSide = index.isMultiple(of: 2) ? .black : .white
        } else {
            last = nil
            lastSide = nil
        }
        passed = match.log.suffix(2).lastIndex { $0.action == .pass }.map { $0.isMultiple(of: 2) ? .black : .white }
        black = board.black
        white = board.white
        position = match.stamp
        id = String(match.setup.id.hex.prefix(4)).uppercased()
        sequence = match.log.count
        digest = String(match.stamp.digest.hex.prefix(6)).uppercased()
        us = match.us
        turn = board.turn
        level = match.level
        pending = match.pending
        finished = board.finished
        legal = playable && !pending && turn == us ? board.legal : 0
    }
}
