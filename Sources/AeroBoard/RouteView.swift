import SwiftUI

struct RouteView: View {
    let room: RouteScreen
    let table: RouteTable
    @State private var acceptedTurn: RouteTurn?

    var body: some View {
        if table.finished {
            RouteResults(room: room, table: table)
        } else if table.local, let turn = table.turn, acceptedTurn != turn,
            turn.seat != 0 || table.board.completed > 0
        {
            handoff(turn)
        } else {
            RouteDesk(room: room, table: table)
                .id(table.board.completed * 4 + table.player)
        }
    }

    private func handoff(_ turn: RouteTurn) -> some View {
        let company = table.board.airlines[turn.seat]
        return VStack(spacing: 20) {
            Header(title: "AeroRoute")
            Spacer()
            Image(systemName: "airplane.departure").font(.system(size: 54, weight: .medium))
                .foregroundStyle(Color.airline(turn.seat))
            Text("Pass to Player \(turn.seat + 1)").font(.display(31))
                .accessibilityIdentifier("Pass player")
            Text("\(company.home.name) · Round \(turn.position.seq + 1) of 15")
                .font(.label(19)).foregroundStyle(Color.airline(turn.seat))
            Text("Take the device before starting your turn. Plans stay hidden until everyone is ready.")
                .multilineTextAlignment(.center).foregroundStyle(Color.mutedInk)
            ActionButton(title: "Start turn", symbol: "arrow.right") { acceptedTurn = turn }
                .keyboardShortcut(.defaultAction)
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: 450)
    }
}

private enum RoutePanel: String, Identifiable {
    case markets = "Routes"
    case manage = "Manage airline"
    case scores = "Standings"
    case guide = "How to play"
    var id: String { rawValue }
}

/// A draft belongs to one settled position and one seat. Changing window
/// size, reading help and reconnecting leave it intact. Only Lock plan writes.
private struct RouteDesk: View {
    @Environment(Game.self) private var game
    let room: RouteScreen
    let table: RouteTable
    @State private var selection: Int?
    @State private var draft: [RouteAction] = []
    @State private var panel: RoutePanel?
    @State private var airport: RouteCity?
    @State private var confirmSkip = false

    private var me: Int { table.player }
    private var original: Airline { table.board.airlines[me] }
    private var company: Airline {
        guard canEdit else { return original }
        return (try? original.planning(draft)) ?? original
    }
    private var line: RouteLine {
        if let selection { return RouteLine.all[selection] }
        if let first = RouteLine.all.first(where: { original.flights[$0.id] > 0 }) { return first }
        return RouteLine.all.first { original.openingFee($0) != nil } ?? RouteLine.all[0]
    }
    private var points: Int { 2 - draft.reduce(0) { $0 + $1.points } }
    private var canEdit: Bool { table.connected && table.turn != nil }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let wide = size.width >= 806 && size.width > size.height
            let compact = size.height < 710
            let short = size.height < 610
            let gap: CGFloat = short ? 4 : compact ? 8 : 13
            let inset: CGFloat = wide ? 24 : compact ? 12 : 16
            let width = min(size.width - inset * 2, wide ? min(1220, size.height * 1.95) : 680)
            ScrollView {
                VStack(spacing: gap) {
                    toolbar
                    if wide {
                        let side = min(435, max(320, width * 0.39))
                        let chart = width - side - 22
                        HStack(alignment: .center, spacing: 22) {
                            VStack(spacing: 12) {
                                standings
                                map.frame(height: min(chart, max(280, size.height - 204)))
                                legend
                            }
                            .frame(width: chart)
                            controls(compact: short, wide: true, short: false).frame(width: side)
                        }
                    } else {
                        standings
                        map.frame(
                            height: min(width * 0.93, max(198, size.height - (short ? 338 : compact ? 382 : 438)))
                        )
                        controls(compact: compact, wide: false, short: short)
                    }
                }
                .frame(width: width)
                .padding(.vertical, compact ? 4 : 12)
                .frame(maxWidth: .infinity, minHeight: size.height, alignment: wide ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sheet(item: $panel) { panel in
            RouteSheet(title: panel.rawValue) {
                switch panel {
                case .guide: RouteGuide()
                case .scores: RouteStandings(table: table)
                case .markets:
                    RouteMarkets(
                        board: table.board, me: me, company: company, airport: airport, current: line.id
                    ) { index in
                        selection = index
                        self.panel = nil
                    }
                case .manage:
                    RouteManage(company: company, line: line, points: points) { order in
                        add(order)
                        self.panel = nil
                    }
                }
            }
        }
        .onChange(of: table.connected) { _, connected in
            if !connected { panel = nil }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            Button {
                game.back()
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back").accessibilityIdentifier("Back")
            .keyboardShortcut(.cancelAction)
            Text("AeroRoute").font(.display(23)).foregroundStyle(Color.ink)
            Spacer(minLength: 4)
            Text("Round \(min(table.board.completed + 1, 15))/15")
                .font(.label(16)).foregroundStyle(Color.ink)
                .accessibilityIdentifier("Route round")
            Button {
                panel = .guide
            } label: {
                Image(systemName: "questionmark.circle").frame(width: 44, height: 44)
            }
            .accessibilityLabel("How to play").accessibilityIdentifier("How to play")
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .buttonStyle(Press()).font(.label(21)).foregroundStyle(Color.pine)
    }

    private var map: some View {
        RouteMap(
            board: table.board, player: me, airline: company,
            selected: line.id, select: { selection = $0 },
            showCity: { city in
                airport = city
                panel = .markets
            })
    }

    private var legend: some View {
        HStack(spacing: 8) {
            Image(systemName: "6.circle").font(.label(19))
            Text("Passengers")
            Spacer()
            Image(systemName: "airplane")
            Text("Solid lines fly")
            Spacer()
            Text("Game \(table.id)").monospaced()
        }
        .font(.label(14)).foregroundStyle(Color.mutedInk)
        .padding(.horizontal, 6)
    }

    private var standings: some View {
        Button {
            panel = .scores
        } label: {
            HStack(spacing: 5) {
                ForEach(table.board.airlines.indices, id: \.self) { seat in
                    let airline = table.board.airlines[seat]
                    VStack(spacing: 2) {
                        HStack(spacing: 2) {
                            Text("P\(seat + 1) \(airline.home.code)")
                            if table.locked[seat] { Image(systemName: "checkmark") }
                        }
                        .font(.label(12))
                        Text("$\(airline.assets)").font(.label(16))
                    }
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(seat == me ? Color.white : Color.airline(seat))
                    .background(seat == me ? Color.airline(seat) : Color.card, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.airline(seat).opacity(0.32)) }
                }
                Image(systemName: "chart.bar.fill").font(.label(18)).foregroundStyle(Color.pine)
                    .frame(width: 30)
            }
        }
        .buttonStyle(Press())
        .accessibilityLabel("Standings and last round")
        .accessibilityIdentifier("Standings")
        .keyboardShortcut("i", modifiers: .command)
    }

    @ViewBuilder private func controls(compact: Bool, wide: Bool, short: Bool) -> some View {
        VStack(spacing: compact ? 8 : wide ? 18 : 12) {
            if table.connected {
                if !room.note.isEmpty { Notice(text: room.note) }
                if short {
                    HStack {
                        Text("P\(me + 1) \(original.home.code)").foregroundStyle(Color.airline(me))
                        Spacer()
                        Text("$\(company.cash) cash")
                        Spacer()
                        Text("\(company.idle) idle")
                        Spacer()
                        Text("\(canEdit ? points : 0)/2 actions")
                    }
                    .font(.label(14)).lineLimit(1).minimumScaleFactor(0.84)
                    .padding(.horizontal, 5)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("Airline resources")
                } else {
                    resources(wide: wide)
                }
                marketCard(compact: compact, wide: wide)
                if canEdit {
                    confirmation(compact: compact, wide: wide)
                } else {
                    let ready = table.locked.filter { $0 }.count
                    Label("Plan locked · \(ready)/\(room.count) ready", systemImage: "lock.fill")
                        .font(.label(18)).foregroundStyle(Color.pine)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.mint, in: .rect(cornerRadius: 15))
                        .accessibilityIdentifier("Locked plan")
                }
            } else {
                recovery
            }
            if wide {
                HStack {
                    Text("Tap a city to see its routes. Tap a number to select a market.")
                        .font(.callout).foregroundStyle(Color.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            }
        }
    }

    private func resources(wide: Bool) -> some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 3) {
                Text("P\(me + 1) · \(original.home.code)").foregroundStyle(Color.airline(me)).font(
                    .label(wide ? 20 : 16))
                if table.board.completed > 0 {
                    let net = table.board.reports[me].net
                    Text("Last \(signedMoney(net))").font(.label(13))
                        .foregroundStyle(net < 0 ? Color.airline(1) : Color.pine)
                } else {
                    Text("Your airline").font(.label(13)).foregroundStyle(Color.mutedInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            stat("Cash", "$\(company.cash)", wide)
            stat("Idle", "\(company.idle)/\(company.planes)", wide)
            stat("Actions", "\(canEdit ? points : 0)/2", wide)
        }
        .lineLimit(1).minimumScaleFactor(0.78)
        .padding(.horizontal, 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("Airline resources")
    }

    private func stat(_ label: String, _ value: String, _ wide: Bool) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.label(wide ? 23 : 18)).monospacedDigit()
            Text(label).font(.label(13)).foregroundStyle(Color.mutedInk)
        }
        .frame(maxWidth: .infinity)
    }

    private func marketCard(compact: Bool, wide: Bool) -> some View {
        let market = line
        let open = company.flights[market.id] > 0
        let order: RouteAction = open ? .add(market.id) : .open(market.id)
        let cost = company.openingFee(market)
        let rivals = table.board.airlines.indices.filter { $0 != me }.reduce(0) {
            $0 + table.board.airlines[$1].flights[market.id]
        }
        let details = "\(market.demand) passengers · Planes \(company.flights[market.id]) vs \(rivals)"
        return VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(market.a.name) – \(market.b.name)").font(.display(wide ? 23 : 19))
                        .lineLimit(1).minimumScaleFactor(0.70).accessibilityIdentifier("Chosen route")
                    Text(details).font(.label(13)).foregroundStyle(Color.mutedInk)
                        .lineLimit(1).minimumScaleFactor(0.76)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    airport = nil
                    panel = .markets
                } label: {
                    Image(systemName: "list.bullet").font(.label(20)).frame(width: 44, height: 44)
                        .background(Color.mint, in: .rect(cornerRadius: 12)).foregroundStyle(Color.pine)
                }
                .buttonStyle(Press()).accessibilityLabel("All routes").accessibilityIdentifier("All routes")
                .keyboardShortcut("l", modifiers: .command)
            }
            if canEdit {
                HStack(spacing: 7) {
                    control(
                        open ? "Add plane" : cost.map { "Open · $\($0)" } ?? "Out of reach",
                        id: open ? "Add plane" : "Open route", action: order, primary: true)
                    control("Buy plane · $5", id: "Buy plane", action: .buy, primary: false)
                    Button {
                        panel = .manage
                    } label: {
                        Image(systemName: "ellipsis").font(.label(21))
                            .frame(width: 46, height: 46)
                            .foregroundStyle(Color.pine)
                            .background(Color.mint, in: .rect(cornerRadius: 13))
                    }
                    .buttonStyle(Press()).accessibilityLabel("Manage airline")
                    .accessibilityIdentifier("Manage airline")
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                }
                if wide, points > 0, let hint = hint(order, cost: cost) {
                    Text(hint).font(.system(size: 14)).foregroundStyle(Color.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(compact ? 10 : 14)
        .background(Color.card, in: .rect(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Color.edge) }
    }

    private func hint(_ action: RouteAction, cost: Int?) -> String? {
        if cost == nil { return "Reach either city first. Open the list to find routes from your airports." }
        if company.flights[line.id] == 3 { return "Three planes is the limit. Try a different route." }
        if company.idle == 0 { return "Buy a plane or use ••• to move one." }
        if company.cost(action) == nil { return "You need more cash to open this route." }
        return nil
    }

    private func control(_ title: String, id: String, action: RouteAction, primary: Bool) -> some View {
        let enabled = points >= action.points && company.cost(action) != nil
        return Button {
            add(action)
        } label: {
            Text(title).font(.label(16)).lineLimit(1).minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(!enabled ? Color.mutedInk : primary ? Color.card : Color.pine)
                .background(
                    !enabled ? Color.ink.opacity(0.065) : primary ? Color.pine : Color.mint, in: .rect(cornerRadius: 13)
                )
        }
        .buttonStyle(Press()).accessibilityIdentifier(id).disabled(!enabled)
    }

    private func add(_ order: RouteAction) {
        guard canEdit, order.points <= points, company.cost(order) != nil else { return }
        draft.append(order)
    }

    private func confirmation(compact: Bool, wide: Bool) -> some View {
        let order: RouteAction = company.flights[line.id] > 0 ? .add(line.id) : .open(line.id)
        let tip = wide ? nil : hint(order, cost: company.openingFee(line))
        let instruction = tip ?? "Tap a number to choose a route"
        return VStack(spacing: compact ? 4 : 8) {
            Text(draft.isEmpty ? instruction : draft.map(\.caption).joined(separator: "  ·  "))
                .font(.label(14)).foregroundStyle(Color.mutedInk)
                .minimumScaleFactor(0.8).lineLimit(2)
                .accessibilityIdentifier("Draft orders")
            HStack(spacing: 8) {
                Button {
                    if !draft.isEmpty { draft.removeLast() }
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward").font(.label(16))
                        .frame(width: 104, height: 48)
                        .foregroundStyle(draft.isEmpty ? Color.mutedInk : Color.pine)
                        .background(Color.card, in: .rect(cornerRadius: 15))
                }
                .buttonStyle(Press()).disabled(draft.isEmpty)
                .accessibilityIdentifier("Undo").keyboardShortcut("z", modifiers: .command)
                ActionButton(title: "Lock plan", symbol: "checkmark.circle.fill") {
                    if points > 0 { confirmSkip = true } else { submit() }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .confirmationDialog(
                    "Leave \(points) unused action\(points == 1 ? "" : "s")?", isPresented: $confirmSkip,
                    titleVisibility: .visible
                ) {
                    Button("Lock anyway") { submit() }
                }
            }
        }
    }

    private func submit() {
        guard let turn = table.turn, canEdit else { return }
        game.send(.plan(turn, draft))
    }

    @ViewBuilder private var recovery: some View {
        let paused = room.nearby?.state == .paused
        let syncing = room.nearby?.state == .synchronizing
        VStack(spacing: 10) {
            Text(paused ? "Game paused" : syncing ? "Checking plans…" : "Reconnecting…")
                .font(.display(22))
            if !room.note.isEmpty { Notice(text: room.note) }
            if !room.waiting.isEmpty {
                let seats = room.waiting.map { "P\($0 + 1)" }.joined(separator: ", ")
                Text("Waiting for \(seats). Keep AeroRoute open on each device.")
                    .font(.label(15)).foregroundStyle(Color.mutedInk).multilineTextAlignment(.center)
            }
            if paused {
                ActionButton(title: "Reconnect", symbol: "arrow.clockwise") { game.send(.reconnect) }
            } else if !syncing {
                ActionButton(title: "Pause", primary: false) { game.send(.pause) }
            }
        }
    }
}

extension RouteAction {
    fileprivate var caption: String {
        switch self {
        case .open(let i): "Open " + RouteLine.all[i].label
        case .buy: "Buy plane"
        case .add(let i): "+1 " + RouteLine.all[i].label
        case .move(let i, let j):
            j.map { "Move to " + RouteLine.all[$0].label } ?? "Park from " + RouteLine.all[i].label
        case .close(let i): "Close " + RouteLine.all[i].label
        case .hub(let city): "Hub at " + city.code
        }
    }
}

func signedMoney(_ value: Int) -> String {
    (value < 0 ? "−" : "+") + "$\(abs(value))"
}
