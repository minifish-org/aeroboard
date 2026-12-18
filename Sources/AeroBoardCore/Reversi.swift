enum Side: String, Codable, Sendable {
    case black, white
    var name: String { self == .black ? "Black" : "White" }
    var other: Self { self == .black ? .white : .black }
    var index: Int { self == .black ? 0 : 1 }
}

enum Action: Equatable, Codable, Sendable {
    case place(Int)
    case pass

    private enum Keys: CodingKey { case place }

    init(from decoder: Decoder) throws {
        if (try? decoder.singleValueContainer().decode(String.self)) == "pass" {
            self = .pass
        } else {
            self = .place(try decoder.container(keyedBy: Keys.self).decode(Int.self, forKey: .place))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .place(let square):
            var container = encoder.container(keyedBy: Keys.self)
            try container.encode(square, forKey: .place)
        case .pass:
            var container = encoder.singleValueContainer()
            try container.encode("pass")
        }
    }
}

func coordinate(_ index: Int) -> String {
    String(UnicodeScalar(65 + index % 8)!) + String(1 + index / 8)
}

struct Squares: Sequence, IteratorProtocol {
    private var bits: UInt64
    init(_ bits: UInt64) { self.bits = bits }
    mutating func next() -> Int? {
        guard bits != 0 else { return nil }
        defer { bits &= bits - 1 }
        return bits.trailingZeroBitCount
    }
}

/// A1 is bit 0, H1 is bit 7 and H8 is bit 63. Rows increase down the board.
struct Board: Codable, Equatable, Sendable {
    let black, white: UInt64
    let turn: Side

    static let initial = Board(black: 1 << 35 | 1 << 28, white: 1 << 27 | 1 << 36, turn: .black)!

    init?(black: UInt64, white: UInt64, turn: Side) {
        guard black & white == 0 else { return nil }
        self.black = black
        self.white = white
        self.turn = turn
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        black = try values.decode(UInt64.self, forKey: .black)
        white = try values.decode(UInt64.self, forKey: .white)
        turn = try values.decode(Side.self, forKey: .turn)
        guard black & white == 0 else {
            throw DecodingError.dataCorruptedError(forKey: .white, in: values, debugDescription: "Overlapping discs")
        }
    }
    private static let directions = [-9, -8, -7, -1, 1, 7, 8, 9]

    func discs(_ side: Side) -> UInt64 { side == .black ? black : white }
    func score(_ side: Side) -> Int { discs(side).nonzeroBitCount }
    var legal: UInt64 { legal(for: turn) }
    var mustPass: Bool { legal == 0 && legal(for: turn.other) != 0 }
    var finished: Bool { legal == 0 && legal(for: turn.other) == 0 }

    private func shift(_ bits: UInt64, _ direction: Int) -> UInt64 {
        // Swift shifts right for a negative left shift count.
        switch direction {
        case -9, -1, 7: (bits & 0xfefe_fefe_fefe_fefe) << direction
        case -7, 1, 9: (bits & 0x7f7f_7f7f_7f7f_7f7f) << direction
        default: bits << direction
        }
    }

    func legal(for side: Side) -> UInt64 {
        let own = discs(side)
        let enemy = discs(side.other)
        var targets: UInt64 = 0
        for direction in Self.directions {
            var run = shift(own, direction) & enemy
            while run != 0 {
                let next = shift(run, direction)
                targets |= next
                run = next & enemy
            }
        }
        return targets & ~(own | enemy)
    }

    func applying(_ action: Action) -> Self? {
        switch action {
        case .pass:
            guard mustPass else { return nil }
            return Self(black: black, white: white, turn: turn.other)
        case .place(let square):
            guard (0..<64).contains(square) else { return nil }
            let stone = UInt64(1) << square
            guard stone & (black | white) == 0 else { return nil }
            let own = discs(turn)
            let enemy = discs(turn.other)
            var captured: UInt64 = 0
            for direction in Self.directions {
                var next = shift(stone, direction)
                var run: UInt64 = 0
                while next & enemy != 0 {
                    run |= next
                    next = shift(next, direction)
                }
                if next & own != 0 { captured |= run }
            }
            guard captured != 0 else { return nil }
            let mine = own | captured | stone
            let theirs = enemy & ~captured
            return turn == .black
                ? Self(black: mine, white: theirs, turn: .white)
                : Self(black: theirs, white: mine, turn: .black)
        }
    }
}
