import XCTest

#if SWIFT_PACKAGE
    @testable import AeroBoardCore
#endif

final class ClassicRouteTests: XCTestCase {
    func testMapAndTwoActionBudget() throws {
        XCTAssertEqual(RouteCity.allCases.count, 12)
        XCTAssertEqual(Set(RouteLine.all.map(\.label)).count, 16)
        XCTAssertThrowsError(try RouteBoard(count: 1, rules: 1))
        XCTAssertThrowsError(try RouteBoard(count: 5, rules: 1))
        XCTAssertThrowsError(try RouteBoard(count: 3, rotation: 3, rules: 1))
        var board = try RouteBoard(count: 4, rules: 1)
        let start = board
        let blue = board.airlines[0]
        XCTAssertEqual(blue.home, .sin)
        XCTAssertEqual(blue.routes, 0)
        XCTAssertEqual(blue.idle, 3)
        XCTAssertEqual(blue.cash, 20)
        for plan: [RouteAction] in [
            [.open(-1)], [.open(16)], [.open(2)], [.open(9), .open(9)], [.add(9)],
            [.open(9), .move(from: 9, to: 11)], [.open(9), .hub(.bkk)], [.hub(.mnl)],
            [.buy, .buy, .buy], [.close(Int.max)], [.move(from: Int.min, to: nil)],
        ] {
            XCTAssertThrowsError(try board.settle([plan, [], [], []]))
            XCTAssertEqual(board, start)
        }
        XCTAssertThrowsError(try board.settle([[], [], []]))
        try board.settle([[.open(9), .open(10)], [.open(2), .add(2)], [], [.buy, .buy]])
        XCTAssertEqual(board.airlines.map(\.idle), [1, 1, 3, 5])
        XCTAssertEqual(board.airlines.map(\.cash), [23, 23, 20, 10])
        XCTAssertEqual(board.airlines[0].assets, 23 + 9 + 2 + 2)
        XCTAssertEqual(board.reports.map(\.net), [8, 8, 0, 0])
    }

    func testSingaporeToBangkokEstimateSeparatesPurchasesAndProfit() throws {
        var board = try RouteBoard(count: 2, rules: 1)
        let start = board
        let opening = try board.airlines[0].planning([.open(9)])
        XCTAssertEqual(opening.cash, 17)
        let first = board.forecast(for: 0, flying: opening).lines[9]
        XCTAssertEqual(first, RouteEarnings(planes: 1, direct: 3, connections: 0))
        XCTAssertEqual([first.seats, first.revenue, first.cost, first.profit], [3, 6, 2, 4])
        let purchase = try opening.planning([.buy])
        XCTAssertEqual(purchase.cash, 12)
        XCTAssertEqual(board.forecast(for: 0, flying: purchase).lines[9], first)
        let two = try opening.planning([.add(9)])
        let full = board.forecast(for: 0, flying: two).lines[9]
        XCTAssertEqual([full.seats, full.tickets, full.revenue, full.cost, full.profit], [6, 6, 12, 4, 8])
        XCTAssertEqual(board, start)
        try board.settle([[.open(9), .add(9)], []])
        XCTAssertEqual(board.airlines[0].cash, 25)
        let tooMany = try board.airlines[0].planning([.add(9)])
        let extra = board.forecast(for: 0, flying: tooMany).lines[9]
        XCTAssertEqual([extra.seats, extra.tickets, extra.revenue, extra.cost, extra.profit], [9, 6, 12, 6, 6])
        try board.settle([[.add(9)], []])
        XCTAssertEqual(board.reports[0].lines[9], extra)
    }

    func testForecastUsesPublicRivalsAndRealConnectingSeats() throws {
        var board = try RouteBoard(count: 2, rules: 1)
        try board.settle([[.open(9), .add(9)], [.open(2), .open(4)]])
        try board.settle([[.buy], [.buy]])
        let plan: [RouteAction] = [.open(11), .add(11)]
        let draft = try board.airlines[0].planning(plan)
        let before = board.forecast(for: 0, flying: draft)
        XCTAssertEqual(before.lines[9].direct, 6)
        XCTAssertEqual(before.transfers, 0)
        try board.settle([plan, [.open(8), .open(9)]])
        let after = board.forecast(for: 0, flying: board.airlines[0])
        XCTAssertEqual(after.lines[9], RouteEarnings(planes: 2, direct: 4, connections: 1))
        XCTAssertEqual(after.lines[11].connections, 1)
        XCTAssertEqual(after.lines[9].profit, 6)
        XCTAssertEqual(after.transfers, 1)
        try board.settle([[], []])
        XCTAssertEqual(after, board.reports[0])
    }

    func testForecastRotatesSharedDemandAndSeparatesIdleAircraftFromIncome() throws {
        var board = try RouteBoard(count: 3, rules: 1)
        try board.settle([[], [.open(2), .open(4)], [.open(4), .add(4)]])
        try board.settle([[], [.add(4)], []])
        var sales = Set<Int>()
        while !board.finished {
            let current = board.airlines[1]
            let estimate = board.forecast(for: 1, flying: current)
            sales.insert(estimate.lines[4].direct)
            if board.completed == 14 {
                let bought = try current.planning([.buy])
                let withPurchase = board.forecast(for: 1, flying: bought)
                XCTAssertEqual(withPurchase, estimate)
                let score = current.assets + estimate.net
                XCTAssertEqual(bought.assets + withPurchase.net, score - 2)
                try board.settle([[], [.buy], []])
                XCTAssertEqual(board.airlines[1].assets, score - 2)
            } else {
                try board.settle([[], [], []])
            }
            XCTAssertEqual(board.reports[1], estimate)
        }
        XCTAssertEqual(sales, [3, 4])
    }

    func testDeployReassignCloseAndReopen() throws {
        let first = try Airline(home: .sin).planning([.open(9), .add(9)])
        let two = try first.planning([.open(11), .move(from: 9, to: 11)])
        XCTAssertEqual(two.flights[9], 1)
        XCTAssertEqual(two.flights[11], 2)
        XCTAssertNil(two.cost(.move(from: 11, to: 11)))
        XCTAssertNil(two.cost(.move(from: 11, to: Int.max)))
        XCTAssertNil(two.cost(.open(10)))
        let next = try two.planning([.move(from: 11, to: nil), .close(9)])
        XCTAssertEqual(next.idle, 2)
        XCTAssertEqual(next.cost(.open(9)), 2)
        let full = try next.planning([.add(11), .add(11)])
        XCTAssertEqual(full.idle, 0)
        XCTAssertNil(try full.planning([.buy]).cost(.add(11)))
        XCTAssertNil(try full.planning([.hub(.sin)]).cost(.hub(.sin)))
        XCTAssertNil(try full.planning([.buy, .buy]).cost(.hub(.kul)))
    }

    func testDesignSheetMarketsAndRounding() {
        let demand = RouteLine.all[9].demand
        XCTAssertEqual(demand, 6)
        for (planes, profits) in [([2, 0], [8, 0]), ([2, 1], [4, 2]), ([2, 2], [2, 2]), ([3, 3], [0, 0])] {
            let passengers = RouteBoard.passengers(demand: demand, planes: planes, first: 0)
            XCTAssertEqual(zip(passengers, planes).map { 2 * ($0 - $1) }, profits)
        }
        XCTAssertEqual(RouteBoard.passengers(demand: 5, planes: [1, 1, 1], first: 1), [1, 2, 2])
        XCTAssertEqual(RouteBoard.passengers(demand: 5, planes: [3, 1, 0, 2], first: 0), [2, 1, 0, 2])
        for bits in 0..<256 {
            let planes = (0..<4).map { bits >> ($0 * 2) & 3 }
            for demand in 3...10 {
                let pax = RouteBoard.passengers(demand: demand, planes: planes, first: bits % 4)
                XCTAssertEqual(pax.reduce(0, +), min(demand, 3 * planes.reduce(0, +)))
                XCTAssertTrue(zip(pax, planes).allSatisfy { (0...(3 * $1)).contains($0) })
            }
        }
    }

    func testConnectionsConsumeBothLegsAndHubHasPriority() throws {
        let airline = try Airline(home: .sin).planning([.open(9), .open(11)])
        let empty = Array(repeating: 0, count: 16)
        let plain = RouteReport(airline, direct: empty)
        XCTAssertEqual(plain.transfers, 1)
        XCTAssertEqual(plain.net, 0)
        let hub = try airline.planning([.hub(.sin)])
        XCTAssertEqual(hub.assets, airline.assets - 3)
        let report = RouteReport(hub, direct: empty)
        XCTAssertEqual(report.transfers, 3)
        XCTAssertEqual(report.passengers, 3)
        XCTAssertEqual(report.net, 8)
        let bkk = try hub.planning([.open(8)])
        var direct = empty
        direct[9] = 2
        let tight = RouteReport(bkk, direct: direct)
        XCTAssertEqual(tight.transfers, 1)
        XCTAssertEqual(tight.lines[11].connections, 1)
        XCTAssertEqual(tight.lines[8].connections, 0)
        direct[9] = 3
        XCTAssertEqual(RouteReport(bkk, direct: direct).transfers, 0)
    }

    func testRoundLimitAndSharedVictory() throws {
        var board = try RouteBoard(count: 3, rules: 1)
        for _ in 1...15 {
            XCTAssertFalse(board.finished)
            XCTAssertTrue(board.winners.isEmpty)
            try board.settle([[], [], []])
        }
        XCTAssertTrue(board.finished)
        XCTAssertEqual(board.winners, [0, 1, 2])
        XCTAssertThrowsError(try board.settle([[], [], []]))
    }

    func testStartingMarkets() throws {
        let samples = 24
        for count in 2...4 {
            var totals = Array(repeating: 0, count: count)
            var victories = Array(repeating: 0.0, count: count)
            for seed in 0..<samples {
                let rotation = seed % count
                var board = try RouteBoard(count: count, rotation: rotation, rules: 1)
                var player = ClassicRouteSampler(seed: UInt64(seed + 1))
                while !board.finished {
                    let plans = try board.airlines.indices.map { try player.plan(in: board, seat: $0) }
                    try board.settle(plans)
                    for (airline, report) in zip(board.airlines, board.reports) {
                        XCTAssertGreaterThanOrEqual(airline.idle, 0)
                        for i in airline.flights.indices {
                            XCTAssertLessThanOrEqual(report.lines[i].tickets, 3 * airline.flights[i])
                        }
                    }
                }
                for i in board.airlines.indices {
                    totals[(i + rotation) % count] += board.airlines[i].assets
                }
                for i in board.winners { victories[(i + rotation) % count] += 1 / Double(board.winners.count) }
            }
            let means = totals.map { Double($0) / Double(samples) }
            print("Classic AeroRoute \(samples) × \(count) means \(means) wins \(victories)")
            XCTAssertLessThan(try XCTUnwrap(means.max()) / XCTUnwrap(means.min()), 1.15)
        }
    }
}

/// Test-only equal-policy opponents. Favor available demand, occasionally
/// explore a lower-yield connection and use idle planes before buying more.
struct ClassicRouteSampler {
    var seed: UInt64

    mutating func roll(_ n: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        return Int(seed >> 32) % n
    }

    mutating func plan(in board: RouteBoard, seat: Int) throws -> [RouteAction] {
        let current = board.airlines[seat]
        var plans: [RouteAction] = []
        if current.routes >= 2 && roll(10) == 0 {
            let hubs = RouteCity.allCases.filter { current.cost(.hub($0)) != nil }
            if !hubs.isEmpty { return [.hub(hubs[roll(hubs.count)])] }
        }
        for _ in 0..<2 {
            let company = try current.planning(plans)
            if company.idle == 0, company.cost(.buy) != nil {
                plans.append(.buy)
                continue
            }
            var best = Int.min
            var chosen: RouteAction?
            for line in RouteLine.all {
                let i = line.id
                let action: RouteAction = company.flights[i] == 0 ? .open(i) : .add(i)
                guard let cost = company.cost(action) else { continue }
                let planes = board.airlines.reduce(company.flights[i] - current.flights[i]) { $0 + $1.flights[i] }
                let score = min(3, line.demand - 3 * planes) * 4 - cost + roll(8)
                if score > best {
                    chosen = action
                    best = score
                }
            }
            if let chosen { plans.append(chosen) }
        }
        return plans
    }
}
