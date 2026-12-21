/// Money is exact throughout play. Before a line fills it has at most two
/// planes. At most four airlines can then each send one last plane. Sixtieths
/// of a dollar divide evenly among any of those one to six planes.
struct RouteMoney: Equatable, Comparable, Sendable, CustomStringConvertible {
    let units: Int
    static let zero = Self(units: 0)

    init(units: Int) { self.units = units }
    init(dollars: Int) { units = dollars * 60 }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.units < rhs.units }
    static func + (lhs: Self, rhs: Self) -> Self { Self(units: lhs.units + rhs.units) }
    static func - (lhs: Self, rhs: Self) -> Self { Self(units: lhs.units - rhs.units) }

    var description: String {
        let cents = (abs(units) * 100 + 30) / 60
        let part = cents % 100
        let fraction = part == 0 ? "" : (part < 10 ? ".0" : ".") + String(part)
        return (units < 0 ? "−$" : "$") + String(cents / 100) + fraction
    }

    var signed: String { (units > 0 ? "+" : "") + description }
}

/// A route has a single pool of fares. Split the money, not the people.
/// Adding a plane never changes the value of an unrelated route.
struct RouteMarket: Equatable, Sendable {
    static let capacity = 3
    static let price = 2
    let line: RouteLine
    let planes: [Int]
    let total: Int

    init(_ line: RouteLine, planes: [Int]) {
        self.line = line
        self.planes = planes
        total = planes.reduce(0, +)
    }

    var seated: Int { min(line.demand, total * Self.capacity) }
    var waiting: Int { line.demand - seated }
    var full: Bool { waiting == 0 }

    func fares(_ seat: Int) -> RouteMoney {
        guard total > 0 else { return .zero }
        let pool = RouteMoney(dollars: seated * Self.price)
        return RouteMoney(units: pool.units * planes[seat] / total)
    }
}

/// The same route can change an incumbent's score even when they passed
/// or flew elsewhere. Include every operator, not just this round's pilots.
struct RouteChange: Equatable, Identifiable, Sendable {
    let before, after: RouteMarket
    let pilots: [Int]
    var id: Int { after.line.id }
    var operators: [Int] { after.planes.indices.filter { after.planes[$0] > 0 } }
    var pool: RouteMoney { RouteMoney(dollars: after.seated * RouteMarket.price) }

    func change(for seat: Int) -> RouteMoney { after.fares(seat) - before.fares(seat) }
}

/// A quote reads only the last public map. The controls, replay and live
/// orders use the same eligibility check, even for a remote two-airport start.
struct RouteOffer: Sendable {
    enum Kind: Sendable { case open, add, compete, alreadyServing, missingAirports }

    let market: RouteMarket
    let seat: Int
    let missing: [RouteCity]
    let kind: Kind
    let available: Bool
    let projected: RouteMarket

    var fee: Int { available ? missing.reduce(0) { $0 + $1.fee } : 0 }
    var faresGained: RouteMoney { projected.fares(seat) - market.fares(seat) }
    var change: RouteMoney { faresGained - RouteMoney(dollars: fee) }

    init(_ market: RouteMarket, seat: Int, airports: Set<RouteCity>) {
        self.market = market
        self.seat = seat
        missing = [market.line.a, market.line.b].filter { !airports.contains($0) }
        let serving = market.planes[seat] > 0
        if market.full {
            kind = serving ? .alreadyServing : missing.isEmpty ? .compete : .missingAirports
        } else {
            kind = serving ? .add : .open
        }
        available = kind != .alreadyServing && kind != .missingAirports
        if available {
            var planes = market.planes
            planes[seat] += 1
            projected = RouteMarket(market.line, planes: planes)
        } else {
            projected = market
        }
    }
}

extension RouteBoard {
    func market(_ line: RouteLine) -> RouteMarket {
        RouteMarket(line, planes: airlines.map { $0.flights[line.id] })
    }

    func offer(_ line: RouteLine, for seat: Int) -> RouteOffer {
        RouteOffer(market(line), seat: seat, airports: airlines[seat].airports)
    }

    var waiting: Int {
        RouteLine.all.reduce(0) { $0 + market($1).waiting }
    }

    /// Input bound for untrusted histories, never a countdown. A nonterminal
    /// row places at least one plane. Allow a final unanimous pass as well.
    var historyLimit: Int {
        if classic { return Self.classicRounds }
        return 1 + RouteLine.all.reduce(0) { $0 + ($1.demand - 1) / RouteMarket.capacity + airlines.count }
    }

    func validate(_ orders: [RouteAction], for seat: Int) throws {
        guard !finished, airlines.indices.contains(seat) else { throw GameError.illegal }
        if classic {
            _ = try airlines[seat].planning(orders)
            return
        }
        guard orders.count == 1 else { throw GameError.illegal }
        switch orders[0] {
        case .pass: return
        case .fly(let index):
            guard RouteLine.all.indices.contains(index), offer(RouteLine.all[index], for: seat).available
            else { throw GameError.illegal }
        default: throw GameError.illegal
        }
    }
}
