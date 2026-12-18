enum Level: String, CaseIterable, Codable, Sendable {
    case easy, medium, hard

    var name: String { rawValue.capitalized }
    var budget: (depth: Int, nodes: Int) {
        switch self {
        case .easy: (1, 128)
        case .medium: (3, 4_000)
        case .hard: (6, 40_000)
        }
    }
}

/// Keep the last complete iteration. A fixed budget also makes ties repeatable.
struct Search {
    private let corners: UInt64 = 0x8100_0000_0000_0081
    private let infinity = 100_000
    private(set) var remaining: Int
    private let depth: Int

    init(_ level: Level) { (depth, remaining) = level.budget }

    mutating func choose(on board: Board) -> Action? {
        guard !Task.isCancelled else { return nil }
        let legal = board.legal
        guard legal != 0 else { return board.mustPass ? .pass : nil }
        var answer = Action.place(legal.trailingZeroBitCount)
        deepen: for limit in 1...depth {
            var best = -infinity
            var candidate = answer
            for square in Squares(legal) {
                let action = Action.place(square)
                guard let next = board.applying(action),
                    let value = visit(next, limit - 1, -infinity, -best)
                else { break deepen }
                if -value > best {
                    best = -value
                    candidate = action
                }
            }
            answer = candidate
            if abs(best) >= 10_000 { break }
        }
        return Task.isCancelled ? nil : answer
    }

    private mutating func visit(_ board: Board, _ depth: Int, _ alpha: Int, _ beta: Int) -> Int? {
        guard remaining > 0, !Task.isCancelled else { return nil }
        remaining -= 1
        let us = board.turn
        let them = us.other
        let legal = board.legal
        let difference = board.score(us) - board.score(them)
        if legal == 0 {
            if let next = board.applying(.pass) {
                return visit(next, depth, -beta, -alpha).map { -$0 }
            }
            return difference.signum() * 10_000 + difference
        }
        if depth == 0 {
            let mobility = legal.nonzeroBitCount - board.legal(for: them).nonzeroBitCount
            let control =
                (board.discs(us) & corners).nonzeroBitCount
                - (board.discs(them) & corners).nonzeroBitCount
            return 90 * control + 8 * mobility + difference
        }
        var floor = alpha
        var best = -infinity
        for candidates in [legal & corners, legal & ~corners] {
            for square in Squares(candidates) {
                guard let next = board.applying(.place(square)),
                    let score = visit(next, depth - 1, -beta, -floor)
                else { return nil }
                best = max(best, -score)
                floor = max(floor, best)
                if floor >= beta { return best }
            }
        }
        return best
    }
}
