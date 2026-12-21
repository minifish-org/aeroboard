import SwiftUI

struct RouteView: View {
    let room: RouteScreen
    let table: RouteTable
    @State private var acceptedTurn: RouteTurn?
    @State private var reveal: Int?
    @State private var showPlanes = false

    var body: some View {
        contents
            .onChange(of: table.board.completed) { previous, current in
                if !table.local, current == previous + 1, !table.board.lastFlights.isEmpty {
                    showPlanes = true
                    reveal = current
                }
            }
            .task(id: reveal) {
                guard reveal != nil else { return }
                do {
                    // Uncover interactive market numbers promptly. The fare
                    // summary stays readable after the planes have landed.
                    try await Task.sleep(for: .milliseconds(1250))
                    showPlanes = false
                    try await Task.sleep(for: .milliseconds(2550))
                } catch { return }
                reveal = nil
            }
    }

    @ViewBuilder private var contents: some View {
        if table.finished {
            RouteResults(room: room, table: table)
        } else if table.local, let turn = table.turn, turn.seat == 0, acceptedTurn != turn,
            !table.board.lastFlights.isEmpty
        {
            RoundHandoff(board: table.board) { acceptedTurn = turn }
        } else if table.local, let turn = table.turn, acceptedTurn != turn,
            turn.seat != 0 || table.board.completed > 0
        {
            handoff(turn)
        } else {
            RouteDesk(room: room, table: table, revealing: reveal == table.board.completed, showPlanes: showPlanes)
                .id(table.board.completed * 4 + table.player)
        }
    }

    private func handoff(_ turn: RouteTurn) -> some View {
        let company = table.board.airlines[turn.seat]
        return VStack(spacing: 20) {
            Header(title: String(localized: "AeroRoute"))
            Spacer()
            Image(systemName: "airplane.departure").font(.system(size: 54, weight: .medium))
                .foregroundStyle(Color.airline(turn.seat))
            Text("Pass to P\(turn.seat + 1)").font(.display(31))
                .accessibilityIdentifier("Pass player")
            Text(
                table.board.classic
                    ? String(localized: "\(company.home.name) · Round \(turn.position.seq + 1) of 15")
                    : String(localized: "Round \(turn.position.seq + 1) · \(table.board.waiting) waiting")
            )
            .font(.label(19)).foregroundStyle(Color.airline(turn.seat))
            Text("Take the device before starting your turn. Choices stay private until everyone has played.")
                .multilineTextAlignment(.center).foregroundStyle(Color.mutedInk)
            ActionButton(title: String(localized: "Start turn"), symbol: "arrow.right") { acceptedTurn = turn }
                .keyboardShortcut(.defaultAction)
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: 450)
    }
}

private enum RoutePanel: Hashable, Identifiable {
    case markets(RouteCity?)
    case manage, scores, guide
    var id: Self { self }
    var title: String {
        switch self {
        case .markets: String(localized: "Routes")
        case .manage: String(localized: "Manage airline")
        case .scores: String(localized: "Standings")
        case .guide: String(localized: "How to play")
        }
    }
}

/// Selection stays on this device. A turn token binds a tap to one settled
/// position and one player, even across handoff, resize and recovery.
private struct RouteDesk: View {
    @Environment(Game.self) private var game
    let room: RouteScreen
    let table: RouteTable
    let revealing, showPlanes: Bool
    @State private var selection: Int?
    @State private var draft: [RouteAction] = []
    @State private var confirmSkip = false
    @State private var panel: RoutePanel?

    private var me: Int { table.player }
    private var original: Airline { table.board.airlines[me] }

    private var line: RouteLine {
        if let selection { return RouteLine.all[selection] }
        if !table.board.classic {
            if case .fly(let index) = table.lockedOrders?.first { return RouteLine.all[index] }
            if !table.board.lastMoves.isEmpty, case .fly(let index) = table.board.lastMoves[me],
                table.board.offer(RouteLine.all[index], for: me).available
            {
                return RouteLine.all[index]
            }
            let bangkok = RouteLine.all[8]
            if table.board.completed == 0 { return bangkok }
            return RouteLine.all.first { line in
                let offer = table.board.offer(line, for: me)
                return offer.available && offer.missing.count < 2
            } ?? RouteLine.all.first { !table.board.market($0).full } ?? bangkok
        }
        if let first = RouteLine.all.first(where: { original.flights[$0.id] > 0 }) { return first }
        return RouteLine.all.first { original.openingFee($0) != nil } ?? RouteLine.all[0]
    }
    private var canEdit: Bool { table.connected && table.turn != nil }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let wide = size.width >= 806 && size.width > size.height
            let compact = size.height < 740
            let short = size.height < 610
            let gap: CGFloat = short ? 3 : compact ? 6 : 10
            let inset: CGFloat = wide ? 24 : compact ? 12 : 16
            let width = min(size.width - inset * 2, wide ? min(1220, size.height * 1.95) : 680)
            let desk = VStack(spacing: gap) {
                toolbar(short: short)
                if wide {
                    let side = min(435, max(320, width * 0.39))
                    let chart = width - side - 22
                    HStack(alignment: .center, spacing: 22) {
                        VStack(spacing: 12) {
                            standings(short: false)
                            map.frame(height: min(chart, max(280, size.height - 204)))
                            legend
                        }
                        .frame(width: chart)
                        controls(compact: short, wide: true, short: false).frame(width: side)
                    }
                } else {
                    standings(short: short)
                    // Reserve space for the actions first. Only the map stretches.
                    map.frame(minHeight: 180, idealHeight: 180, maxHeight: width * 0.93)
                        .layoutPriority(-1)
                    controls(compact: compact, wide: false, short: short)
                }
            }
            .frame(width: width)
            .padding(.vertical, compact ? 3 : 8)
            ViewThatFits(in: .vertical) {
                desk
                ScrollView { desk }.scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .center : .top)
        }
        .sheet(item: $panel) { panel in
            RouteSheet(title: panel.title) {
                switch panel {
                case .guide:
                    SoundToggle()
                    if table.board.classic { ClassicGuide() } else { RouteGuide() }
                case .scores: RouteStandings(table: table)
                case .markets(let airport):
                    if table.board.classic {
                        RouteMarkets(
                            board: table.board, me: me, company: company, airport: airport, current: line.id,
                            select: select)
                    } else {
                        MarketList(table: table, airport: airport, current: line.id, select: select)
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

    private func select(_ index: Int) {
        selection = index
        panel = nil
    }

    private func toolbar(short: Bool) -> some View {
        HStack(spacing: 0) {
            Button {
                game.back()
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: short ? 36 : 44)
            }
            .accessibilityLabel("Back").accessibilityIdentifier("Back")
            .keyboardShortcut(.cancelAction)
            HStack(spacing: 5) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 25))
                VStack(alignment: .leading, spacing: 0) {
                    Text("You · P\(me + 1)").font(.label(18))
                    Text(
                        table.board.classic
                            ? "\(original.home.name) (\(original.home.code))"
                            : table.local
                                ? String(localized: "AeroRoute") : String(localized: "AeroRoute · \(table.id)")
                    )
                    .font(.label(13))
                }
            }
            .foregroundStyle(Color.airline(me))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("Your airline")
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                if table.board.classic {
                    Text("Classic").font(.display(18))
                    Text("Round \(min(table.board.completed + 1, 15))/15").font(.label(13))
                } else {
                    Label("\(table.board.waiting) waiting", systemImage: "person.2.fill")
                        .font(.label(18)).monospacedDigit().accessibilityIdentifier("Waiting passengers")
                    Text("Round \(table.board.completed + (table.board.finished ? 0 : 1))")
                        .font(.label(13)).foregroundStyle(Color.mutedInk)
                        .accessibilityIdentifier("Route round")
                }
            }
            .foregroundStyle(Color.ink)
            Button {
                panel = .guide
            } label: {
                Image(systemName: "questionmark.circle").frame(width: 44, height: short ? 36 : 44)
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
            showCity: { panel = .markets($0) }
        )
        .overlay {
            if revealing && showPlanes {
                FlightPaths(board: table.board)
                    .allowsHitTesting(false)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 8) {
            if table.board.classic {
                Label("Passengers", systemImage: "6.circle")
                Spacer()
                Label("Solid lines fly", systemImage: "airplane")
                Spacer()
                Text("Game \(table.id)").monospaced()
            } else {
                Label("Waiting", systemImage: "3.circle")
                Spacer()
                Label("All seated", systemImage: "checkmark.circle.fill")
                Spacer()
                Label("Your airport", systemImage: "building.2.fill")
            }
        }
        .font(.label(14)).foregroundStyle(Color.mutedInk)
        .padding(.horizontal, 6)
    }

    private func standings(short: Bool) -> some View {
        Button {
            panel = .scores
        } label: {
            HStack(spacing: 5) {
                ForEach(table.board.airlines.indices, id: \.self) { seat in
                    let airline = table.board.airlines[seat]
                    let axis = short ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 2))
                    axis {
                        HStack(spacing: 2) {
                            if short {
                                Text(seat == me ? String(localized: "You") : "P\(seat + 1)")
                            } else {
                                Text(
                                    seat == me
                                        ? String(localized: "You · P\(me + 1)")
                                        : "P\(seat + 1)" + (table.board.classic ? " \(airline.home.code)" : ""))
                            }
                            if table.locked[seat] { Image(systemName: "checkmark") }
                        }
                        .font(.label(12))
                        Text(
                            table.board.scores[seat].description
                                + (table.board.classic && !short ? String(localized: " assets") : "")
                        )
                        .font(.label(16)).monospacedDigit()
                        if !short, !table.board.changes.isEmpty {
                            Text(table.board.changes[seat].signed).font(.label(12)).monospacedDigit()
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .frame(maxWidth: .infinity, minHeight: short ? 38 : table.board.classic ? 46 : 60)
                    .foregroundStyle(seat == me ? Color.white : Color.airline(seat))
                    .background(seat == me ? Color.airline(seat) : Color.card, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.airline(seat).opacity(0.32)) }
                }
                Image(systemName: "chart.bar.fill").font(.label(18)).foregroundStyle(Color.pine)
                    .frame(width: 30)
            }
        }
        .buttonStyle(Press())
        .accessibilityLabel(
            "Standings and last round. You are P\(me + 1), score \(table.board.scores[me].description)"
        )
        .accessibilityIdentifier("Standings")
        .keyboardShortcut("i", modifiers: .command)
    }

    @ViewBuilder private func controls(compact: Bool, wide: Bool, short: Bool) -> some View {
        if !table.connected {
            recovery
        } else if table.board.classic {
            classicControls(compact: compact, wide: wide, short: short)
        } else {
            FlightControls(
                room: room, table: table, line: line, compact: compact, wide: wide, revealing: revealing,
                openList: { panel = .markets(nil) },
                sendPlane: { turn in
                    // A keyboard shortcut can outlive the rendered route card.
                    // Resolve the current selection at the instant of submission.
                    game.send(.plan(turn, [.fly(line.id)]))
                })
        }
    }

    @ViewBuilder private var recovery: some View {
        let paused = room.nearby?.state == .paused
        let syncing = room.nearby?.state == .synchronizing
        VStack(spacing: 10) {
            Text(
                paused
                    ? String(localized: "Game paused")
                    : syncing ? String(localized: "Checking plans…") : String(localized: "Reconnecting…")
            )
            .font(.display(22))
            if !room.note.isEmpty { Notice(text: room.note) }
            if !room.waiting.isEmpty {
                let seats = room.waiting.map { "P\($0 + 1)" }.joined(separator: ", ")
                Text("Waiting for \(seats). Keep AeroRoute open on each device.")
                    .font(.label(15)).foregroundStyle(Color.mutedInk).multilineTextAlignment(.center)
            }
            if paused {
                ActionButton(title: String(localized: "Reconnect"), symbol: "arrow.clockwise") { game.send(.reconnect) }
            } else if !syncing {
                ActionButton(title: String(localized: "Pause"), primary: false) { game.send(.pause) }
            }
        }
    }
}

// Only games saved with rules 1 have an editable, two-action draft.
extension RouteDesk {
    private var company: Airline {
        guard table.board.classic else { return original }
        return (try? original.planning(table.lockedOrders ?? draft)) ?? original
    }
    private var points: Int { 2 - draft.reduce(0) { $0 + $1.points } }

    @ViewBuilder func classicControls(compact: Bool, wide: Bool, short: Bool) -> some View {
        VStack(spacing: short ? 4 : compact ? 6 : wide ? 16 : 10) {
            let report = table.board.forecast(for: me, flying: company)
            let flight = report.lines[line.id]
            let order: RouteAction = flight.planes > 0 ? .add(line.id) : .open(line.id)
            let after = preview(order)
            if !room.note.isEmpty { Notice(text: room.note) }
            if short {
                HStack {
                    Text("$\(company.cash) cash")
                    Spacer()
                    Text("\(company.planes - company.idle) flying")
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
            marketCard(flight, after: after, order: order, compact: compact, short: short)
            if canEdit {
                confirmation(report, after: after, compact: compact, short: short)
            } else {
                let ready = table.locked.filter { $0 }.count
                Label("Plan locked · \(ready)/\(room.count) ready", systemImage: "lock.fill")
                    .font(.label(18)).foregroundStyle(Color.pine)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Color.mint, in: .rect(cornerRadius: 15))
                    .accessibilityIdentifier("Locked plan")
            }
            if wide {
                HStack {
                    Text("Finish round 15 with the most assets. Tap the scores to see what counts.")
                        .font(.callout).foregroundStyle(Color.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
            }
        }
    }

    private func resources(wide: Bool) -> some View {
        HStack(spacing: 5) {
            stat(String(localized: "Cash"), "$\(company.cash)", wide)
            stat(String(localized: "Flying"), "\(company.planes - company.idle)", wide)
            stat(String(localized: "Idle planes"), "\(company.idle)", wide)
            stat(String(localized: "Actions left"), "\(canEdit ? points : 0)/2", wide)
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

    private func preview(_ order: RouteAction) -> RouteEarnings? {
        guard canEdit, points > 0, let next = try? company.planning([order]) else { return nil }
        return table.board.forecast(for: me, flying: next).lines[line.id]
    }

    private func marketCard(
        _ flight: RouteEarnings, after: RouteEarnings?, order: RouteAction, compact: Bool, short: Bool
    ) -> some View {
        let market = line
        let open = flight.planes > 0
        let cost = company.openingFee(market)
        let rivals = rivalPlanes
        let competition = rivals == 0 ? String(localized: "No rivals") : String(localized: "Rival planes \(rivals)")
        return VStack(alignment: .leading, spacing: short ? 3 : compact ? 6 : 9) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(market.a.name) – \(market.b.name)").font(.display(compact ? 18 : 21))
                        .lineLimit(1).minimumScaleFactor(0.70).accessibilityIdentifier("Chosen route")
                    Text("\(market.demand) passengers per round · \(competition)").font(.label(13)).foregroundStyle(
                        Color.mutedInk
                    )
                    .lineLimit(1).minimumScaleFactor(0.76)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    panel = .markets(nil)
                } label: {
                    Image(systemName: "list.bullet").font(.label(20)).frame(width: 44, height: short ? 38 : 44)
                        .background(Color.mint, in: .rect(cornerRadius: 12)).foregroundStyle(Color.pine)
                }
                .buttonStyle(Press()).accessibilityLabel("All routes").accessibilityIdentifier("All routes")
                .keyboardShortcut("l", modifiers: .command)
            }
            if let estimate = open ? flight : after {
                RouteReceipt(flight: estimate, opening: !open, compact: compact)
            } else {
                Label("No flight planned here", systemImage: "airplane")
                    .font(.label(15)).foregroundStyle(Color.mutedInk)
                    .frame(maxWidth: .infinity, minHeight: compact ? 67 : 85)
                    .background(Color.mint.opacity(0.55), in: .rect(cornerRadius: 12))
            }
            if canEdit {
                HStack(spacing: 7) {
                    control(
                        open
                            ? String(localized: "Add plane")
                            : cost.map { String(localized: "Open · $\($0)") } ?? String(localized: "Out of reach"),
                        detail: actionDetail(flight, after: after),
                        id: open ? "Add plane" : "Open route", action: order, primary: true)
                    control(
                        String(localized: "Buy plane · $\(Airline.planePrice)"),
                        detail: finalRound && points == 1
                            ? String(localized: "Idle · −$\(idleLoss) assets") : String(localized: "Starts idle"),
                        id: "Buy plane", action: .buy, primary: false)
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
            }
        }
        .padding(short ? 6 : compact ? 9 : 12)
        .background(Color.card, in: .rect(cornerRadius: 19))
        .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Color.edge) }
    }

    private var finalRound: Bool { table.board.completed == RouteBoard.classicRounds - 1 }
    private var idleLoss: Int { Airline.planePrice - Airline.planeValue }
    private var rivalPlanes: Int {
        table.board.airlines.indices.filter { $0 != me }.reduce(0) {
            $0 + table.board.airlines[$1].flights[line.id]
        }
    }

    private func actionDetail(_ flight: RouteEarnings, after: RouteEarnings?) -> String {
        if points == 0 { return String(localized: "No actions left") }
        if company.openingFee(line) == nil { return String(localized: "Connect first") }
        if flight.planes == 3 { return String(localized: "3-plane limit") }
        if company.idle == 0 { return String(localized: "No idle planes") }
        guard let after else { return String(localized: "Need more cash") }
        if flight.planes == 0 { return String(localized: "Fly 1 idle plane") }
        return String(localized: "Profit \(signedMoney(flight.profit)) → \(signedMoney(after.profit))")
    }

    private func tip(_ flight: RouteEarnings, after: RouteEarnings?) -> String {
        if finalRound, points == 0, draft.last == .buy {
            return String(localized: "This plane stays idle. Undo to save $\(idleLoss).")
        }
        if finalRound, points == 1, company.cost(.buy) != nil {
            return String(localized: "Last round. A $\(Airline.planePrice) plane ends worth $\(Airline.planeValue).")
        }
        if draft.last == .buy {
            return points == 0
                ? String(localized: "The new plane can fly next round.")
                : String(localized: "Use Open or Add plane to put it to work.")
        }
        if case .add(let i) = draft.last, i == line.id, flight.seats - flight.tickets >= RouteEarnings.seatsPerPlane {
            return String(localized: "A plane is flying empty. Try Undo.")
        }
        if rivalPlanes > 0, let estimate = flight.planes > 0 ? flight : after {
            return String(localized: "If rivals stay, you sell \(estimate.direct) of \(line.demand) direct tickets.")
        }
        if points == 0 { return String(localized: "Estimates can change when other players lock.") }
        if company.openingFee(line) == nil {
            return String(localized: "Reach one of these cities first. Tap the route list.")
        }
        if flight.planes == 3 { return String(localized: "Three planes here. Pick another route or move one.") }
        if company.idle == 0 { return String(localized: "Buy an idle plane or move one with •••.") }
        guard let after else { return String(localized: "Pick a cheaper route or save cash this round.") }
        if flight.planes == 0 {
            return String(localized: "Pay once to open. Your plane flies every round.")
        }
        if after.profit < flight.profit { return String(localized: "An extra plane lowers profit on this route.") }
        if after.profit == flight.profit { return String(localized: "Another plane here would earn no extra profit.") }
        if flight.connections > 0 { return String(localized: "Connecting passengers pay on both flights.") }
        if after.direct > flight.direct {
            let extra = after.direct - flight.direct
            return extra == 1
                ? String(localized: "Add a plane to carry one more passenger.")
                : String(localized: "Add a plane to carry \(extra) more passengers.")
        }
        return String(localized: "Try another plane or open a new route.")
    }

    private func control(_ title: String, detail: String, id: String, action: RouteAction, primary: Bool) -> some View {
        let enabled = points >= action.points && company.cost(action) != nil
        return Button {
            add(action)
        } label: {
            VStack(spacing: 1) {
                Text(title).font(.label(16))
                Text(detail).font(.label(12))
            }
            .lineLimit(1).minimumScaleFactor(0.75)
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

    private func confirmation(_ report: RouteReport, after: RouteEarnings?, compact: Bool, short: Bool) -> some View {
        let instruction =
            table.board.completed == 0
            ? String(localized: "Tap a number to choose a route.")
            : String(localized: "Last round \(signedMoney(table.board.reports[me].net)) · Use up to 2 actions.")
        let estimate =
            draft.isEmpty && company.routes == 0
            ? String(localized: "Skip both actions") : String(localized: "Est. $\(company.assets + report.net) assets")
        return VStack(spacing: compact ? 4 : 8) {
            VStack(spacing: 2) {
                Text(tip(report.lines[line.id], after: after))
                    .font(.label(14)).foregroundStyle(Color.ink)
                    .accessibilityIdentifier("Route tip")
                Text(draft.isEmpty ? instruction : draft.map(\.caption).joined(separator: "  ·  "))
                    .font(.label(13)).foregroundStyle(Color.mutedInk)
                    .accessibilityIdentifier("Draft orders")
            }
            .lineLimit(1).minimumScaleFactor(0.78)
            HStack(spacing: 8) {
                Button {
                    if !draft.isEmpty { draft.removeLast() }
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward").font(.label(16))
                        .frame(width: 104, height: short ? 42 : 48)
                        .foregroundStyle(draft.isEmpty ? Color.mutedInk : Color.pine)
                        .background(Color.card, in: .rect(cornerRadius: 15))
                }
                .buttonStyle(Press()).disabled(draft.isEmpty)
                .accessibilityIdentifier("Undo").keyboardShortcut("z", modifiers: .command)
                Button {
                    if points > 0 { confirmSkip = true } else { submit() }
                } label: {
                    VStack(spacing: 1) {
                        Label("Lock plan", systemImage: "checkmark.circle.fill").font(.label(16))
                        Text(estimate).font(.label(13)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, minHeight: short ? 42 : 48)
                    .foregroundStyle(Color.card)
                    .background(Color.pine, in: .rect(cornerRadius: 15))
                }
                .buttonStyle(Press())
                .accessibilityLabel("Lock plan")
                .accessibilityValue(estimate)
                .accessibilityIdentifier("Lock plan")
                .keyboardShortcut(.return, modifiers: .command)
                .confirmationDialog(
                    "End your turn with \(points) left?", isPresented: $confirmSkip,
                    titleVisibility: .visible
                ) {
                    Button("Lock anyway") { submit() }
                } message: {
                    Text("You can stop early. All your open routes will still fly this round.")
                }
            }
        }
    }

    private func submit() {
        guard let turn = table.turn, canEdit else { return }
        game.send(.plan(turn, draft))
    }

}
extension RouteAction {
    var caption: String {
        switch self {
        case .fly(let i): RouteLine.all[i].label
        case .pass: String(localized: "Pass")
        case .open(let i): String(localized: "Open ") + RouteLine.all[i].label
        case .buy: String(localized: "Buy plane")
        case .add(let i): "+1 " + RouteLine.all[i].label
        case .move(let i, let j):
            j.map { String(localized: "Move to ") + RouteLine.all[$0].label } ?? String(localized: "Park from ")
                + RouteLine.all[i].label
        case .close(let i): String(localized: "Close ") + RouteLine.all[i].label
        case .hub(let city): String(localized: "Hub at ") + city.code
        }
    }
}

func signedMoney(_ value: Int) -> String {
    (value < 0 ? "−" : "+") + "$\(abs(value))"
}
