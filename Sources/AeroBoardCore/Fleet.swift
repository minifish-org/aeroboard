import Foundation

/// Six files A…F, six rows, A1 = 0 and F6 = 35. A bow has a non-negative
/// offset along a row or column. Each ship length identifies one vessel.
struct FleetLayout: Codable, Equatable, Sendable {
    static let size = 6
    static let squares = 0..<36
    static let lengths = [4, 3, 2]

    static func name(_ length: Int) -> String {
        switch length {
        case 4: String(localized: "Flagship")
        case 3: String(localized: "Cutter")
        default: String(localized: "Scout")
        }
    }

    static func coordinate(_ i: Int) -> String {
        String(UnicodeScalar(65 + i % size)!) + String(1 + i / size)
    }

    struct Ship: Codable, Equatable, Sendable {
        let start: Int
        let vertical: Bool
        let length: Int

        var cells: [Int] {
            guard squares.contains(start), lengths.contains(length),
                (vertical ? start / size : start % size) + length <= size
            else { return [] }
            return (0..<length).map { start + $0 * (vertical ? size : 1) }
        }
    }

    let ships: [Ship]

    init?(_ ships: [Ship]) {
        guard ships.map(\.length) == Self.lengths,
            Set(ships.flatMap(\.cells)).count == 9
        else { return nil }
        self.ships = ships
    }

    init(from decoder: Decoder) throws {
        let ships = try decoder.singleValueContainer().decode([Ship].self)
        guard let layout = Self(ships) else { throw GameError.invalid }
        self = layout
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(ships)
    }

    static func shuffled() -> Self {
        var ships = [Ship]()
        for length in lengths {
            let taken = Set(ships.flatMap(\.cells))
            let candidates = squares.flatMap { start in
                [false, true].map { Ship(start: start, vertical: $0, length: length) }
            }.filter { !$0.cells.isEmpty && taken.isDisjoint(with: $0.cells) }
            // The first two ships occupy at most seven cells. A legal pair always remains.
            ships.append(candidates.randomElement()!)
        }
        return Self(ships)!
    }

    func placing(_ index: Int, at square: Int, vertical: Bool) -> Self? {
        guard ships.indices.contains(index), Self.squares.contains(square) else { return nil }
        var next = ships
        let length = next[index].length
        let x = min(square % Self.size, Self.size - (vertical ? 1 : length))
        let y = min(square / Self.size, Self.size - (vertical ? length : 1))
        next[index] = Ship(start: y * Self.size + x, vertical: vertical, length: length)
        return Self(next)
    }

    func rotated(_ index: Int) -> Self? {
        guard ships.indices.contains(index) else { return nil }
        let ship = ships[index]
        for pivot in ship.cells {
            for offset in 0..<ship.length {
                let start = pivot - offset * (ship.vertical ? 1 : Self.size)
                if let next = placing(index, at: start, vertical: !ship.vertical),
                    next.ships[index].cells.contains(pivot)
                {
                    return next
                }
            }
        }
        return nil
    }

    func ship(at square: Int) -> Int? {
        ships.firstIndex { $0.cells.contains(square) }
    }

    func reading(at square: Int) -> Reading {
        if let index = ship(at: square) { return .hit(ships[index].length) }
        let near = ships.flatMap(\.cells).contains { cell in
            abs(cell % Self.size - square % Self.size) + abs(cell / Self.size - square / Self.size) == 1
        }
        return near ? .ripple : .water
    }

    enum Reading: Equatable, Codable, Sendable {
        case water, ripple
        case hit(Int)

        var code: UInt8 {
            switch self {
            case .water: 0
            case .ripple: 1
            case .hit(let length): UInt8(length)
            }
        }
    }
}

/// Water and ripples are fixed at deployment. A hit opens that square's
/// vessel class only. The remaining squares stay sealed until the last hit.
struct FleetSecret: Equatable, Codable, Sendable {
    var layout: FleetLayout
    let seed: Data

    init(layout: FleetLayout = .shuffled()) {
        self.layout = layout
        seed = Data(Bytes.randomID() + Bytes.randomID())
    }

    func opening(at index: Int) -> Data {
        let salt = (Bytes("AeroBoard/Fleet/Salt/1".utf8) + seed + [UInt8(index)]).sha256
        return Data([layout.reading(at: index).code] + salt.prefix(16))
    }

    static func hash(_ opening: Data, id: Bytes, owner: Side, square: Int) -> Data {
        var bytes = Bytes("AeroBoard/Fleet/Cell/1".utf8)
        bytes += id + [UInt8(owner.index), UInt8(square)]
        bytes += opening
        return Data(bytes.sha256)
    }

    func commitment(id: Bytes, owner: Side) -> Data {
        var cells = Data()
        for i in FleetLayout.squares {
            cells.append(Self.hash(opening(at: i), id: id, owner: owner, square: i))
        }
        return cells
    }
}

struct FleetShot: Equatable, Codable, Sendable {
    let shooter: Side
    let square: Int
    let reading: FleetLayout.Reading
    let sunk: Bool
}

/// Both players derive the same public sea by replaying signed orders.
/// The device receiving a shot supplies the proof automatically, then fires next.
struct FleetSea: Equatable, Codable, Sendable {
    private(set) var seals: [Data] = []
    private(set) var shots: [FleetShot] = []
    private(set) var turn = Side.black
    private(set) var target: Int?
    private(set) var winner: Side?
    private(set) var revealed: [FleetLayout] = []
    var finished: Bool { revealed.count == 2 }
    var ready: Bool { seals.count == 2 }
    var aiming: Bool { ready && target == nil && winner == nil }

    func hits(_ player: Side) -> Int {
        shots.filter { $0.shooter == player && $0.reading.code >= 2 }.count
    }

    func canFire(_ square: Int) -> Bool {
        aiming && FleetLayout.squares.contains(square)
            && !shots.contains { $0.shooter == turn && $0.square == square }
    }

    mutating func apply(_ action: FleetAction, id: Bytes) throws {
        guard !finished else { throw GameError.illegal }
        switch action {
        case .seal(let hashes):
            guard !ready, hashes.count == 36 * 32 else { throw GameError.invalid }
            seals.append(hashes)
            turn = turn.other
        case .fire(let square):
            guard canFire(square) else { throw GameError.illegal }
            target = square
            turn = turn.other
        case .report(let opening):
            guard let target, opening.count == 17, let code = opening.first, code <= 4,
                seals[turn.index].subdata(in: target * 32..<(target + 1) * 32)
                    == FleetSecret.hash(opening, id: id, owner: turn, square: target)
            else { throw GameError.invalid }
            let shooter = turn.other
            let reading: FleetLayout.Reading = code == 0 ? .water : code == 1 ? .ripple : .hit(Int(code))
            let same = shots.filter { $0.shooter == shooter && $0.reading == reading }
            let sunk = code >= 2 && same.count + 1 == Int(code)
            guard code < 2 || same.count < Int(code) else { throw GameError.invalid }
            let total = hits(shooter) + (code >= 2 ? 1 : 0)
            guard shots.lazy.filter({ $0.shooter == shooter }).count + 1 - total <= 27 else {
                throw GameError.invalid
            }
            shots.append(FleetShot(shooter: shooter, square: target, reading: reading, sunk: sunk))
            self.target = nil
            if total == 9 { winner = shooter }
        case .reveal(let secret):
            guard winner != nil, secret.seed.count == 32,
                secret.commitment(id: id, owner: turn) == seals[turn.index]
            else { throw GameError.invalid }
            // The defeated player opens first. Keep the winner's layout private
            // until the losing fleet has been checked against all 36 commitments.
            revealed.append(secret.layout)
            turn = turn.other
        }
    }
}
