import Foundation

struct FleetSetup: Codable, Sendable, Equatable {
    var id: Bytes = .randomID()
    var rules: UInt16 = 1
    let players: [Bytes]

    func validate() throws {
        guard rules == 1 else { throw GameError.version }
        guard id.count == 16, players.count == 2, players[0] != players[1],
            players.allSatisfy({ $0.count == 32 })
        else { throw GameError.invalid }
    }
}

enum FleetAction: Equatable, Codable, Sendable {
    case seal(Data)
    case fire(Int)
    case report(Data)
    case reveal(FleetSecret)

    // Only called for a legal order. Each tag has a fixed payload size.
    fileprivate var canonical: Bytes {
        switch self {
        case .seal(let cells): [0] + Bytes(cells)
        case .fire(let square): [1, UInt8(square)]
        case .report(let opening): [2] + Bytes(opening)
        case .reveal(let proof):
            [3] + Bytes(proof.seed) + proof.layout.ships.map { UInt8($0.start + ($0.vertical ? 36 : 0)) }
        }
    }
}

struct FleetEntry: Equatable, Codable, Sendable {
    let action: FleetAction
    let signature: Data
}

struct FleetStep: Equatable, Codable, Sendable {
    let player: Side
    let entry: FleetEntry
    let after: Stamp
}

/// This is the only recovery payload. No private save, signing key or unplayed
/// square crosses the channel. Final reveal orders are part of the public log.
struct FleetHistory: Equatable, Codable, Sendable {
    let setup: FleetSetup
    let log: [FleetEntry]
    let head, confirmed: Stamp
}

private struct FleetPosition: Equatable, Codable, Sendable {
    let setup: FleetSetup
    private(set) var sea = FleetSea()
    private(set) var log: [FleetEntry] = []
    private(set) var digest: Bytes
    var stamp: Stamp { Stamp(id: setup.id, seq: log.count, digest: digest) }

    init(_ setup: FleetSetup) throws {
        try setup.validate()
        self.setup = setup
        var initial = Bytes("AeroBoard/Fleet/1\0".utf8)
        initial += setup.id + [0, 1]
        initial += setup.players.flatMap { $0 }
        digest = initial.sha256
    }

    mutating func append(
        _ action: FleetAction, signing key: SigningKey? = nil,
        verifying signature: Data? = nil
    ) throws -> FleetStep {
        // Two deployments, up to 71 shots and responses, two final disclosures.
        guard log.count < 146 else { throw GameError.invalid }
        let player = sea.turn
        var next = sea
        try next.apply(action, id: setup.id)
        let hash = (digest + [UInt8(log.count + 1), UInt8(player.index)] + action.canonical).sha256
        guard let raw = try signature ?? key?.rawSignature(for: hash) else { throw GameError.identity }
        try SigningKey.verifyRaw(raw, for: hash, pin: setup.players[player.index])
        let entry = FleetEntry(action: action, signature: raw)
        sea = next
        digest = hash
        log.append(entry)
        return FleetStep(player: player, entry: entry, after: stamp)
    }

    func replay(_ count: Int, lastBy expected: Side? = nil) throws -> Self {
        guard (0...log.count).contains(count) else { throw GameError.invalid }
        var rebuilt = try Self(setup)
        for ply in log.prefix(count) {
            if let expected, rebuilt.log.count == count - 1, rebuilt.sea.turn != expected { throw GameError.invalid }
            _ = try rebuilt.append(ply.action, verifying: ply.signature)
        }
        return rebuilt
    }

    func checkpoint(_ seq: Int) throws -> Stamp {
        if seq == log.count { return stamp }
        return try replay(seq).stamp
    }
}

struct FleetMatch: Equatable, Codable, Sendable {
    private var position: FleetPosition
    let us: Side
    let key: SigningKey
    private var secret: FleetSecret
    private(set) var locked = false
    private(set) var confirmed = 0

    var setup: FleetSetup { position.setup }
    var peer: Bytes { setup.players[us.other.index] }
    var stamp: Stamp { position.stamp }
    var log: [FleetEntry] { position.log }
    var sea: FleetSea { position.sea }
    var layout: FleetLayout { secret.layout }
    var pending: Bool { confirmed != log.count }

    init(_ setup: FleetSetup, us: Side, key: SigningKey, peer: Bytes) throws {
        position = try FleetPosition(setup)
        self.us = us
        self.key = key
        secret = FleetSecret()
        guard setup.players[us.index] == key.pin, self.peer == peer else { throw GameError.identity }
    }

    func validate() throws {
        guard confirmed >= 0, !pending || confirmed == log.count - 1, secret.seed.count == 32,
            try position.replay(log.count, lastBy: pending ? us : nil) == position,
            key.pin == setup.players[us.index]
        else { throw GameError.damaged }
        if sea.seals.indices.contains(us.index) {
            guard locked, sea.seals[us.index] == secret.commitment(id: setup.id, owner: us)
            else { throw GameError.damaged }
        }
    }

    mutating func arrange(_ placement: FleetLayout) throws {
        guard !locked, !sea.ready else { throw GameError.illegal }
        secret.layout = placement
    }

    mutating func lock() throws {
        guard !locked, !sea.ready else { throw GameError.illegal }
        locked = true
    }

    /// Both players may lock immediately. The log always orders the first
    /// player's seal first, so simultaneous taps can never fork the history.
    var automatic: FleetAction? {
        guard !pending, locked, sea.turn == us, !sea.finished else { return nil }
        if !sea.ready { return .seal(secret.commitment(id: setup.id, owner: us)) }
        if let target = sea.target { return .report(secret.opening(at: target)) }
        if sea.winner != nil { return .reveal(secret) }
        return nil
    }

    mutating func play(_ action: FleetAction) throws -> FleetStep {
        guard locked, !pending, sea.turn == us else { throw GameError.illegal }
        if case .fire = action {
            guard sea.aiming else { throw GameError.illegal }
        } else if action != automatic {
            throw GameError.illegal
        }
        return try position.append(action, signing: key)
    }

    mutating func receive(_ step: FleetStep) throws -> Stamp {
        let after = step.after
        guard after.id == setup.id, after.seq > 0, step.player == us.other else { throw GameError.invalid }
        if after.seq <= log.count {
            guard log[after.seq - 1] == step.entry,
                try position.replay(after.seq, lastBy: step.player).stamp == after
            else { throw GameError.divergent }
            return after
        }
        guard after.seq == log.count + 1, sea.turn == step.player else { throw GameError.invalid }
        var next = position
        let accepted = try next.append(step.entry.action, verifying: step.entry.signature)
        guard accepted == step else { throw GameError.invalid }
        position = next
        confirmed = log.count
        return after
    }

    mutating func acknowledge(_ stamp: Stamp) throws {
        guard try position.checkpoint(stamp.seq) == stamp else { throw GameError.invalid }
        confirmed = max(confirmed, stamp.seq)
    }

    func history() throws -> FleetHistory {
        try FleetHistory(setup: setup, log: log, head: stamp, confirmed: position.checkpoint(confirmed))
    }

    mutating func reconcile(_ other: FleetHistory) throws -> Stamp {
        guard other.setup == setup, other.log.count <= 146 else { throw GameError.invalid }
        let common = min(log.count, other.log.count)
        guard log.prefix(common) == other.log.prefix(common) else { throw GameError.divergent }
        var remote = try FleetPosition(setup)
        for ply in other.log {
            _ = try remote.append(ply.action, verifying: ply.signature)
        }
        guard remote.stamp == other.head,
            try remote.checkpoint(other.confirmed.seq) == other.confirmed
        else { throw GameError.invalid }
        if other.confirmed != other.head {
            guard other.confirmed.seq == other.head.seq - 1,
                try remote.replay(other.confirmed.seq).sea.turn == us.other
            else { throw GameError.invalid }
        }
        var next = self
        if other.log.count > log.count { next.position = remote }
        next.confirmed = max(confirmed, other.head.seq)
        try next.validate()
        self = next
        return stamp
    }
}
