import SwiftUI

struct RouteResults: View {
    @Environment(Game.self) private var game
    let room: RouteScreen
    let table: RouteTable

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let wide = size.width >= 960 && size.width > size.height
            let grid = size.width >= 720
            let width = min(size.width - 36, wide ? 1160 : grid ? 780 : 548)
            ScrollView {
                VStack(spacing: wide ? 22 : 12) {
                    Header(title: String(localized: "Final standings"))
                    if wide {
                        HStack(alignment: .top, spacing: 22) {
                            VStack(spacing: 16) {
                                pass
                                rematch
                                lastFlights
                            }
                            .frame(width: width * 0.35)
                            VStack(alignment: .leading, spacing: 12) {
                                RouteStandings(table: table, grid: true)
                            }
                        }
                    } else {
                        pass
                        if !grid { leaderboard }
                        rematch
                        RouteStandings(table: table, grid: grid)
                        lastFlights
                    }
                }
                .frame(width: width)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: size.height, alignment: wide ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder private var lastFlights: some View {
        if !table.board.lastFlights.isEmpty {
            Text("Last flights").font(.display(20))
            RoundMap(board: table.board).frame(height: 225)
        }
    }

    private var leaderboard: some View {
        HStack(spacing: 6) {
            ForEach(table.board.ranking, id: \.self) { seat in
                VStack(spacing: 3) {
                    Text(table.seat == seat ? String(localized: "You · P\(seat + 1)") : "P\(seat + 1)").font(.label(13))
                    Text(table.board.scores[seat].description).font(.label(18))
                    Text(placeName(seat)).font(.label(12))
                }
                .lineLimit(1).minimumScaleFactor(0.78)
                .foregroundStyle(Color.airline(seat))
                .frame(maxWidth: .infinity, minHeight: 68)
                .background(table.seat == seat ? Color.mint : Color.card, in: .rect(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(Color.airline(seat).opacity(0.38)) }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("Rank P\(seat + 1)")
            }
        }
    }

    private func placeName(_ seat: Int) -> String {
        let rank = table.board.place(seat)
        let tied = table.board.airlines.indices.count { table.board.place($0) == rank } > 1
        let ordinal = [
            String(localized: "1st"), String(localized: "2nd"), String(localized: "3rd"), String(localized: "4th"),
        ][rank - 1]
        return tied ? String(localized: "Tied \(ordinal)") : String(localized: "\(ordinal) place")
    }

    private var pass: some View {
        let winners = table.board.winners
        let airline = table.board.airlines[winners[0]]
        let title =
            winners.count > 1
            ? String(localized: "Shared victory")
            : table.seat == winners[0] ? String(localized: "You win") : String(localized: "P\(winners[0] + 1) wins")
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("AeroRoute", systemImage: "airplane")
                Spacer()
                let count = table.board.completed
                Text("Round \(count)").monospacedDigit()
                if !table.local {
                    GameDetails(id: table.id, digest: table.digest)
                }
            }
            .font(.label(14)).foregroundStyle(Color.gold)
            HStack {
                Text(title).font(.display(28)).accessibilityIdentifier("Route result")
                Spacer()
                Text(table.board.scores[winners[0]].description).font(.display(27))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            if let end = table.board.end, end != .classic {
                let reason =
                    end == .covered
                    ? String(localized: "All passengers seated")
                    : String(localized: "Everyone passed · \(table.board.waiting) still waiting")
                Label(reason, systemImage: end == .covered ? "checkmark.circle.fill" : "forward.end.fill")
                    .font(.label(15)).accessibilityElement(children: .ignore)
                    .accessibilityLabel(reason).accessibilityIdentifier("Route ending")
            }
            Rectangle().fill(Color.card.opacity(0.38)).frame(height: 1)
            if let seat = table.seat {
                let me = table.board.airlines[seat]
                HStack {
                    Label(
                        String(localized: "You · P\(seat + 1)") + (table.board.classic ? " · \(me.home.name)" : ""),
                        systemImage: "person.crop.circle.fill")
                    Spacer(minLength: 4)
                    Text("\(placeName(seat)) · \(table.board.scores[seat].description)")
                }
                .font(.label(16)).foregroundStyle(Color.gold)
                .lineLimit(1).minimumScaleFactor(0.74)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("Your result")
            }
            if winners.count > 1 {
                Text(winners.map { "P\($0 + 1)" }.joined(separator: "  ·  ")).font(.label(17))
            } else if table.board.classic {
                let cities =
                    airline.airports.count == 1
                    ? String(localized: "1 city") : String(localized: "\(airline.airports.count) cities")
                let hubs =
                    airline.hubs.count == 1
                    ? String(localized: "1 hub") : String(localized: "\(airline.hubs.count) hubs")
                Text("P\(winners[0] + 1) · \(airline.home.name) · \(cities) · \(hubs)")
                    .font(.label(16))
                    .lineLimit(1).minimumScaleFactor(0.75)
                if let i = airline.profit.indices.max(by: { airline.profit[$0] < airline.profit[$1] }),
                    airline.profit[i] > 0
                {
                    Text("Top route  \(RouteLine.all[i].label)  ·  +$\(airline.profit[i])")
                        .font(.label(15)).foregroundStyle(Color.gold)
                }
            } else {
                let routes =
                    airline.routes == 1 ? String(localized: "1 route") : String(localized: "\(airline.routes) routes")
                let airports =
                    airline.airports.count == 1
                    ? String(localized: "1 airport") : String(localized: "\(airline.airports.count) airports")
                Text("P\(winners[0] + 1) · \(routes) · \(airports)")
                    .font(.label(15))
            }
        }
        .foregroundStyle(Color.card)
        .padding(18)
        .background(Color.ink, in: .rect(cornerRadius: 21))
    }

    @ViewBuilder private var rematch: some View {
        if !room.note.isEmpty { Notice(text: room.note) }
        if table.local || table.connected {
            if !room.votes.isEmpty {
                Text("Play again · \(room.votes.count)/\(room.count) ready")
                    .font(.label(17)).foregroundStyle(Color.pine)
            }
            HStack {
                if table.local && !game.screen.access.canStart(.route) {
                    #if os(iOS)
                        ActionButton(title: String(localized: "Unlock to play again"), symbol: "lock.open") {
                            game.showUnlock = true
                        }
                    #endif
                } else if !room.votes.contains(room.seat) {
                    ActionButton(title: String(localized: "Rematch"), symbol: "arrow.clockwise") { game.send(.rematch) }
                        .keyboardShortcut("r", modifiers: .command)
                }
                if !room.votes.isEmpty {
                    ActionButton(title: String(localized: "Decline"), primary: false) { game.send(.declineRematch) }
                }
            }
        } else if room.nearby?.state == .paused {
            ActionButton(title: String(localized: "Reconnect"), symbol: "arrow.clockwise") { game.send(.reconnect) }
        } else {
            ActionButton(title: String(localized: "Stop reconnecting"), primary: false) { game.send(.pause) }
        }
    }
}

struct RouteStandings: View {
    let table: RouteTable
    var grid = false

    var body: some View {
        let title =
            table.board.classic
            ? String(localized: "Classic · Round \(table.board.completed)/15")
            : String(localized: "Ticket fares − Airport fees")
        Text(title).font(.label(14)).foregroundStyle(Color.mutedInk)
        if !table.finished && table.board.classic {
            Text("The highest total wins after 15 rounds. Each plane adds $\(Airline.planeValue) to your assets.")
                .font(.callout).foregroundStyle(Color.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        let ranking = table.board.ranking
        if grid {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(0..<((ranking.count + 1) / 2), id: \.self) { row in
                    GridRow {
                        summary(ranking[2 * row])
                        if 2 * row + 1 < ranking.count { summary(ranking[2 * row + 1]) }
                    }
                }
            }
        } else {
            ForEach(ranking, id: \.self) { seat in
                summary(seat)
            }
        }
        if !table.board.lastFlights.isEmpty {
            RoundBreakdown(board: table.board)
        }
        if !table.finished {
            let routes = RouteLine.all.filter { table.board.airlines[table.player].flights[$0.id] > 0 }
            if !routes.isEmpty, table.board.completed > 0, table.board.classic {
                Text("Your last round").font(.display(21))
                let report = table.board.reports[table.player]
                ForEach(routes) { line in
                    let flight = report.lines[line.id]
                    HStack {
                        VStack(alignment: .leading) {
                            Text(line.label).font(.label(17))
                            Text("\(flight.direct) direct · \(flight.connections) connecting")
                                .font(.label(14)).foregroundStyle(Color.mutedInk)
                            Text("$\(flight.revenue) tickets − $\(flight.cost) flying")
                                .font(.label(14)).foregroundStyle(Color.mutedInk)
                        }
                        Spacer()
                        Text(signedMoney(flight.profit)).font(.label(17))
                    }
                }
            } else if !routes.isEmpty {
                Text("Your ticket fares").font(.display(21))
                ForEach(routes) { line in
                    let market = table.board.market(line)
                    HStack {
                        Text(line.label).font(.label(16))
                        Spacer()
                        Text(
                            market.total == 1
                                ? String(localized: "1 plane")
                                : String(localized: "\(market.planes[table.player]) of \(market.total) planes")
                        )
                        .foregroundStyle(Color.mutedInk)
                        Text(market.fares(table.player).description).font(.label(16)).monospacedDigit()
                    }
                }
            }
        }
    }

    private func summary(_ seat: Int) -> some View {
        let airline = table.board.airlines[seat]
        let place = table.board.place(seat)
        let mine = table.finished ? table.seat == seat : table.player == seat
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("#\(place)").font(.label(15)).foregroundStyle(Color.card)
                    .frame(width: 34, height: 29).background(Color.airline(seat), in: .capsule)
                Text(
                    (mine ? String(localized: "You · P\(seat + 1)") : "P\(seat + 1)")
                        + (table.board.classic ? " · \(airline.home.name)" : "")
                )
                .font(.label(18))
                .foregroundStyle(Color.airline(seat))
                Spacer()
                Text(table.board.scores[seat].description).font(.display(22))
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            if table.board.classic {
                HStack(spacing: 4) {
                    component(String(localized: "Cash"), airline.cash)
                    component(String(localized: "Planes"), airline.fleetValue)
                    component(String(localized: "Airports"), airline.airportValue)
                    component(String(localized: "Routes"), airline.routes)
                }
            } else {
                let fares = table.board.scores[seat] + RouteMoney(dollars: airline.airportCost)
                HStack {
                    Text("Fares \(fares.description)")
                    Spacer()
                    Text("Airport fees $\(airline.airportCost)")
                }
                .font(.label(15)).monospacedDigit()
                if !table.board.lastMoves.isEmpty {
                    HStack {
                        Text("Round \(table.board.completed) · \(table.board.lastMoves[seat].caption)")
                        Spacer()
                        Text(table.board.changes[seat].signed).monospacedDigit()
                    }
                    .foregroundStyle(Color.mutedInk).font(.label(14))
                    if !table.board.lastFlights.isEmpty {
                        FlightAccount(board: table.board, seat: seat)
                    }
                }
            }
            if table.board.classic && table.board.completed > 0 {
                let report = table.board.reports[seat]
                Text(
                    "Round \(table.board.completed)  ·  Passengers \(report.passengers)  ·  \(signedMoney(report.net))"
                )
                .font(.label(14)).foregroundStyle(report.net < 0 ? Color.airline(1) : Color.pine)
                .lineLimit(1).minimumScaleFactor(0.74)
            }
        }
        .padding(14)
        .background(Color.card, in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(mine ? Color.airline(seat) : Color.edge) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("Score P\(seat + 1)")
    }

    private func component(_ name: String, _ amount: Int) -> some View {
        VStack(spacing: 4) {
            Text(name).foregroundStyle(Color.mutedInk).font(.label(13))
            Text("$\(amount)").font(.label(15)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
    }
}
