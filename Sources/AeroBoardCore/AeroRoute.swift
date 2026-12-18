/// Market and link order are part of AeroRoute rules 1. The 16 links are
/// undirected. Stable indices keep orders small and settlement reproducible.
enum RouteCity: Int, CaseIterable, Codable, Sendable {
    case pek, icn, tyo, sha, tpe, hkg, bkk, mnl, kul, sin, cgk, dps

    private var market: (String, String, Int, Int) {
        switch self {
        case .pek: ("PEK", "Beijing", 9, 5)
        case .icn: ("ICN", "Seoul", 7, 4)
        case .tyo: ("TYO", "Tokyo", 10, 6)
        case .sha: ("SHA", "Shanghai", 8, 5)
        case .tpe: ("TPE", "Taipei", 7, 3)
        case .hkg: ("HKG", "Hong Kong", 8, 5)
        case .bkk: ("BKK", "Bangkok", 7, 3)
        case .mnl: ("MNL", "Manila", 8, 3)
        case .kul: ("KUL", "Kuala Lumpur", 5, 2)
        case .sin: ("SIN", "Singapore", 8, 5)
        case .cgk: ("CGK", "Jakarta", 7, 3)
        case .dps: ("DPS", "Bali", 4, 2)
        }
    }

    var code: String { market.0 }
    var name: String { market.1 }
    var demand: Int { market.2 }
    var fee: Int { market.3 }
}

struct RouteLine: Identifiable, Sendable {
    let id: Int
    let a, b: RouteCity
    var label: String { a.code + "–" + b.code }
    var demand: Int { min(a.demand, b.demand) - 1 }

    static let all: [Self] = {
        let pairs: [(RouteCity, RouteCity)] = [
            (.pek, .icn), (.icn, .tyo), (.pek, .sha), (.sha, .tyo),
            (.sha, .hkg), (.sha, .tpe), (.tpe, .hkg), (.hkg, .mnl),
            (.bkk, .hkg), (.sin, .bkk), (.bkk, .kul), (.sin, .kul),
            (.sin, .mnl), (.mnl, .dps), (.sin, .cgk), (.cgk, .dps),
        ]
        return pairs.enumerated().map { Self(id: $0, a: $1.0, b: $1.1) }
    }()

    static let byCity = RouteCity.allCases.map { city in
        all.filter { $0.a == city || $0.b == city }.map(\.id)
    }
}

enum RouteAction: Codable, Equatable, Sendable {
    case open(Int)
    case buy
    case add(Int)
    case move(from: Int, to: Int?)
    case close(Int)
    case hub(RouteCity)

    var points: Int {
        if case .hub = self { return 2 }
        return 1
    }
}

struct Airline: Equatable, Sendable {
    static let planePrice = 5
    static let planeValue = 3

    let home: RouteCity
    private(set) var airports: Set<RouteCity>
    private(set) var hubs: Set<RouteCity> = []
    private(set) var planes = 3
    private(set) var flights = Array(repeating: 0, count: RouteLine.all.count)
    private(set) var cash = 20
    private(set) var profit = Array(repeating: 0, count: RouteLine.all.count)

    init(home: RouteCity) {
        self.home = home
        airports = [home]
    }

    var idle: Int { planes - flights.reduce(0, +) }
    var routes: Int { flights.count { $0 > 0 } }
    var fleetValue: Int { planes * Self.planeValue }
    var airportValue: Int { airports.count - 1 + 5 * hubs.count }
    var assets: Int { cash + fleetValue + airportValue + routes }

    func openingFee(_ line: RouteLine) -> Int? {
        switch (airports.contains(line.a), airports.contains(line.b)) {
        case (true, true): 2
        case (true, false): line.b.fee
        case (false, true): line.a.fee
        case (false, false): nil
        }
    }

    /// Used both to offer actions in the UI and to validate every signed plan.
    func cost(_ action: RouteAction) -> Int? {
        let amount: Int
        switch action {
        case .open(let i):
            guard flights.indices.contains(i), flights[i] == 0, idle > 0,
                let fee = openingFee(RouteLine.all[i])
            else { return nil }
            amount = fee
        case .buy:
            amount = Self.planePrice
        case .add(let i):
            guard flights.indices.contains(i), (1...2).contains(flights[i]), idle > 0 else { return nil }
            amount = 0
        case .move(let i, let target):
            guard flights.indices.contains(i), flights[i] > 1 else { return nil }
            if let j = target {
                guard flights.indices.contains(j), i != j, (1...2).contains(flights[j]) else { return nil }
            }
            amount = 0
        case .close(let i):
            guard flights.indices.contains(i), flights[i] > 0, routes > 1 || cash >= 2 else { return nil }
            amount = 0
        case .hub(let city):
            guard airports.contains(city), !hubs.contains(city) else { return nil }
            amount = 8
        }
        if amount == 0 { return 0 }
        guard cash >= amount else { return nil }
        if case .open = action { return amount }
        // Even after closing everything, a company must be able to restart.
        if routes == 0 {
            let minimum = RouteLine.all.compactMap(openingFee).min() ?? 0
            if cash - amount < minimum { return nil }
        }
        return amount
    }

    func planning(_ plan: [RouteAction]) throws -> Self {
        var next = self
        var budget = 2
        for action in plan {
            budget -= action.points
            guard budget >= 0, let cost = next.cost(action) else { throw GameError.illegal }
            next.cash -= cost
            switch action {
            case .open(let i):
                let line = RouteLine.all[i]
                next.airports.formUnion([line.a, line.b])
                next.flights[i] = 1
            case .buy: next.planes += 1
            case .add(let i): next.flights[i] += 1
            case .move(let i, let target):
                next.flights[i] -= 1
                if let target { next.flights[target] += 1 }
            case .close(let i): next.flights[i] = 0
            case .hub(let city): next.hubs.insert(city)
            }
        }
        return next
    }

    fileprivate mutating func settle(_ report: RouteReport) {
        cash += report.net
        for i in flights.indices { profit[i] += report.lines[i].profit }
    }
}

/// A single flight market for one airline. Opening fees and aircraft purchases
/// are paid once, separately from the income on each round's flights.
struct RouteEarnings: Equatable, Sendable {
    static let seatsPerPlane = 3
    static let ticketPrice = 2
    static let costPerPlane = 2

    let planes, direct, connections: Int
    var seats: Int { planes * Self.seatsPerPlane }
    var tickets: Int { direct + connections }
    var revenue: Int { tickets * Self.ticketPrice }
    var cost: Int { planes * Self.costPerPlane }
    var profit: Int { revenue - cost }
}

struct RouteReport: Equatable, Sendable {
    let lines: [RouteEarnings]
    var net: Int { lines.reduce(0) { $0 + $1.profit } }
    var passengers: Int { lines.reduce(0) { $0 + $1.direct } + transfers }
    var transfers: Int { lines.reduce(0) { $0 + $1.connections } / 2 }

    init(_ airline: Airline, direct: [Int]) {
        var free = zip(airline.flights, direct).map { RouteEarnings.seatsPerPlane * $0 - $1 }
        var extra = Array(repeating: 0, count: free.count)
        // Every one-stop passenger needs a real spare seat on both legs.
        for upgraded in [true, false] {
            for city in RouteCity.allCases where airline.hubs.contains(city) == upgraded {
                let lines = RouteLine.byCity[city.rawValue]
                for i in lines where free[i] > 0 {
                    for j in lines where j > i && free[j] > 0 {
                        let passengers = min(free[i], free[j], upgraded ? 3 : 1)
                        for leg in [i, j] {
                            free[leg] -= passengers
                            extra[leg] += passengers
                        }
                    }
                }
            }
        }
        lines = airline.flights.indices.map { i in
            RouteEarnings(planes: airline.flights[i], direct: direct[i], connections: extra[i])
        }
    }
}

struct RouteBoard: Equatable, Sendable {
    static let rounds = 15
    static func offices(_ count: Int) -> [RouteCity] {
        switch count {
        case 3: [.sin, .pek, .hkg]
        case 4: [.sin, .pek, .tyo, .kul]
        default: [.sin, .pek]
        }
    }
    private(set) var airlines: [Airline]
    private(set) var completed = 0
    private(set) var reports: [RouteReport] = []
    var finished: Bool { completed == Self.rounds }

    init(count: Int, rotation: Int = 0) throws {
        guard (2...4).contains(count), (0..<count).contains(rotation) else { throw GameError.invalid }
        let start = Self.offices(count)
        airlines = (0..<count).map { Airline(home: start[($0 + rotation) % count]) }
    }

    var ranking: [Int] {
        airlines.indices.sorted { airlines[$0].assets > airlines[$1].assets }
    }

    func place(_ seat: Int) -> Int {
        1 + airlines.count { $0.assets > airlines[seat].assets }
    }

    var winners: [Int] {
        guard finished, let best = airlines.map(\.assets).max() else { return [] }
        return airlines.indices.filter { airlines[$0].assets == best }
    }

    /// Hamilton apportionment with a rotating priority for equal remainders.
    static func passengers(demand: Int, planes: [Int], first: Int) -> [Int] {
        let total = planes.reduce(0, +)
        if total == 0 { return planes }
        let seats = min(total * RouteEarnings.seatsPerPlane, demand)
        var result = planes.map { seats * $0 / total }
        let left = seats - result.reduce(0, +)
        if left > 0 {
            let priority = planes.indices.sorted { i, j in
                let a = seats * planes[i] % total
                let b = seats * planes[j] % total
                if a != b { return a > b }
                return (i + planes.count - first) % planes.count < (j + planes.count - first) % planes.count
            }
            for i in priority.prefix(left) { result[i] += 1 }
        }
        return result
    }

    /// Only the local draft changes. Rivals keep their last public deployments,
    /// even if someone has privately locked a new plan on this device.
    func forecast(for seat: Int, flying airline: Airline) -> RouteReport {
        var next = airlines
        next[seat] = airline
        return traffic(next)[seat]
    }

    private func traffic(_ next: [Airline]) -> [RouteReport] {
        var direct = Array(repeating: Array(repeating: 0, count: RouteLine.all.count), count: next.count)
        for line in RouteLine.all {
            let planes = next.map { $0.flights[line.id] }
            let split = Self.passengers(
                demand: line.demand, planes: planes, first: (completed + line.id) % next.count)
            for seat in next.indices { direct[seat][line.id] = split[seat] }
        }
        return next.indices.map { RouteReport(next[$0], direct: direct[$0]) }
    }

    /// All orders read the same opening position. No mutation until all validate.
    mutating func settle(_ plans: [[RouteAction]]) throws {
        guard !finished, plans.count == airlines.count else { throw GameError.illegal }
        var next = try zip(airlines, plans).map { try $0.planning($1) }
        reports = traffic(next)
        for i in next.indices { next[i].settle(reports[i]) }
        airlines = next
        completed += 1
    }
}
