import Foundation
import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class RouteRulesTests: XCTestCase {
    func testOneChoicePerSeatAndNoLegacyOrders() throws {
        var board = try RouteBoard(count: 2)
        XCTAssertEqual(board.waiting, 91)
        XCTAssertEqual(board.scores, [.zero, .zero])
        XCTAssertTrue(board.airlines.allSatisfy { $0.home == .hkg && $0.planes == 0 && $0.airports == [.hkg] })
        XCTAssertThrowsError(try RouteBoard(count: 2, rotation: 1))
        let start = board
        for invalid: [RouteAction] in [
            [], [.fly(-1)], [.fly(16)], [.fly(Int.max)], [.fly(0), .pass], [.fly(0), .fly(1)],
            [.open(8)], [.add(8)], [.move(from: 8, to: 9)], [.close(8)], [.buy], [.hub(.hkg)],
        ] {
            XCTAssertThrowsError(try board.settle([[.fly(8)], invalid]))
            XCTAssertEqual(board, start)
        }
        XCTAssertThrowsError(try board.settle([[.pass]]))
        XCTAssertThrowsError(try board.validate([.pass], for: 2))
        XCTAssertEqual(board, start)
    }

    func testAirportPricesBothOneOrNeitherAndNoCompounding() throws {
        var board = try RouteBoard(count: 2)
        let tokyo = RouteLine.all[3]
        XCTAssertEqual(board.offer(tokyo, for: 0).fee, 11)
        try board.settle([[.fly(3)], [.fly(4)]])
        XCTAssertEqual(board.airlines[0].airports, [.hkg, .sha, .tyo])
        XCTAssertEqual(board.airlines[0].airportCost, 11)
        XCTAssertEqual(board.scores.map(\.description), ["−$5", "$1"])
        XCTAssertEqual(board.offer(tokyo, for: 1).fee, 6)
        XCTAssertEqual(board.offer(tokyo, for: 0).fee, 0)
        XCTAssertEqual(board.offer(RouteLine.all[4], for: 0).fee, 0)
        try board.settle([[.pass], [.fly(3)]])
        XCTAssertEqual(board.airlines[0].planes, 1)
        XCTAssertEqual(board.scores.map(\.description), ["−$5", "$1"])
        try board.settle([[.fly(4)], [.pass]])
        XCTAssertEqual(board.airlines[0].planes, 2)
        XCTAssertEqual(board.scores.map(\.description), ["$1", "$1"])
        XCTAssertEqual(board.changes.map(\.signed), ["+$6", "$0"])
    }

    func testFullMarketRequiresBothAirportsAndFirstService() throws {
        var board = try RouteBoard(count: 2)
        let line = RouteLine.all[9]
        try board.settle([[.fly(9)], [.fly(8)]])
        XCTAssertEqual(board.market(line).waiting, 3)
        XCTAssertEqual(board.offer(line, for: 1).fee, 5)
        try board.settle([[.fly(9)], [.fly(7)]])
        XCTAssertEqual(board.market(line).waiting, 0)
        XCTAssertEqual(board.offer(line, for: 0).kind, .alreadyServing)
        XCTAssertEqual(board.offer(line, for: 1).kind, .missingAirports)
        XCTAssertEqual(board.offer(line, for: 1).change, .zero)
        let before = board
        XCTAssertThrowsError(try board.settle([[.fly(9)], [.pass]]))
        XCTAssertThrowsError(try board.settle([[.pass], [.fly(9)]]))
        XCTAssertEqual(board, before)
        try board.settle([[.pass], [.fly(12)]])
        let offer = board.offer(line, for: 1)
        XCTAssertEqual(offer.kind, .compete)
        XCTAssertEqual(offer.change.description, "$4")
        XCTAssertEqual(offer.projected.fares(0).description, "$8")
        let waiting = board.waiting
        try board.settle([[.pass], [.fly(9)]])
        XCTAssertEqual(board.waiting, waiting)
        XCTAssertEqual(board.market(line), offer.projected)
        XCTAssertEqual(board.changes.map(\.signed), ["−$4", "+$4"])
        XCTAssertThrowsError(try board.settle([[.pass], [.fly(9)]]))
        XCTAssertFalse(board.finished)
    }

    func testSimultaneousCollisionAndExactFareShares() throws {
        var board = try RouteBoard(count: 4)
        let line = RouteLine.all[4]
        try board.settle([[.fly(4)], [.pass], [.pass], [.pass]])
        try board.settle([[.fly(4)], [.pass], [.pass], [.pass]])
        XCTAssertEqual(board.market(line).waiting, 1)
        try board.settle(Array(repeating: [.fly(4)], count: 4))
        let market = board.market(line)
        XCTAssertEqual(market.planes, [3, 1, 1, 1])
        XCTAssertEqual(board.scores.map(\.description), ["$2", "−$2.67", "−$2.67", "−$2.67"])
        XCTAssertEqual(board.scores.reduce(.zero, +), RouteMoney(dollars: -6))
        try board.settle([[.pass], [.fly(8)], [.pass], [.pass]])
        XCTAssertEqual(board.market(line), market)
        XCTAssertEqual(board.changes.map(\.units), [0, 180, 0, 0])
        XCTAssertEqual(board.place(2), board.place(3))
        for demand in [3, 4, 6, 7] {
            let route = try XCTUnwrap(RouteLine.all.first { $0.demand == demand })
            for count in 1...((demand - 1) / 3 + 4) {
                let state = RouteMarket(route, planes: Array(repeating: 1, count: count))
                let fares = state.planes.indices.map(state.fares)
                XCTAssertTrue(fares.allSatisfy { $0 == fares[0] })
                XCTAssertEqual(fares.reduce(.zero, +), RouteMoney(dollars: 2 * min(demand, 3 * count)))
            }
        }
    }

    func testEitherNaturalEndingAndRejoiningAfterPass() throws {
        for count in 2...4 {
            let passes: [[RouteAction]] = Array(repeating: [.pass], count: count)
            var early = try RouteBoard(count: count)
            try early.settle(passes)
            XCTAssertEqual(early.end, .allPassed)
            XCTAssertEqual(early.waiting, 91)
            XCTAssertEqual(early.winners, Array(0..<count))
            XCTAssertThrowsError(try early.settle(passes))

            var board = try RouteBoard(count: count)
            var index = 0
            for line in RouteLine.all {
                while board.market(line).waiting > 0 {
                    var plans = passes
                    plans[index % count] = [.fly(line.id)]
                    XCTAssertFalse(board.finished)
                    try board.settle(plans)
                    index += 1
                }
            }
            XCTAssertEqual(board.completed, 35)
            XCTAssertEqual(board.end, .covered)
            XCTAssertEqual(board.waiting, 0)
            XCTAssertEqual(board.airlines.reduce(0) { $0 + $1.planes }, 35)
            XCTAssertEqual(
                board.scores.reduce(.zero, +).units / 60 + board.airlines.reduce(0) { $0 + $1.airportCost }, 182)
            XCTAssertThrowsError(try board.settle(passes))
        }
    }

    func testLastSeatAndLateCompetitionSettleTogetherInEitherSeatOrder() throws {
        for closer in 0...1 {
            var board = try RouteBoard(count: 2)
            let rival = 1 - closer
            func choices(_ flight: RouteAction, _ other: RouteAction = .pass) -> [[RouteAction]] {
                closer == 0 ? [[flight], [other]] : [[other], [flight]]
            }
            // The rival reaches Bangkok via Kuala Lumpur while the closer
            // takes all six Bangkok–Hong Kong passengers.
            try board.settle(choices(.fly(8), .fly(10)))
            for line in RouteLine.all.dropLast() {
                while !board.market(line).full { try board.settle(choices(.fly(line.id))) }
            }
            XCTAssertEqual(board.waiting, 3)
            let last = try XCTUnwrap(RouteLine.all.last)
            let flight = board.offer(last, for: closer)
            let compete = board.offer(RouteLine.all[8], for: rival)
            XCTAssertEqual(compete.kind, .compete)
            try board.settle(choices(.fly(last.id), .fly(8)))
            XCTAssertEqual(board.end, .covered)
            XCTAssertEqual(board.changes[closer], flight.change - RouteMoney(dollars: 4))
            XCTAssertEqual(board.changes[rival], RouteMoney(dollars: 4))
            XCTAssertEqual(board.market(RouteLine.all[8]), compete.projected)
        }
    }

    func testEqualPolicySimulations() throws {
        let samples = ProcessInfo.processInfo.environment["AEROBOARD_ROUTE_SAMPLES"].flatMap(Int.init) ?? 24
        for count in 2...4 {
            var turns = 0
            var victories = Array(repeating: 0.0, count: count)
            var covered = 0
            var cities = 0
            for seed in 1...samples {
                var board = try RouteBoard(count: count)
                var player = RouteSampler(seed: UInt64(seed))
                while !board.finished {
                    let plans = try board.airlines.indices.map { try player.plan(in: board, seat: $0) }
                    try board.settle(plans)
                    guard board.completed <= board.historyLimit else { return XCTFail("Nonterminating game") }
                }
                let fees = board.airlines.reduce(0) { $0 + $1.airportCost }
                XCTAssertEqual(board.scores.reduce(.zero, +), RouteMoney(dollars: 2 * (91 - board.waiting) - fees))
                turns += board.completed
                cities += board.airlines.reduce(0) { $0 + $1.airports.count }
                if board.end == .covered { covered += 1 }
                for i in board.winners { victories[i] += 1 / Double(board.winners.count) }
            }
            print(
                "AeroRoute 2 • \(samples) × \(count) • rounds \(Double(turns) / Double(samples)), "
                    + "covered \(covered), mean airports \(Double(cities) / Double(count * samples)), "
                    + "win shares \(victories.map { $0 / Double(samples) })")
        }
    }
}

/// Test-only players use identical public previews. They consider fare losses
/// for their rivals, vary close decisions and may pass on a break-even choice.
struct RouteSampler {
    var seed: UInt64

    mutating func roll(_ n: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Int(seed >> 32) % n
    }

    mutating func plan(in board: RouteBoard, seat: Int) throws -> [RouteAction] {
        var best = roll(120)
        var choice = RouteAction.pass
        for line in RouteLine.all {
            let offer = board.offer(line, for: seat)
            guard offer.available else { continue }
            var lost = 0
            for other in board.airlines.indices where other != seat {
                lost += (offer.market.fares(other) - offer.projected.fares(other)).units
            }
            let value = offer.change.units + lost / (board.airlines.count - 1) + roll(120)
            if value > best {
                choice = .fly(line.id)
                best = value
            }
        }
        try board.validate([choice], for: seat)
        return [choice]
    }
}
