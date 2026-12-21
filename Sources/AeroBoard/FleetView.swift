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
    private func shots(mine: Bool) -> [FleetShot] {
        sea.shots.filter { $0.shooter == (mine ? table.us.other : table.us) }
    }
    private var aim: Int? {
        guard let target, table.canAim, !myMap, sea.canFire(target) else { return nil }
        return target
    }

    private var heading: String {
        switch lobby.state {
        case .reconnecting: return String(localized: "Reconnecting…")
        case .synchronizing: return String(localized: "Checking shots…")
        case .offered: return String(localized: "Rematch?")
        case .paused where !table.finished: return String(localized: "Game paused")
        default: break
        }
        if table.finished { return sea.winner == table.us ? String(localized: "Victory") : String(localized: "Defeat") }
        if placing { return String(localized: "Hide your fleet") }
        if waiting { return String(localized: "Fleet locked") }
        if sea.winner != nil { return String(localized: "Checking fleets…") }
        if sea.target != nil {
            return sea.turn == table.us ? String(localized: "Incoming shot") : String(localized: "Shot away")
        }
        return sea.turn == table.us ? String(localized: "Your turn") : String(localized: "Opponent’s turn")
    }

    private var detail: String {
        if lobby.state == .reconnecting { return String(localized: "Open Fleet Duel \(table.id) on both devices.") }
        if table.finished {
            return
                String(
                    localized:
                        "Your hits \(sea.hits(table.us))   Their hits \(sea.hits(table.us.other))   ·   \(sea.shots.count) shots"
                )
        }
        if !note.isEmpty { return note }
        if !linked { return String(localized: "Both players need to open game \(table.id).") }
        if placing {
            return placementHint.isEmpty
                ? String(localized: "Drag a ship or select it and tap open water.") : placementHint
        }
        if waiting { return String(localized: "Waiting for the other player to get ready.") }
        if sea.winner != nil { return String(localized: "Verifying both starting positions.") }
        if let target, let previous = shots(mine: false).first(where: { $0.square == target }) {
            let hint = previous.reading == .ripple ? String(localized: " · A ship is one square away") : ""
            return "\(FleetLayout.coordinate(target)) · \(previous.description)\(hint)"
        }
        if let shot = sea.shots.last {
            let actor = shot.shooter == table.us ? String(localized: "You") : String(localized: "Opponent")
            let location = FleetLayout.coordinate(shot.square)
            return "\(actor) · \(location) · \(shot.description)"
        }
        return sea.turn == table.us
            ? String(localized: "Choose a square, then tap Fire.") : String(localized: "The other player fires first.")
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let paired = size.width >= 680 && size.width > size.height && size.height >= 490
            Group {
                if paired {
                    landscape(size)
                } else {
                    singleChart(size)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: paired) {
                // Keep a selected target across rotations. The second chart
                // is permanently visible in landscape, never a second input.
                if paired { showMine = false }
            }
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

    private var header: some View {
        Header(title: String(localized: "Fleet Duel · \(table.id)"), help: true).frame(height: 44)
    }

    private func status(compact: Bool) -> some View {
        VStack(spacing: 3) {
            Text(heading).font(.display(compact ? 23 : 27))
            Text(detail).font(.system(size: compact ? 14 : 15, weight: .medium))
                .foregroundStyle(placementHint.isEmpty && note.isEmpty ? Color.mutedInk : Color(hex: 0x9C421A))
                .lineLimit(note.isEmpty ? 1 : 3).minimumScaleFactor(0.75)
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("Fleet status")
        .accessibilityLabel("\(heading). \(detail)")
    }

    private func singleChart(_ size: CGSize) -> some View {
        let compact = size.height < 675
        let gap: CGFloat = compact ? 8 : 14
        let titleHeight: CGFloat = !note.isEmpty ? 78 : compact ? 53 : 59
        let barHeight: CGFloat = compact ? 53 : 60
        let occupied = 44 + titleHeight + barHeight + 48 + 24 + gap * 5 + 32
        let width = min(size.width - (size.width >= 600 ? 48 : 24), max(185, size.height - occupied), 860)
        let controls = min(size.width - 28, max(width, 346))
        return VStack(spacing: gap) {
            header
            status(compact: compact).frame(height: titleHeight)
            Group {
                if placing { selector } else { charts }
            }
            .frame(height: barHeight)
            grid(width: width, mine: myMap, paired: false)
                .overlay {
                    if waiting && !showMine {
                        Label("Fleet hidden", systemImage: "lock.fill")
                            .font(.label(18)).foregroundStyle(Color.paper)
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(Color.ink.opacity(0.87), in: .capsule)
                    }
                }
            controlsRow.frame(height: 48)
            receipt.frame(height: 44)
        }
        .frame(width: controls)
    }

    private func landscape(_ size: CGSize) -> some View {
        let compact = size.height < 710
        let gap: CGFloat = compact ? 8 : 12
        let gutter: CGFloat = size.width >= 1000 ? 32 : 20
        let titleHeight: CGFloat = !note.isEmpty ? 78 : compact ? 51 : 57
        let reserved = 44 + titleHeight + 36 + 56 + gap * 4 + 20
        let width = min((size.width - gutter - 40) / 2, size.height - reserved, 650)
        let column = min((size.width - gutter - 32) / 2, max(width, 316))
        return VStack(spacing: gap) {
            header
            status(compact: compact).frame(height: titleHeight)
            HStack(spacing: gutter) {
                chartTitle(mine: false).frame(width: column)
                chartTitle(mine: true).frame(width: column)
            }.frame(height: 36)
            HStack(spacing: gutter) {
                grid(width: width, mine: false, paired: true).frame(width: column)
                grid(width: width, mine: true, paired: true).frame(width: column)
            }
            HStack(spacing: gutter) {
                if placing {
                    selector.frame(width: column)
                    controlsRow.frame(width: column)
                } else {
                    if waiting && linked {
                        FleetLegend().frame(width: column)
                    } else {
                        controlsRow.frame(width: column)
                    }
                    receipt.frame(width: column)
                }
            }
            .frame(height: 56)
        }
        .frame(width: column * 2 + gutter)
    }

    private func chartTitle(mine: Bool) -> some View {
        let title = mine ? String(localized: "My fleet") : String(localized: "Targets")
        let caption =
            placing && !mine
            ? (table.us == .black ? String(localized: "You fire first") : String(localized: "They fire first"))
            : count(mine: mine)
        return HStack(spacing: 8) {
            Label(title, systemImage: mine ? "ferry.fill" : "scope")
                .font(.label(20))
            Spacer(minLength: 4)
            Text(caption).font(.label(16)).monospacedDigit().foregroundStyle(Color.mutedInk)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(Color.pine)
        .padding(.horizontal, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(caption)")
        .accessibilityIdentifier(title + " chart")
        .accessibilityAddTraits(.isHeader)
    }

    private func grid(width: CGFloat, mine: Bool, paired: Bool) -> some View {
        let title = mine ? String(localized: "My fleet") : String(localized: "Targets")
        let primary = mine == placing
        let editable = mine ? canPlace : table.canAim
        return FleetGrid(
            width: width, chartName: paired ? title + ", " : "",
            identifierPrefix: paired && !primary ? title + " " : "",
            layout: mine ? table.layout : table.opponent,
            selectedShip: mine && placing ? selected : nil,
            shots: shots(mine: mine),
            target: mine ? nil : target ?? (sea.turn != table.us ? sea.target : nil),
            interactive: editable, tap: tap,
            dropShip: { index, placement in
                selected = index
                move(placement)
            }
        )
    }

    private func count(mine: Bool) -> String {
        let hits = sea.hits(mine ? table.us.other : table.us)
        return mine ? String(localized: "\(9-hits) of 9 intact") : String(localized: "\(hits) of 9 hits")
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
                .accessibilityLabel(String(localized: "\(title), \(length) squares"))
                .accessibilityAddTraits(selected == index ? .isSelected : [])
                .disabled(!canPlace)
            }
        }
    }

    private var charts: some View {
        HStack(spacing: 8) {
            chartButton(String(localized: "Targets"), mine: false, icon: "scope")
            chartButton(String(localized: "My fleet"), mine: true, icon: "ferry.fill")
        }
    }

    private func chartButton(_ title: String, mine: Bool, icon: String) -> some View {
        let active = showMine == mine
        let caption = count(mine: mine)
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
                ActionButton(title: String(localized: "Reconnect"), symbol: "arrow.clockwise") { game.send(.reconnect) }
            case .reconnecting, .synchronizing:
                ActionButton(title: String(localized: "Stop searching"), primary: false) { game.send(.pause) }
            case .offered:
                ActionButton(title: String(localized: "Decline"), primary: false) { game.send(.declineRematch) }
                ActionButton(title: String(localized: "Accept rematch")) { game.send(.rematch) }
            case .offering:
                Text("Rematch requested…").font(.label(17)).foregroundStyle(Color.pine)
            default:
                if table.finished {
                    ActionButton(title: String(localized: "Rematch"), symbol: "arrow.clockwise") { game.send(.rematch) }
                        .keyboardShortcut("r", modifiers: .command)
                } else if placing {
                    ActionButton(title: String(localized: "Shuffle"), symbol: "shuffle", primary: false) {
                        move(.shuffled())
                    }
                    .keyboardShortcut("s", modifiers: [])
                    ActionButton(title: String(localized: "Rotate"), symbol: "rotate.right", primary: false) {
                        move(table.layout.rotated(selected))
                    }
                    .keyboardShortcut("r", modifiers: [])
                    ActionButton(title: String(localized: "Ready"), symbol: "checkmark") {
                        placementHint = ""
                        game.send(.lockFleet(table.position.id))
                    }
                } else if showMine && !waiting {
                    ActionButton(title: String(localized: "Back to targets"), symbol: "scope") { showMine = false }
                } else if table.canAim {
                    let name =
                        aim.map { String(localized: "Fire at \(FleetLayout.coordinate($0))") }
                        ?? String(localized: "Select a target")
                    ActionButton(title: name, symbol: "scope") {
                        if let aim { game.send(.fire(table.position, aim)) }
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .disabled(aim == nil).opacity(aim == nil ? 0.65 : 1)
                } else if waiting {
                    ActionButton(
                        title: showMine ? String(localized: "Hide my fleet") : String(localized: "Check my fleet"),
                        symbol: showMine ? "eye.slash" : "eye", primary: false
                    ) { showMine.toggle() }
                } else {
                    FleetLegend()
                }
            }
        }
    }

    private var receipt: some View {
        HStack(spacing: 4) {
            if placing {
                Text(table.us == .black ? String(localized: "You fire first") : String(localized: "They fire first"))
            } else {
                if !table.finished { Text("\(sea.shots.count) shots") }
                GameDetails(id: table.id, digest: table.digest)
            }
        }
        .font(.label(14)).foregroundStyle(Color.mutedInk)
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
            placementHint = String(localized: "Ships can’t overlap. Try another square.")
            return
        }
        placementHint = ""
        game.send(.arrange(table.position.id, next))
    }
}
