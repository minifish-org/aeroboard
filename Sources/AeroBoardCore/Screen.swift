import Foundation

func localResult(black: Int, white: Int) -> String {
    if black == white { return "Draw" }
    return black > white ? "Black wins" : "White wins"
}

struct Table: Sendable {
    let id, digest: String
    let position: Stamp
    let sequence: Int
    let black, white, legal: UInt64
    let turn, us: Side
    let level: Level?
    let sameDevice: Bool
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
    let kind: GameKind
    let level: Level?
    let finished, isNearby: Bool
    let sequence: Int
    let title, detail, score, scoreLabel: String

    init(_ record: GameRecord) {
        id = record.stamp.id.hex
        kind = record.kind
        level = record.discs?.level
        finished = record.finished && !record.pending
        isNearby = record.key != nil
        switch record {
        case .route(let game):
            let classic = game.board.classic
            title = "AeroRoute\(classic ? " Classic" : "") · \(game.setup.count) players"
            sequence = game.board.completed
            let status = finished ? "Final" : game.board.finished ? "Confirming" : "Round \(sequence + 1)"
            let unit = classic ? "assets" : "score"
            if let seat = game.seat {
                let me = game.board.airlines[seat]
                detail = "\(status) · Nearby · You · P\(seat + 1)" + (classic ? " \(me.home.code)" : "")
                score = game.board.scores[seat].description
                scoreLabel = "Your \(unit) \(score)"
            } else {
                detail = "\(status) · Same device"
                score = (game.board.scores.max() ?? .zero).description
                scoreLabel = "Top \(unit) \(score)"
            }
        case .fleet(let game):
            title = kind.rawValue
            sequence = game.sea.shots.count
            let us = game.sea.hits(game.us)
            let them = game.sea.hits(game.us.other)
            score = "\(us) – \(them)"
            scoreLabel = "Your hits \(us), their hits \(them)"
            if finished {
                detail = (us == 9 ? "Victory" : "Defeat") + " · \(sequence) shots"
            } else {
                detail = sequence == 0 ? "Preparing fleets" : "\(sequence) shots · Your hits first"
            }
        case .reversi(let game):
            let black = game.board.score(.black)
            let white = game.board.score(.white)
            sequence = game.log.count
            score = "\(black) – \(white)"
            scoreLabel = "Black \(black), White \(white)"
            if game.sameDevice {
                title = "Reversi · Same device"
                detail =
                    finished
                    ? localResult(black: black, white: white) : "Move \(sequence) · \(game.board.turn.name) to play"
            } else {
                let opponent = level.map { $0.name + " AI" } ?? "Nearby"
                title = (game.source == nil ? "Reversi · " : "Local copy · ") + opponent
                detail = (finished ? "Final" : "Move \(sequence)") + " · You are " + game.us.name
            }
        }
    }
}

struct Screen: Sendable {
    let table: Table?
    let nearby: Nearby?
    let games: [SavedGame]
    let damaged: Int
    let note: String
    var access: GameAccess = .free
    var kind: GameKind = .reversi
    var fleet: FleetTable?
    var route: RouteScreen?
}

struct FleetTable: Sendable {
    let us: Side
    let position: Stamp
    let sea: FleetSea
    let layout: FleetLayout
    let locked, pending, playable: Bool

    init(_ match: FleetMatch, playable: Bool) {
        us = match.us
        position = match.stamp
        sea = match.sea
        layout = match.layout
        locked = match.locked
        pending = match.pending
        self.playable = playable
    }

    var id: String { String(position.id.hex.prefix(4)).uppercased() }
    var digest: String { String(position.digest.hex.prefix(6)).uppercased() }
    var finished: Bool { sea.finished && !pending }
    var canAim: Bool { playable && !pending && sea.turn == us && sea.aiming }
    var opponent: FleetLayout? {
        guard finished else { return nil }
        return sea.revealed[sea.winner == us ? 0 : 1]
    }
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
        // A computer may already have replied by the next render. On a shared
        // board the very next tap belongs to a human and clears the pass notice.
        let recent = match.log.suffix(match.sameDevice ? 1 : 2)
        passed = recent.lastIndex { $0.action == .pass }.map { $0.isMultiple(of: 2) ? .black : .white }
        black = board.black
        white = board.white
        position = match.stamp
        id = String(match.setup.id.hex.prefix(4)).uppercased()
        sequence = match.log.count
        digest = String(match.stamp.digest.hex.prefix(6)).uppercased()
        us = match.us
        turn = board.turn
        level = match.level
        sameDevice = match.sameDevice
        pending = match.pending
        finished = board.finished
        legal = playable && !pending && match.humanTurn ? board.legal : 0
    }
}
