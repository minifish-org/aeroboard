import Foundation

struct RouteSetup: Equatable, Codable, Sendable {
    var id: Bytes = .randomID()
    var rules: UInt8 = RouteBoard.currentRules
    let count: Int
    var rotation = 0
    var pins: [Bytes] = []

    func validate() throws {
        guard rules == 1 || rules == RouteBoard.currentRules else { throw GameError.version }
        guard id.count == 16, (2...4).contains(count), (0..<count).contains(rotation) else { throw GameError.invalid }
        guard rules == 1 || rotation == 0 else { throw GameError.invalid }
        guard
            pins.isEmpty
                || (pins.count == count && Set(pins).count == count && pins.allSatisfy { $0.count == 32 })
        else { throw GameError.identity }
    }

    var digest: Bytes {
        let header = Bytes("AeroBoard/AeroRoute".utf8) + [rules, UInt8(count), UInt8(rotation)]
        return (header + id + pins.flatMap { $0 }).sha256
    }
}

struct RouteTurn: Equatable, Sendable {
    let position: Stamp
    let seat: Int
}

struct RoutePlan: Equatable, Codable, Sendable {
    let orders: [RouteAction]
    let salt: Data

    /// The setup digest binds the version. Preserve the original tags and
    /// give a pass a distinct tag, never an absent or empty plan.
    var commitment: Data {
        var bytes = Bytes("AeroRoute/plan/1".utf8) + salt
        for action in orders {
            switch action {
            case .open(let i): bytes += [0, UInt8(i)]
            case .buy: bytes.append(1)
            case .add(let i): bytes += [2, UInt8(i)]
            case .move(let i, let j): bytes += [3, UInt8(i), UInt8(j ?? 255)]
            case .close(let i): bytes += [4, UInt8(i)]
            case .hub(let city): bytes += [5, UInt8(city.rawValue)]
            case .fly(let i): bytes += [6, UInt8(i)]
            case .pass: bytes.append(7)
            }
        }
        return Data(bytes.sha256)
    }
}

struct RouteEntry: Equatable, Codable, Sendable {
    let commitment: Data
    let signature: Data?
    var plan: RoutePlan?

    static func challenge(_ position: Stamp, seat: Int, commitment: Data) -> Bytes {
        let context = Bytes("AeroRoute/order/1".utf8) + position.digest
        return context + [UInt8(position.seq), UInt8(seat)] + commitment
    }
}

/// Completed rows are immutable. In the last row each seat can move only
/// from empty to signed commitment to verified opening.
struct RouteHistory: Equatable, Codable, Sendable {
    typealias Row = [RouteEntry?]
    let rows: [Row]
    let head: Stamp

    fileprivate func union(_ other: Self) throws -> [Row] {
        var result = rows
        for (round, row) in other.rows.enumerated() {
            if round == result.count {
                result.append(row)
                continue
            }
            for (seat, remote) in row.enumerated() {
                guard let remote else { continue }
                if let local = result[round][seat] {
                    guard local.commitment == remote.commitment, local.signature == remote.signature,
                        local.plan == nil || remote.plan == nil || local.plan == remote.plan
                    else { throw GameError.divergent }
                    if local.plan != nil { continue }
                }
                result[round][seat] = remote
            }
        }
        return result
    }
}

/// The archive never crosses the network. Secrets survive a quit between
/// committing and revealing. Board state is always rebuilt from the orders.
struct RouteArchive: Equatable, Codable, Sendable {
    let setup: RouteSetup
    let key: SigningKey?
    let secret: RoutePlan?
    let history: RouteHistory
    let agreed: Bool
}

struct RouteMatch: Equatable, Sendable {
    let setup: RouteSetup
    let key: SigningKey?
    let seat: Int?
    private(set) var board: RouteBoard
    private(set) var position: Stamp
    private(set) var history: RouteHistory
    private var secret: RoutePlan?
    private(set) var agreed = false

    var archive: RouteArchive {
        RouteArchive(setup: setup, key: key, secret: secret, history: history, agreed: agreed)
    }

    var row: RouteHistory.Row {
        board.completed < history.rows.count ? history.rows[board.completed] : Array(repeating: nil, count: setup.count)
    }

    /// Keep showing our own plan while Nearby peers decide. A shared screen
    /// has no permanent seat and must never show a previous player's draft.
    var lockedOrders: [RouteAction]? {
        guard let seat else { return nil }
        return secret?.orders ?? row[seat]?.plan?.orders
    }

    var turn: RouteTurn? {
        guard !board.finished, let player = seat ?? row.firstIndex(of: nil), row[player] == nil else { return nil }
        return RouteTurn(position: position, seat: player)
    }

    init(_ setup: RouteSetup, key: SigningKey? = nil) throws {
        try setup.validate()
        if let key {
            guard let index = setup.pins.firstIndex(of: key.pin) else { throw GameError.identity }
            seat = index
        } else {
            guard setup.pins.isEmpty else { throw GameError.identity }
            seat = nil
        }
        self.key = key
        self.setup = setup
        board = try RouteBoard(count: setup.count, rotation: setup.rotation, rules: setup.rules)
        position = Stamp(id: setup.id, seq: 0, digest: setup.digest)
        history = RouteHistory(rows: [], head: position)
    }

    init(restoring archive: RouteArchive) throws {
        try self.init(archive.setup, key: archive.key)
        try replay(archive.history.rows)
        guard history.head == archive.history.head, !archive.agreed || board.finished,
            key != nil || archive.agreed == board.finished
        else { throw GameError.damaged }
        agreed = archive.agreed
        secret = archive.secret
        if let seat, let entry = row[seat], entry.plan == nil {
            guard let secret, row.contains(nil) else { throw GameError.damaged }
            try check(secret, in: entry, seat: seat)
        } else if secret != nil {
            throw GameError.damaged
        }
        if key == nil, let firstEmpty = row.firstIndex(of: nil),
            row[firstEmpty...].contains(where: { $0 != nil })
        {
            throw GameError.damaged
        }
    }

    func follows(_ old: Self) -> Bool {
        setup == old.setup && key == old.key && (agreed || !old.agreed)
            && (try? history.union(old.history)) == history.rows
    }

    mutating func submit(_ orders: [RouteAction], for turn: RouteTurn) throws {
        guard self.turn == turn else { throw GameError.illegal }
        try board.validate(orders, for: turn.seat)
        let plan = RoutePlan(orders: orders, salt: key == nil ? Data() : Data(Bytes.randomID()))
        let commitment = plan.commitment
        let signature = try key?.rawSignature(
            for: RouteEntry.challenge(position, seat: turn.seat, commitment: commitment))
        var next = self
        var rows = history.rows
        if rows.count == board.completed { rows.append(row) }
        rows[board.completed][turn.seat] = RouteEntry(
            commitment: commitment, signature: signature, plan: key == nil ? plan : nil)
        if key != nil { next.secret = plan }
        try next.install(rows)
        self = next
    }

    mutating func merge(_ remote: RouteHistory) throws {
        guard key != nil, remote.head.id == setup.id else { throw GameError.invalid }
        if remote == history { return }
        var peer = self
        try peer.replay(remote.rows)
        guard remote.head == peer.history.head else { throw GameError.divergent }
        let rows = try history.union(remote)
        if rows == history.rows { return }
        var next = self
        try next.install(rows)
        self = next
    }

    mutating func acknowledge(_ stamp: Stamp) throws {
        guard board.finished, history.head == stamp else { throw GameError.invalid }
        agreed = true
    }

    private mutating func install(_ rows: [RouteHistory.Row]) throws {
        var rows = rows
        if let seat, let secret, !rows[board.completed].contains(nil) {
            rows[board.completed][seat]?.plan = secret
            self.secret = nil
        }
        try replay(rows)
        if let seat, let entry = row[seat], entry.plan == nil, secret == nil {
            // A signed commitment alone cannot reconstruct a lost local salt.
            throw GameError.damaged
        }
        if key == nil { agreed = board.finished }
    }

    private func check(_ plan: RoutePlan, in entry: RouteEntry, seat: Int) throws {
        guard plan.salt.count == (key == nil ? 0 : 16) else { throw GameError.invalid }
        try board.validate(plan.orders, for: seat)
        guard plan.commitment == entry.commitment else { throw GameError.invalid }
    }

    /// Bound replay by the map. Verify signatures against the previous
    /// settled digest, even when a peer supplies a complete missing suffix.
    private mutating func replay(_ rows: [RouteHistory.Row]) throws {
        guard rows.count <= board.historyLimit else { throw GameError.invalid }
        // Reuse only a byte-for-byte identical, previously verified settled
        // prefix. Recheck the entire open row, even for a single new receipt.
        if !rows.starts(with: history.rows.prefix(board.completed)) {
            board = try RouteBoard(count: setup.count, rotation: setup.rotation, rules: setup.rules)
            position = Stamp(id: setup.id, seq: 0, digest: setup.digest)
        }
        var digest = position.digest
        var sequence = board.completed * setup.count * 2
        for round in board.completed..<rows.count {
            let entries = rows[round]
            guard !board.finished, entries.count == setup.count, entries.contains(where: { $0 != nil }) else {
                throw GameError.invalid
            }
            let complete = !entries.contains(nil)
            var plans: [[RouteAction]] = []
            var bytes = position.digest
            for (i, entry) in entries.enumerated() {
                guard let entry else {
                    bytes.append(0)
                    continue
                }
                guard entry.commitment.count == 32 else { throw GameError.invalid }
                if key != nil {
                    guard let signature = entry.signature else { throw GameError.identity }
                    let challenge = RouteEntry.challenge(position, seat: i, commitment: entry.commitment)
                    try SigningKey.verifyRaw(signature, for: challenge, pin: setup.pins[i])
                } else {
                    guard entry.signature == nil, entry.plan != nil else { throw GameError.invalid }
                }
                if let plan = entry.plan {
                    guard key == nil || complete else { throw GameError.invalid }
                    try check(plan, in: entry, seat: i)
                    plans.append(plan.orders)
                }
                let progress: UInt8 = entry.plan == nil ? 1 : 2
                sequence += Int(progress)
                bytes.append(progress)
                bytes += entry.commitment
            }
            if plans.count == setup.count {
                try board.settle(plans)
                bytes += board.canonical
                position = Stamp(id: setup.id, seq: board.completed, digest: bytes.sha256)
            } else if round + 1 != rows.count {
                throw GameError.invalid
            }
            digest = bytes.sha256
        }
        history = RouteHistory(rows: rows, head: Stamp(id: setup.id, seq: sequence, digest: digest))
    }
}

extension RouteBoard {
    fileprivate var canonical: Bytes {
        if classic { return airlines.flatMap(\.classicBytes) }
        var bytes = [end?.rawValue ?? 0, UInt8(waiting)]
        for (i, airline) in airlines.enumerated() {
            bytes += airline.flights.map { UInt8($0) }
            for city in RouteCity.allCases { bytes.append(airline.airports.contains(city) ? 1 : 0) }
            bytes += withUnsafeBytes(of: Int32(scores[i].units).bigEndian) { Bytes($0) }
        }
        return bytes
    }
}

extension Airline {
    fileprivate var classicBytes: Bytes {
        var bytes = [UInt8(home.rawValue), UInt8(planes)] + flights.map { UInt8($0) }
        for city in RouteCity.allCases {
            bytes.append(hubs.contains(city) ? 2 : airports.contains(city) ? 1 : 0)
        }
        for amount in [cash] + profit {
            bytes += withUnsafeBytes(of: Int32(amount).bigEndian) { Bytes($0) }
        }
        return bytes
    }
}
