import SwiftUI

struct FleetView: View {
    @Environment(Game.self) private var game
    let table: FleetTable
    let lobby: Nearby
    let note: String
    @State private var selected = 0
    @State private var target: Int?
    @State private var showMine = false
    @State private var placementHint = ""

    private var sea: FleetSea { table.sea }
    private var placing: Bool { !table.locked }
    private var waiting: Bool { table.locked && !sea.ready }
    private var linked: Bool { lobby.state == .connected }
    private var canPlace: Bool { placing && table.playable }
    private var myMap: Bool { placing || showMine }
    private var visibleLayout: FleetLayout? { myMap ? table.layout : table.opponent }
    private var visibleShots: [FleetShot] {
        sea.shots.filter { $0.shooter == (myMap ? table.us.other : table.us) }
    }
    private var aim: Int? {
        guard let target, table.canAim, !myMap, sea.canFire(target) else { return nil }
        return target
    }

    private var heading: String {
        switch lobby.state {
        case .reconnecting: return "Reconnecting…"
        case .synchronizing: return "Checking shots…"
        case .offered: return "Rematch?"
        case .paused where !table.finished: return "Game paused"
        default: break
        }
        if table.finished { return sea.winner == table.us ? "Victory" : "Defeat" }
        if placing { return "Hide your fleet" }
        if waiting { return "Fleet locked" }
        if sea.winner != nil { return "Checking fleets…" }
        if sea.target != nil { return sea.turn == table.us ? "Incoming shot" : "Shot away" }
        return sea.turn == table.us ? "Your turn" : "Opponent’s turn"
    }

    private var detail: String {
        if lobby.state == .reconnecting { return "Open Fleet Duel \(table.id) on both devices." }
        if table.finished {
            return
                "Your hits \(sea.hits(table.us))   Their hits \(sea.hits(table.us.other))   ·   \(sea.shots.count) shots"
        }
        if !note.isEmpty { return note }
        if !linked { return "Both players need to open game \(table.id)." }
        if placing { return placementHint.isEmpty ? "Drag a ship or select it and tap open water." : placementHint }
        if waiting { return "Waiting for the other player to get ready." }
        if sea.winner != nil { return "Verifying both starting positions." }
        if let target, let previous = visibleShots.first(where: { $0.square == target }) {
            let hint = previous.reading == .ripple ? " · A ship is one square away" : ""
            return "\(FleetLayout.coordinate(target)) · \(previous.description)\(hint)"
        }
        if let shot = sea.shots.last {
            let actor = shot.shooter == table.us ? "You" : "Opponent"
            let location = FleetLayout.coordinate(shot.square)
            return "\(actor) · \(location) · \(shot.description)"
        }
        return sea.turn == table.us ? "Choose a square, then tap Fire." : "The other player fires first."
    }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 675
            let gap: CGFloat = compact ? 8 : 14
            let titleHeight: CGFloat = !note.isEmpty ? 78 : compact ? 53 : 59
            let barHeight: CGFloat = compact ? 53 : 60
            let occupied = 44 + titleHeight + barHeight + 48 + 24 + gap * 5 + 12
            let width = min(geo.size.width - 24, max(206, geo.size.height - occupied), 500)
            let controls = min(geo.size.width - 28, max(width, 346))
            VStack(spacing: gap) {
                Header(title: "Fleet Duel · \(table.id)", help: true)
                    .frame(width: controls, height: 44)
                VStack(spacing: 3) {
                    Text(heading).font(.display(compact ? 23 : 27))
                    Text(detail).font(.system(size: compact ? 14 : 15, weight: .medium))
                        .foregroundStyle(placementHint.isEmpty && note.isEmpty ? Color.mutedInk : Color(hex: 0x9C421A))
                        .lineLimit(note.isEmpty ? 1 : 3).minimumScaleFactor(0.75)
                        .multilineTextAlignment(.center)
                }
                .frame(width: controls, height: titleHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("Fleet status")
                .accessibilityLabel("\(heading). \(detail)")
                Group {
                    if placing { selector } else { charts }
                }
                .frame(width: controls, height: barHeight)
                FleetGrid(
                    width: width, layout: visibleLayout, selectedShip: placing ? selected : nil,
                    shots: visibleShots, target: myMap ? nil : target ?? (sea.turn != table.us ? sea.target : nil),
                    interactive: canPlace || (!myMap && table.canAim), tap: tap,
                    dropShip: { index, placement in
                        selected = index
                        move(placement)
                    }
                )
                .overlay {
                    if waiting && !showMine {
                        Label("Fleet hidden", systemImage: "lock.fill")
                            .font(.label(18)).foregroundStyle(Color.paper)
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(Color.ink.opacity(0.87), in: .capsule)
                    }
                }
                controlsRow.frame(width: controls, height: 48)
                receipt.frame(width: controls, height: 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: table.position) { target = nil }
        .onChange(of: lobby.state) {
            target = nil
            if !linked {
                showMine = false
                placementHint = ""
            }
        }
        .onChange(of: table.finished) { showMine = false }
        #if os(iOS)
            .sensoryFeedback(trigger: sea.shots.count) { _, _ in
                guard let shot = sea.shots.last else { return nil }
                if shot.sunk { return shot.shooter == table.us ? .success : .warning }
                if case .hit = shot.reading { return .impact(weight: .medium) }
                return .selection
            }
        #endif
    }

    private var selector: some View {
        HStack(spacing: 7) {
            ForEach(table.layout.ships.indices, id: \.self) { index in
                let length = table.layout.ships[index].length
                let title = FleetLayout.name(length)
                Button {
                    selected = index
                    placementHint = ""
                } label: {
                    VStack(spacing: 4) {
                        Vessel(length: length).frame(width: CGFloat(length) * 16, height: 14)
                        Text(title).font(.label(14))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(index == selected ? Color.mint : Color.card, in: .rect(cornerRadius: 13))
                    .overlay {
                        RoundedRectangle(cornerRadius: 13).strokeBorder(
                            index == selected ? Color.pine : Color.edge, lineWidth: index == selected ? 2 : 1)
                    }
                }
                .buttonStyle(Press())
                .accessibilityIdentifier(title)
                .accessibilityLabel("\(title), \(length) squares")
                .accessibilityAddTraits(selected == index ? .isSelected : [])
                .disabled(!canPlace)
            }
        }
    }

    private var charts: some View {
        HStack(spacing: 8) {
            chartButton("Targets", mine: false, icon: "scope")
            chartButton("My fleet", mine: true, icon: "ferry.fill")
        }
    }

    private func chartButton(_ title: String, mine: Bool, icon: String) -> some View {
        let active = showMine == mine
        let shooter = mine ? table.us.other : table.us
        let hits = sea.hits(shooter)
        let caption = mine ? "\(9-hits) of 9 intact" : "\(hits) of 9 hits"
        return Button {
            showMine = mine
            target = nil
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 21, weight: .semibold))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.label(16))
                    Text(caption).font(.system(size: 13, weight: .medium)).monospacedDigit()
                        .foregroundStyle(active ? Color.paper.opacity(0.86) : Color.mutedInk)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.82)
            .foregroundStyle(active ? Color.card : Color.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(active ? Color.ink : Color.card, in: .rect(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(Color.edge) }
        }.buttonStyle(Press())
            .accessibilityIdentifier(title)
            .accessibilityLabel("\(title), \(caption)")
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private var controlsRow: some View {
        HStack(spacing: 8) {
            switch lobby.state {
            case .paused:
                ActionButton(title: "Reconnect", symbol: "arrow.clockwise") { game.send(.reconnect) }
            case .reconnecting, .synchronizing:
                ActionButton(title: "Stop searching", primary: false) { game.send(.pause) }
            case .offered:
                ActionButton(title: "Decline", primary: false) { game.send(.declineRematch) }
                ActionButton(title: "Accept rematch") { game.send(.rematch) }
            case .offering:
                Text("Rematch requested…").font(.label(17)).foregroundStyle(Color.pine)
            default:
                if table.finished {
                    ActionButton(title: "Rematch", symbol: "arrow.clockwise") { game.send(.rematch) }
                        .keyboardShortcut("r", modifiers: .command)
                } else if placing {
                    ActionButton(title: "Shuffle", symbol: "shuffle", primary: false) { move(.shuffled()) }
                        .keyboardShortcut("s", modifiers: [])
                    ActionButton(title: "Rotate", symbol: "rotate.right", primary: false) {
                        move(table.layout.rotated(selected))
                    }
                    .keyboardShortcut("r", modifiers: [])
                    ActionButton(title: "Ready", symbol: "checkmark") {
                        placementHint = ""
                        game.send(.lockFleet(table.position.id))
                    }
                } else if showMine && !waiting {
                    ActionButton(title: "Back to targets", symbol: "scope") { showMine = false }
                } else if table.canAim {
                    let name = aim.map { "Fire at " + FleetLayout.coordinate($0) } ?? "Select a target"
                    ActionButton(title: name, symbol: "scope") {
                        if let aim { game.send(.fire(table.position, aim)) }
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(aim == nil).opacity(aim == nil ? 0.65 : 1)
                } else if waiting {
                    ActionButton(
                        title: showMine ? "Hide my fleet" : "Check my fleet",
                        symbol: showMine ? "eye.slash" : "eye", primary: false
                    ) { showMine.toggle() }
                } else {
                    FleetLegend()
                }
            }
        }
    }

    private var receipt: some View {
        HStack(spacing: 5) {
            if !linked && lobby.state == .paused && table.finished {
                Label("Saved", systemImage: "checkmark.circle")
            } else if linked {
                Label("Connected", systemImage: "checkmark.circle.fill")
            } else {
                Text(lobby.state == .paused ? "Paused" : "Fleet Duel")
            }
            Spacer(minLength: 2)
            Text(
                placing
                    ? (table.us == .black ? "You fire first" : "They fire first")
                    : "\(sea.shots.count) shots · \(table.digest)"
            )
            .font(.system(size: 13, weight: .medium, design: .monospaced))
        }
        .font(.label(14)).foregroundStyle(Color.mutedInk)
        .lineLimit(1).minimumScaleFactor(0.76)
    }

    private func tap(_ square: Int) {
        if canPlace {
            if let index = table.layout.ship(at: square) {
                if selected == index {
                    move(table.layout.rotated(index))
                } else {
                    selected = index
                    placementHint = ""
                }
            } else {
                move(table.layout.placing(selected, at: square, vertical: table.layout.ships[selected].vertical))
            }
        } else if !myMap && table.canAim {
            // Selecting a previous shot reviews its result and disarms Fire.
            target = square
        }
    }

    private func move(_ next: FleetLayout?) {
        guard canPlace else { return }
        guard let next else {
            placementHint = "Ships can’t overlap. Try another square."
            return
        }
        placementHint = ""
        game.send(.arrange(table.position.id, next))
    }
}
