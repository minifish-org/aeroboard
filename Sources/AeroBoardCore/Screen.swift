import Foundation

extension Level {
    var name: String {
        switch self {
        case .easy: String(localized: "Easy")
        case .medium: String(localized: "Medium")
        case .hard: String(localized: "Hard")
        }
    }
}

extension Side {
    var name: String { self == .black ? String(localized: "Black") : String(localized: "White") }
}

extension GameKind {
    var title: String {
        switch self {
        case .reversi: String(localized: "Reversi")
        case .fleet: String(localized: "Fleet Duel")
        case .route: String(localized: "AeroRoute")
        }
    }
}

func localResult(black: Int, white: Int) -> String {
    if black == white { return String(localized: "Draw") }
    return black > white ? String(localized: "Black wins") : String(localized: "White wins")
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
    enum Slot: Sendable { case computer, sharedBoard, sharedMap }
    let slot: Slot?
    let finished, isNearby: Bool
    var hidden = false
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
            slot = isNearby ? nil : .sharedMap
            let classic = game.board.classic
            title =
                classic
                ? String(localized: "AeroRoute Classic · \(game.setup.count) players")
                : String(localized: "AeroRoute · \(game.setup.count) players")
            sequence = game.board.completed
            let status =
                finished
                ? String(localized: "Final")
                : game.board.finished ? String(localized: "Confirming") : String(localized: "Round \(sequence + 1)")
            let unit = classic ? String(localized: "assets") : String(localized: "score")
            if let seat = game.seat {
                let me = game.board.airlines[seat]
                detail =
                    String(localized: "\(status) · Nearby · You · P\(seat + 1)") + (classic ? " \(me.home.code)" : "")
                score = game.board.scores[seat].description
                scoreLabel = String(localized: "Your \(unit) \(score)")
            } else {
                detail = String(localized: "\(status) · Same device")
                score = (game.board.scores.max() ?? .zero).description
                scoreLabel = String(localized: "Top \(unit) \(score)")
            }
        case .fleet(let game):
            slot = nil
            title = kind.title
            sequence = game.sea.shots.count
            let us = game.sea.hits(game.us)
            let them = game.sea.hits(game.us.other)
            score = "\(us) – \(them)"
            scoreLabel = String(localized: "Your hits \(us), their hits \(them)")
            if finished {
                detail =
                    (us == 9 ? String(localized: "Victory") : String(localized: "Defeat"))
                    + String(localized: " · \(sequence) shots")
            } else {
                detail =
                    sequence == 0
                    ? String(localized: "Preparing fleets") : String(localized: "\(sequence) shots · Your hits first")
            }
        case .reversi(let game):
            slot = game.sameDevice ? .sharedBoard : level != nil && game.source == nil ? .computer : nil
            let black = game.board.score(.black)
            let white = game.board.score(.white)
            sequence = game.log.count
            score = "\(black) – \(white)"
            scoreLabel = String(localized: "Black \(black), White \(white)")
            if game.sameDevice {
                title = String(localized: "Reversi · Same device")
                detail =
                    finished
                    ? localResult(black: black, white: white)
                    : String(localized: "Move \(sequence) · \(game.board.turn.name) to play")
            } else {
                let opponent = level.map { $0.name + " AI" } ?? String(localized: "Nearby")
                title =
                    (game.source == nil ? String(localized: "Reversi · ") : String(localized: "Local copy · "))
                    + opponent
                let status = finished ? String(localized: "Final") : String(localized: "Move \(sequence)")
                detail = String(localized: "\(status) · You are \(game.us.name)")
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

    /// The store supplies newest first. Take one per local mode, including
    /// its finished games, so abandoned boards never resurface automatically.
    /// Nearby games and AI copies stay distinct. Limit the list before hiding
    /// entries so archiving one never pulls in a fourth, older game.
    var resumeGames: [SavedGame] {
        var seen = Set<SavedGame.Slot>()
        var recent: [SavedGame] = []
        for game in games {
            if let slot = game.slot, !seen.insert(slot).inserted { continue }
            if game.finished { continue }
            recent.append(game)
            if recent.count == 3 { break }
        }
        return recent.filter { !$0.hidden }
    }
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
