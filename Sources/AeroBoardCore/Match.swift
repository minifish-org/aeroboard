import Foundation

enum GameError: LocalizedError {
    case illegal, version, identity, invalid, divergent, damaged, conflict, timeout, unavailable

    var errorDescription: String? {
        switch self {
        case .illegal: String(localized: "That action isn’t available on this turn.")
        case .version: String(localized: "Use the same version of AeroBoard on both devices.")
        case .identity: String(localized: "Couldn’t verify this player. Check the other device.")
        case .invalid: String(localized: "The latest move or message couldn’t be verified.")
        case .divergent:
            String(localized: "The two histories disagree. Your save is intact. Check the game ID on both devices.")
        case .damaged: String(localized: "This save is damaged or needs another version of AeroBoard.")
        case .conflict: String(localized: "Another window changed this save. Go Home and reopen it.")
        case .timeout: String(localized: "The other player didn’t respond.")
        case .unavailable: String(localized: "Check Wi-Fi and Local Network permission, then try again.")
        }
    }
}

struct Setup: Equatable, Codable, Sendable {
    var id: Bytes = .randomID()
    var rules: UInt16 = 1
    var initial = Board.initial
    var players: [Bytes]?

    func validate() throws {
        guard rules == 1 else { throw GameError.version }
        guard id.count == 16, initial == .initial else { throw GameError.invalid }
        if let players {
            guard players.count == 2, players.allSatisfy({ $0.count == 32 }), players[0] != players[1]
            else { throw GameError.identity }
        }
    }
}

struct Stamp: Codable, Equatable, Sendable {
    let id: Bytes
    let seq: Int
    let digest: Bytes
}

struct Ply: Codable, Equatable, Sendable {
    let action: Action
    let signature: String?
}

struct Step: Codable, Equatable, Sendable {
    let player: Side
    let play: Ply
    let after: Stamp
}

struct History: Codable, Equatable, Sendable {
    let setup: Setup
    let log: [Ply]
    let head, confirmed: Stamp
}

extension FixedWidthInteger {
    fileprivate var bigEndianBytes: Bytes { withUnsafeBytes(of: bigEndian) { Bytes($0) } }
}

extension Board {
    fileprivate var canonical: Bytes { black.bigEndianBytes + white.bigEndianBytes + [UInt8(turn.index)] }
}

private struct Position: Codable, Equatable, Sendable {
    let setup: Setup
    private(set) var board: Board
    private(set) var log: [Ply] = []
    private(set) var digest: Bytes
    var stamp: Stamp { Stamp(id: setup.id, seq: log.count, digest: digest) }

    init(_ setup: Setup, replay log: [Ply] = []) throws {
        try setup.validate()
        guard log.count <= 120 else { throw GameError.invalid }
        self.setup = setup
        board = setup.initial
        var bytes = Bytes("AeroBoard/Reversi/v1\0".utf8)
        bytes += setup.id
        bytes += setup.rules.bigEndianBytes
        bytes += board.canonical
        bytes += setup.players?.flatMap { $0 } ?? []
        digest = bytes.sha256
        for ply in log { try append(ply) }
    }

    func preview(_ action: Action) throws -> (board: Board, stamp: Stamp) {
        guard log.count < 120, let next = board.applying(action) else { throw GameError.illegal }
        let seq = log.count + 1
        let square: UInt8 =
            switch action {
            case .pass: 255
            case .place(let index): UInt8(index)
            }
        var bytes = digest + UInt16(seq).bigEndianBytes
        bytes += [UInt8(board.turn.index), square]
        bytes += next.canonical
        return (next, Stamp(id: setup.id, seq: seq, digest: bytes.sha256))
    }

    mutating func append(_ ply: Ply, expecting expected: Stamp? = nil) throws {
        let (next, after) = try preview(ply.action)
        guard expected == nil || expected == after else { throw GameError.invalid }
        if let players = setup.players {
            try SigningKey.verify(ply.signature, for: after.digest, pin: players[board.turn.index])
        } else if ply.signature != nil {
            throw GameError.invalid
        }
        log.append(ply)
        board = next
        digest = after.digest
    }

    func checkpoint(_ seq: Int) throws -> Stamp {
        guard (0...log.count).contains(seq) else { throw GameError.invalid }
        if seq == log.count { return stamp }
        return try Self(setup, replay: Array(log.prefix(seq))).stamp
    }
}

/// A log and its local ownership metadata. Only the signed log can cross the network.
struct Match: Codable, Equatable, Sendable {
    private enum Opponent: Equatable, Codable, Sendable {
        case sameDevice
        case computer(level: Level, source: Bytes?)
        case nearby(key: SigningKey, confirmed: Int)
    }

    private var game: Position
    let us: Side
    private var opponent: Opponent
    var setup: Setup { game.setup }
    var log: [Ply] { game.log }
    var board: Board { game.board }
    var stamp: Stamp { game.stamp }
    var sameDevice: Bool { opponent == .sameDevice }
    var humanTurn: Bool { sameDevice || board.turn == us }
    var level: Level? {
        if case .computer(let level, _) = opponent { return level }
        return nil
    }
    var source: Bytes? {
        if case .computer(_, let source) = opponent { return source }
        return nil
    }
    var key: SigningKey? {
        if case .nearby(let key, _) = opponent { return key }
        return nil
    }
    var peer: Bytes? { setup.players?[us.other.index] }
    var confirmed: Int {
        if case .nearby(_, let count) = opponent { return count }
        return log.count
    }
    var pending: Bool { confirmed != log.count }

    // With two local players, us records the seat of Player 1. Both sides
    // use the same board and the same unsigned, replayable action log.
    init(playerOne: Side) throws {
        game = try Position(Setup())
        us = playerOne
        opponent = .sameDevice
    }

    init(_ level: Level, us: Side = .black, id: Bytes = .randomID()) throws {
        game = try Position(Setup(id: id))
        self.us = us
        opponent = .computer(level: level, source: nil)
    }

    init(_ setup: Setup, us: Side, key: SigningKey, peer: Bytes) throws {
        game = try Position(setup)
        self.us = us
        opponent = .nearby(key: key, confirmed: 0)
        guard setup.players?[us.index] == key.pin, self.peer == peer else { throw GameError.identity }
    }

    func validate() throws {
        guard try Position(setup, replay: log) == game else { throw GameError.damaged }
        switch opponent {
        case .sameDevice:
            guard setup.players == nil else { throw GameError.damaged }
        case .computer(_, let source):
            guard setup.players == nil, source != setup.id, source == nil || source?.count == 16
            else { throw GameError.damaged }
        case .nearby(let key, let confirmed):
            guard setup.players?[us.index] == key.pin, confirmed >= 0,
                !pending || (confirmed == log.count - 1 && board.turn != us)
            else { throw GameError.damaged }
        }
    }

    func branch(_ level: Level) throws -> Match {
        guard key != nil else { throw GameError.illegal }
        var copy = try Match(level, us: us)
        copy.opponent = .computer(level: level, source: setup.id)
        for ply in log { try copy.play(ply.action) }
        return copy
    }

    @discardableResult
    mutating func play(_ action: Action) throws -> Step {
        let player = board.turn
        var signature: String?
        if let key {
            guard player == us, !pending else { throw GameError.illegal }
            signature = try key.sign(game.preview(action).stamp.digest)
        }
        let ply = Ply(action: action, signature: signature)
        try game.append(ply)
        return Step(player: player, play: ply, after: stamp)
    }

    mutating func receive(_ step: Step) throws -> Stamp {
        let after = step.after
        guard key != nil, step.player == us.other, after.id == setup.id, after.seq > 0
        else { throw GameError.invalid }
        let index = after.seq - 1
        if index < log.count {
            guard index % 2 == step.player.index, log[index] == step.play,
                try game.checkpoint(after.seq) == after
            else { throw GameError.divergent }
            return after
        }
        guard index == log.count, step.player == board.turn else { throw GameError.invalid }
        try game.append(step.play, expecting: after)
        // A signed reply also confirms the preceding local action if its ACK was lost.
        confirm(after.seq)
        return after
    }

    private mutating func confirm(_ count: Int) {
        if let key { opponent = .nearby(key: key, confirmed: max(count, confirmed)) }
    }

    mutating func acknowledge(_ ack: Stamp) throws {
        guard key != nil, try game.checkpoint(ack.seq) == ack else { throw GameError.invalid }
        confirm(ack.seq)
    }

    func history() throws -> History {
        guard key != nil else { throw GameError.illegal }
        return try History(setup: setup, log: log, head: stamp, confirmed: game.checkpoint(confirmed))
    }

    @discardableResult
    mutating func reconcile(_ other: History) throws -> Stamp {
        guard key != nil, setup == other.setup else { throw GameError.invalid }
        let remote = try Position(setup, replay: other.log)
        guard remote.stamp == other.head,
            try remote.checkpoint(other.confirmed.seq) == other.confirmed,
            other.confirmed == other.head || (other.confirmed.seq == other.head.seq - 1 && remote.board.turn == us)
        else { throw GameError.invalid }
        let common = min(log.count, remote.log.count)
        guard log.prefix(common) == remote.log.prefix(common) else { throw GameError.divergent }
        if remote.log.count > log.count { game = remote }
        confirm(other.head.seq)
        return stamp
    }
}
