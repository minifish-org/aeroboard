import SwiftUI

struct RouteSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(title).font(.display(24)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done").font(.label(17)).foregroundStyle(Color.pine)
                        .frame(minWidth: 54, minHeight: 44)
                }
                .buttonStyle(Press()).keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("Done")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(18)
        .foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .privacySensitive()
        #if os(macOS)
            .frame(width: 462, height: 502)
        #endif
    }
}

struct RouteMarkets: View {
    let board: RouteBoard
    let me: Int
    let company: Airline
    let airport: RouteCity?
    let current: Int
    let select: (Int) -> Void

    var body: some View {
        if let airport {
            Text(airport.name).font(.display(26))
            Text("Market \(airport.demand) · Airport $\(airport.fee)").font(.label(16))
            section(
                String(localized: "Connecting routes"),
                lines: RouteLine.byCity[airport.rawValue].map { RouteLine.all[$0] })
        } else {
            Text("Numbers on the map show passengers per round. Each plane carries three.")
                .foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
            section(String(localized: "Your routes"), lines: RouteLine.all.filter { company.flights[$0.id] > 0 })
            section(
                String(localized: "From your airports"),
                lines: RouteLine.all.filter {
                    company.flights[$0.id] == 0 && company.openingFee($0) != nil
                })
            section(String(localized: "Expand to reach"), lines: RouteLine.all.filter { company.openingFee($0) == nil })
        }
    }

    @ViewBuilder private func section(_ title: String, lines: [RouteLine]) -> some View {
        if !lines.isEmpty {
            Text(title).font(.label(18)).foregroundStyle(Color.pine)
            ForEach(lines) { line in
                let cost = company.openingFee(line)
                let service = company.flights[line.id]
                Button {
                    select(line.id)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Text("\(line.a.name) – \(line.b.name)").font(.label(16))
                            Spacer(minLength: 1)
                            if service == 0, let cost { Text("$\(cost)").font(.label(16)) }
                            if current == line.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.pine)
                            }
                        }
                        HStack(spacing: 6) {
                            Text("\(line.demand) passengers").foregroundStyle(Color.mutedInk)
                            Spacer(minLength: 1)
                            ForEach(board.airlines.indices, id: \.self) { i in
                                let planes = i == me ? service : board.airlines[i].flights[line.id]
                                if planes > 0 {
                                    Text(i == me ? String(localized: "You ×\(planes)") : "P\(i + 1) ×\(planes)")
                                        .foregroundStyle(
                                            Color.airline(i))
                                }
                            }
                        }
                        .font(.label(13)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(12)
                    .background(current == line.id ? Color.gold.opacity(0.29) : Color.card, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(Press())
                .accessibilityIdentifier("Select \(line.label)")
            }
        }
    }
}

struct RouteManage: View {
    let company: Airline
    let line: RouteLine
    let points: Int
    let order: (RouteAction) -> Void

    var body: some View {
        Text("\(line.a.name) – \(line.b.name)").font(.display(23))
        Text("Actions left \(points) · $\(company.cash) cash · \(company.idle) idle")
            .font(.label(15)).foregroundStyle(Color.mutedInk)
        if points == 0 {
            Text("Undo an action in your draft to make changes.")
        }
        let i = line.id
        let planes = company.flights[i]
        if planes > 0 {
            if planes > 1 {
                option(String(localized: "Return a plane to reserve"), .move(from: i, to: nil), "airplane.arrival")
                ForEach(RouteLine.all) { target in
                    let move = RouteAction.move(from: i, to: target.id)
                    if company.cost(move) != nil {
                        option(String(localized: "Move to \(target.label)"), move, "arrow.right")
                    }
                }
            }
            if planes < 3 {
                ForEach(RouteLine.all) { source in
                    let move = RouteAction.move(from: source.id, to: i)
                    if company.cost(move) != nil {
                        option(String(localized: "Bring from \(source.label)"), move, "arrow.left")
                    }
                }
            }
            option(String(localized: "Close \(line.label)"), .close(i), "xmark.circle")
            Text("A move needs a spare plane. Closing a route returns every plane to reserve. Keep your airports.")
                .font(.callout).foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Open this route to move planes or close it later.").foregroundStyle(Color.mutedInk)
        }
        Divider()
        Text("Upgrade a hub").font(.label(19))
        Text(
            "Spend both actions and $8. Two connecting routes here can sell up to three connecting tickets instead of one."
        )
        .font(.callout).foregroundStyle(Color.mutedInk).fixedSize(horizontal: false, vertical: true)
        ForEach(RouteCity.allCases, id: \.self) { city in
            if company.airports.contains(city) {
                if company.hubs.contains(city) {
                    Label("\(city.name) · Hub", systemImage: "star.fill").foregroundStyle(Color.pine)
                } else {
                    option(String(localized: "Upgrade \(city.name) · $8"), .hub(city), "star")
                }
            }
        }
    }

    private func option(_ name: String, _ action: RouteAction, _ icon: String) -> some View {
        let enabled = company.cost(action) != nil && action.points <= points
        return ActionButton(title: name, symbol: icon, primary: false) { order(action) }
            .disabled(!enabled).opacity(enabled ? 1 : 0.48)
    }
}

struct ClassicGuide: View {
    var body: some View {
        Text("AeroRoute").font(.display(31))
        Text(
            "Build the most valuable airline in 15 rounds. Find your player number and starting city at the top left. You start with $20 and three idle planes."
        )
        part(
            String(localized: "First flight"),
            String(
                localized:
                    "Tap a number on the map to preview a route. Open sends one idle plane for a one-time fee. Flights repeat every round. Try Add plane to see how your profit changes. Estimates assume rivals keep their current planes."
            )
        )
        part(
            String(localized: "Two actions per round"),
            String(
                localized:
                    "Buy an idle plane for $5. Add or move a plane for free. Each airline can fly up to three planes per route. Use ••• to move a spare plane, close a route or upgrade an airport. Reopening between your airports costs $2."
            )
        )
        part(
            String(localized: "Lock your plan"),
            String(
                localized:
                    "Edit or undo until you lock. Nearby players plan at the same time. On one device, pass it to the next player. Once all plans are in, everyone earns income together."
            )
        )
        part(
            String(localized: "Sharing the passengers"),
            String(
                localized:
                    "Each number is demand on that line. A plane carries three passengers, earns $2 per passenger and costs $2 to fly. Demand is shared in proportion to planes. Spare passengers go to the largest fractions, with ties rotating."
            )
        )
        part(
            String(localized: "Example"),
            String(
                localized:
                    "Singapore–Bangkok has six passengers. Your two planes earn $8 after costs if you fly alone. If a rival sends one plane, you carry four passengers and earn $4."
            )
        )
        part(
            String(localized: "Make connections"),
            String(
                localized:
                    "Each pair of routes meeting at a city can carry one extra passenger if both flights have empty seats. The passenger pays on both legs. A hub costs both actions and $8, gets priority and allows up to three connections per pair."
            )
        )
        part(
            String(localized: "Standings"),
            String(
                localized:
                    "Tap the scores to check profit and assets. Count cash, $3 per plane, $1 per new airport, $5 per upgraded hub and $1 per open route. Equal top scores share the win. A rematch uses the new rules."
            )
        )
        part(
            String(localized: "Nearby"),
            String(
                localized:
                    "One person invites each of the others. Compare every pairing code in person. If a device leaves, play pauses. Reopen the same game in Resume to return to your seat."
            )
        )
        #if os(macOS)
            part(
                String(localized: "Keyboard"),
                String(
                    localized:
                        "Use ⌘L for routes, ⇧⌘M to manage your airline, ⌘I for standings, ⌘Z to undo and ⌘Return to lock. Escape closes a panel or goes back."
                )
            )
        #endif
    }

    private func part(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.label(18)).foregroundStyle(Color.pine)
            Text(detail).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MarketList: View {
    let table: RouteTable
    let airport: RouteCity?
    let current: Int
    let select: (Int) -> Void

    var body: some View {
        let me = table.player
        if let airport {
            let own = table.board.airlines[me].airports.contains(airport)
            Text(airport.name).font(.display(26))
            Text(
                own
                    ? String(localized: "Your airport · No further fee")
                    : String(localized: "Build once for $\(airport.fee) when serving waiting passengers.")
            )
            .font(.label(15)).foregroundStyle(Color.mutedInk)
        } else {
            Text("Pick a route to preview it. Each number shows people still waiting.")
                .foregroundStyle(Color.mutedInk)
        }
        let list = RouteLine.all.filter { airport == nil || $0.a == airport || $0.b == airport }
        ForEach(list) { line in
            let offer = table.board.offer(line, for: me)
            Button {
                select(line.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(line.a.name) – \(line.b.name)").font(.label(16))
                        Spacer(minLength: 2)
                        if offer.available {
                            Text(offer.change.signed).font(.label(16)).monospacedDigit().foregroundStyle(Color.pine)
                        }
                        if line.id == current { Image(systemName: "checkmark.circle.fill") }
                    }
                    if offer.available {
                        let status =
                            offer.market.full
                            ? String(localized: "All seated") : String(localized: "\(offer.market.waiting) waiting")
                        Text("\(status) · \(offer.action) · Airport fees $\(offer.fee)")
                            .font(.label(14)).foregroundStyle(Color.mutedInk)
                    } else {
                        Text(offer.reason).font(.label(14)).foregroundStyle(Color.mutedInk)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .background(current == line.id ? Color.gold.opacity(0.28) : Color.card, in: .rect(cornerRadius: 14))
            }
            .buttonStyle(Press()).accessibilityIdentifier("Select \(line.label)")
        }
    }
}

struct RouteGuide: View {
    var body: some View {
        Text("AeroRoute").font(.display(31))
        Text(
            "Win with the highest score. Your score is the value of your current tickets minus your airport fees. Ties share the win."
        )
        .fixedSize(horizontal: false, vertical: true)
        part(
            String(localized: "First flight"),
            String(
                localized:
                    "Everyone starts in Hong Kong. Tap a number to choose a route. Send one plane or pass. Choices are revealed together. A pass saves no planes, and you can fly again next round."
            )
        )
        part(
            String(localized: "Follow the passengers"),
            String(
                localized:
                    "Numbers show how many people still need a seat. One plane seats three. Each ticket is worth $2. Three people flying to Bangkok bring $6. Pay $3 for Bangkok and your score goes up $3 if others pass."
            )
        )
        part(
            String(localized: "Build once"),
            String(
                localized:
                    "Fly anywhere people are waiting. Pay the marked price for each airport you lack, even if both are new. Your planes stay on their routes. A flight can lower your score to reach a new city."
            )
        )
        part(
            String(localized: "Compete for tickets"),
            String(
                localized:
                    "A checkmark means everyone has a seat. You can still enter once if you already have both airports and no plane on that route. Airlines share fares in proportion to their planes. On a $12 route, two planes against one get $8 and $4."
            )
        )
        part(
            String(localized: "When the game ends"),
            String(
                localized:
                    "Seat the last passenger or have everyone pass in the same round. All choices count before scoring. Tap the scores to see how each airline did."
            )
        )
        part(
            String(localized: "Play together"),
            String(
                localized:
                    "On one device, hand it over before the next player starts. In Nearby, compare every pairing code. If someone disconnects, resume the same game together."
            )
        )
        #if os(macOS)
            part(
                String(localized: "Keyboard"),
                String(
                    localized:
                        "Use ⌘L for routes, ⌘I for standings, ⌘Return to fly and ⌘P to pass. Escape closes a panel or goes back."
                )
            )
        #endif
    }

    private func part(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.label(18)).foregroundStyle(Color.pine)
            Text(detail).fixedSize(horizontal: false, vertical: true)
        }
    }
}
