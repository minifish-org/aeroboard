/// The two games share a session and a library, but keep different rules,
/// signed histories and on-disk formats.
enum GameKind: String, Sendable {
    case reversi = "Reversi"
    case fleet = "Fleet Duel"
}

enum GameRecord: Equatable, Sendable {
    case reversi(Match)
    case fleet(FleetMatch)

    var discs: Match? {
        if case .reversi(let game) = self { return game }
        return nil
    }

    var duel: FleetMatch? {
        if case .fleet(let game) = self { return game }
        return nil
    }

    var kind: GameKind {
        switch self {
        case .reversi: .reversi
        case .fleet: .fleet
        }
    }

    var stamp: Stamp {
        switch self {
        case .reversi(let game): game.stamp
        case .fleet(let game): game.stamp
        }
    }

    var us: Side {
        switch self {
        case .reversi(let game): game.us
        case .fleet(let game): game.us
        }
    }

    var key: SigningKey? { discs?.key ?? duel?.key }
    var peer: Bytes? { discs?.peer ?? duel?.peer }

    var pending: Bool {
        switch self {
        case .reversi(let game): game.pending
        case .fleet(let game): game.pending
        }
    }

    var finished: Bool {
        switch self {
        case .reversi(let game): game.board.finished
        case .fleet(let game): game.sea.finished
        }
    }

    var summary: SavedGame {
        switch self {
        case .reversi(let game):
            SavedGame(
                id: stamp.id.hex, us: us, level: game.level, branch: game.source != nil,
                finished: finished, firstScore: game.board.score(.black), secondScore: game.board.score(.white),
                sequence: game.log.count, sameDevice: game.sameDevice)
        case .fleet(let game):
            SavedGame(
                id: stamp.id.hex, us: us, level: nil, branch: false, finished: finished && !pending,
                firstScore: game.sea.hits(us), secondScore: game.sea.hits(us.other), sequence: game.sea.shots.count,
                kind: .fleet)
        }
    }

    func follows(_ old: Self) -> Bool {
        guard us == old.us, key == old.key else { return false }
        switch (old, self) {
        case (.reversi(let a), .reversi(let b)):
            return a.setup == b.setup && a.sameDevice == b.sameDevice && a.level == b.level && a.source == b.source
                && b.log.starts(with: a.log) && b.confirmed >= a.confirmed
        case (.fleet(let a), .fleet(let b)):
            return a.setup == b.setup && b.log.starts(with: a.log) && b.confirmed >= a.confirmed
                && (!a.locked || (b.locked && b.layout == a.layout))
        default: return false
        }
    }
}
