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
                    Header(title: "Final standings")
                    if wide {
                        HStack(spacing: 22) {
                            VStack(spacing: 16) {
                                pass
                                rematch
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
                    }
                }
                .frame(width: width)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: size.height, alignment: wide ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var leaderboard: some View {
        HStack(spacing: 6) {
            ForEach(table.board.ranking, id: \.self) { seat in
                VStack(spacing: 3) {
                    Text(table.seat == seat ? "You · P\(seat + 1)" : "P\(seat + 1)").font(.label(13))
                    Text("$\(table.board.airlines[seat].assets)").font(.label(18))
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
        let ordinal = ["1st", "2nd", "3rd", "4th"][rank - 1]
        return tied ? "Tied \(ordinal)" : "\(ordinal) place"
    }

    private var pass: some View {
        let winners = table.board.winners
        let airline = table.board.airlines[winners[0]]
        let title =
            winners.count > 1 ? "Shared victory" : table.seat == winners[0] ? "You win" : "P\(winners[0] + 1) wins"
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("AeroRoute", systemImage: "airplane")
                Spacer()
                Text("15 rounds · \(table.digest)").monospaced()
                    .accessibilityIdentifier("Route digest")
            }
            .font(.label(14)).foregroundStyle(Color.gold)
            HStack {
                Text(title).font(.display(28)).accessibilityIdentifier("Route result")
                Spacer()
                Text("$\(airline.assets)").font(.display(27))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Rectangle().fill(Color.card.opacity(0.38)).frame(height: 1)
            if let seat = table.seat {
                let me = table.board.airlines[seat]
                HStack {
                    Label("You · P\(seat + 1) · \(me.home.name)", systemImage: "person.crop.circle.fill")
                    Spacer(minLength: 4)
                    Text("\(placeName(seat)) · $\(me.assets)")
                }
                .font(.label(16)).foregroundStyle(Color.gold)
                .lineLimit(1).minimumScaleFactor(0.74)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("Your result")
            }
            if winners.count > 1 {
                Text(winners.map { "P\($0 + 1)" }.joined(separator: "  ·  ")).font(.label(17))
            } else {
                let cities = airline.airports.count == 1 ? "1 city" : "\(airline.airports.count) cities"
                let hubs = airline.hubs.count == 1 ? "1 hub" : "\(airline.hubs.count) hubs"
                Text("P\(winners[0] + 1) · \(airline.home.name) · \(cities) · \(hubs)")
                    .font(.label(16))
                    .lineLimit(1).minimumScaleFactor(0.75)
                if let i = airline.profit.indices.max(by: { airline.profit[$0] < airline.profit[$1] }),
                    airline.profit[i] > 0
                {
                    Text("Top route  \(RouteLine.all[i].label)  ·  +$\(airline.profit[i])")
                        .font(.label(15)).foregroundStyle(Color.gold)
                }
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
                if !room.votes.contains(room.seat) {
                    ActionButton(title: "Rematch", symbol: "arrow.clockwise") { game.send(.rematch) }
                        .keyboardShortcut("r", modifiers: .command)
                }
                if !room.votes.isEmpty {
                    ActionButton(title: "Decline", primary: false) { game.send(.declineRematch) }
                }
            }
        } else if room.nearby?.state == .paused {
            ActionButton(title: "Reconnect", symbol: "arrow.clockwise") { game.send(.reconnect) }
        } else {
            ActionButton(title: "Stop reconnecting", primary: false) { game.send(.pause) }
        }
    }
}

struct RouteStandings: View {
    let table: RouteTable
    var grid = false

    var body: some View {
        let title =
            table.finished
            ? "Assets · Game \(table.id)" : "Game \(table.id) · \(table.board.completed)/15 rounds · \(table.digest)"
        Text(title).font(.label(14)).foregroundStyle(Color.mutedInk)
        if !table.finished {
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
        if !table.finished {
            let routes = RouteLine.all.filter { table.board.airlines[table.player].flights[$0.id] > 0 }
            if !routes.isEmpty, table.board.completed > 0 {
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
                Text("\(mine ? "You · " : "")P\(seat + 1) · \(airline.home.name)").font(.label(18))
                    .foregroundStyle(Color.airline(seat))
                Spacer()
                Text("$\(airline.assets)").font(.display(22))
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            HStack(spacing: 4) {
                component("Cash", airline.cash)
                component("Planes", airline.fleetValue)
                component("Airports", airline.airportValue)
                component("Routes", airline.routes)
            }
            if table.board.completed > 0 {
                let report = table.board.reports[seat]
                Text(
                    "Round \(table.board.completed)  ·  \(report.passengers) passenger\(report.passengers == 1 ? "" : "s")  ·  \(signedMoney(report.net))"
                )
                .font(.label(14)).foregroundStyle(report.net < 0 ? Color.airline(1) : Color.pine)
                .lineLimit(1).minimumScaleFactor(0.74)
            }
        }
        .padding(14)
        .background(Color.card, in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(mine ? Color.airline(seat) : Color.edge) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("Assets P\(seat + 1)")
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
