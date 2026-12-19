/// The games share a library but keep their own rules and signed histories.
enum GameKind: String, Sendable {
    case reversi = "Reversi"
    case fleet = "Fleet Duel"
    case route = "AeroRoute"
}

/// The purchase covers starting new tables. An invitation admits the guest
/// to that group only. No purchase state goes into a save or a peer message.
enum GameAccess: Sendable {
    case free, full

    func canStart(_ game: GameKind) -> Bool {
        game == .reversi || self == .full
    }
}

enum GameRecord: Equatable, Sendable {
    case reversi(Match)
    case fleet(FleetMatch)
    case route(RouteMatch)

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
        case .route: .route
        }
    }

    var stamp: Stamp {
        switch self {
        case .reversi(let game): game.stamp
        case .fleet(let game): game.stamp
        case .route(let game): game.history.head
        }
    }

    var us: Side? {
        switch self {
        case .reversi(let game): game.us
        case .fleet(let game): game.us
        case .route: nil
        }
    }

    var key: SigningKey? {
        if case .route(let game) = self { return game.key }
        return discs?.key ?? duel?.key
    }
    var peer: Bytes? { discs?.peer ?? duel?.peer }

    var pending: Bool {
        switch self {
        case .reversi(let game): game.pending
        case .fleet(let game): game.pending
        case .route(let game): game.board.finished && !game.agreed
        }
    }

    var finished: Bool {
        switch self {
        case .reversi(let game): game.board.finished
        case .fleet(let game): game.sea.finished
        case .route(let game): game.board.finished
        }
    }

    var summary: SavedGame { SavedGame(self) }

    func follows(_ old: Self) -> Bool {
        guard us == old.us, key == old.key else { return false }
        switch (old, self) {
        case (.route(let a), .route(let b)): return b.follows(a)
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
