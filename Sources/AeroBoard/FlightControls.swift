import SwiftUI

extension RouteOffer {
    var action: String {
        switch kind {
        case .open: String(localized: "Send plane")
        case .add: String(localized: "Add plane")
        case .compete: String(localized: "Compete")
        case .alreadyServing, .missingAirports: String(localized: "Unavailable")
        }
    }

    var airportLabel: String {
        missing.isEmpty ? String(localized: "Airports paid") : missing.map(\.code).joined(separator: " + ")
    }

    var reason: String {
        switch kind {
        case .alreadyServing: String(localized: "Everyone has a seat. You already fly this route.")
        case .missingAirports:
            String(localized: "Everyone has a seat. Reach \(airportLabel) on a route with waiting passengers first.")
        default: ""
        }
    }
}

struct FlightControls: View {
    @Environment(Game.self) private var game
    let room: RouteScreen
    let table: RouteTable
    let line: RouteLine
    let compact, wide, revealing: Bool
    let openList: () -> Void
    let sendPlane: (RouteTurn) -> Void

    private var me: Int { table.player }
    private var locked: RouteAction? { table.lockedOrders?.first }
    private var gap: CGFloat { compact ? 5 : wide ? 14 : 9 }

    var body: some View {
        let offer = table.board.offer(line, for: me)
        VStack(spacing: gap) {
            if !room.note.isEmpty { Notice(text: room.note) }
            VStack(alignment: .leading, spacing: gap) {
                heading(offer.market)
                if let locked, locked != .fly(line.id) {
                    let message =
                        locked == .pass
                        ? String(localized: "If everyone passes, the game ends with the scores above.")
                        : String(
                            localized:
                                "Your plane is on its way to \(locked.caption). All choices are revealed together.")
                    Text(message)
                        .font(.label(15)).foregroundStyle(Color.pine)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: compact ? 56 : 74)
                        .background(Color.mint, in: .rect(cornerRadius: 12))
                        .accessibilityIdentifier("Route decision")
                } else if offer.available {
                    preview(offer)
                } else {
                    Label(offer.reason, systemImage: "info.circle")
                        .font(.label(15)).foregroundStyle(Color.mutedInk)
                        .frame(maxWidth: .infinity, minHeight: compact ? 50 : 68, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(offer.reason)
                        .accessibilityIdentifier("Route unavailable")
                }
            }
            .padding(compact ? 9 : 13)
            .background(Color.card, in: .rect(cornerRadius: 19))
            .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(Color.edge) }
            if let locked {
                let ready = table.locked.filter { $0 }.count
                let name =
                    locked == .pass ? String(localized: "You passed") : String(localized: "Sent to \(locked.caption)")
                let status = String(localized: "\(name) · \(ready)/\(room.count) ready")
                Label(status, systemImage: "lock.fill")
                    .font(.label(16)).foregroundStyle(Color.pine)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color.mint, in: .rect(cornerRadius: 15))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(status)
                    .accessibilityIdentifier("Locked plan")
            } else if let turn = table.turn {
                HStack(spacing: 10) {
                    Button {
                        game.send(.plan(turn, [.pass]))
                    } label: {
                        Label("Pass", systemImage: "forward.end.fill")
                            .frame(minWidth: 100, minHeight: 50)
                            .background(Color.card, in: .rect(cornerRadius: 15))
                    }
                    .foregroundStyle(Color.pine)
                    .keyboardShortcut("p", modifiers: .command)
                    .accessibilityIdentifier("Pass round")
                    .accessibilityHint("The game ends if everyone passes this round.")
                    Button {
                        sendPlane(turn)
                    } label: {
                        HStack(spacing: 7) {
                            Label(offer.action, systemImage: "airplane")
                            if offer.available { Text(offer.change.signed).monospacedDigit() }
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(offer.available ? Color.white : Color.mutedInk)
                        .background(offer.available ? Color.pine : Color.ink.opacity(0.08), in: .rect(cornerRadius: 15))
                    }
                    .disabled(!offer.available)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("Send plane")
                    .accessibilityHint("Submit this flight on \(line.label). All choices are revealed together.")
                    .id(line.id)
                }
                .buttonStyle(Press()).font(.label(17)).lineLimit(1).minimumScaleFactor(0.75)
            }
            Text(
                footer
            )
            .font(.label(compact ? 12 : 13)).foregroundStyle(Color.mutedInk)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("Route endings")
        }
    }

    private var footer: String {
        if locked == .pass { return String(localized: "If play continues, you can fly next round.") }
        if revealing, locked == nil,
            let flight = table.board.lastFlights.first(where: {
                $0.operators.count > 1 && $0.operators.contains(me)
            })
        {
            return String(
                localized:
                    "\(flight.after.line.label) · Your share \(flight.after.fares(me).description) of \(flight.pool.description). Tap the scores for details."
            )
        }
        return String(localized: "Game ends when all pass or no one is waiting.")
    }

    private func heading(_ market: RouteMarket) -> some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(line.a.name) – \(line.b.name)").font(.display(compact ? 19 : 22))
                        .accessibilityIdentifier("Chosen route")
                    HStack(spacing: 5) {
                        HStack(spacing: 1) {
                            ForEach(0..<line.demand, id: \.self) { i in
                                Image(systemName: i < market.seated ? "person.fill" : "person")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .foregroundStyle(Color.pine).accessibilityHidden(true)
                        Text("\(market.seated)/\(line.demand) seated · \(market.waiting) waiting")
                            .font(.label(13)).foregroundStyle(Color.mutedInk)
                            .accessibilityIdentifier("Route passengers")
                    }
                }
                Spacer(minLength: 2)
                Button(action: openList) {
                    Image(systemName: "list.bullet").font(.label(19))
                        .frame(width: 44, height: 44)
                        .background(Color.mint, in: .rect(cornerRadius: 12))
                }
                .buttonStyle(Press()).foregroundStyle(Color.pine)
                .keyboardShortcut("l", modifiers: .command)
                .accessibilityLabel("All routes").accessibilityIdentifier("All routes")
            }
            HStack(spacing: 7) {
                if market.total == 0 {
                    Text(
                        table.board.completed == 0 && locked == nil
                            ? String(localized: "Tap a number to choose") : String(localized: "No flights yet"))
                } else {
                    Image(systemName: "airplane")
                    ForEach(market.planes.indices, id: \.self) { seat in
                        if market.planes[seat] > 0 {
                            let name = seat == me ? String(localized: "You") : "P\(seat + 1)"
                            Text("\(name) ×\(market.planes[seat])").foregroundStyle(Color.airline(seat))
                        }
                    }
                }
                Spacer(minLength: 0)
                Text("3 seats · $2 each")
            }
            .font(.label(13)).foregroundStyle(Color.mutedInk)
        }
        .lineLimit(1).minimumScaleFactor(0.74)
    }

    private func preview(_ offer: RouteOffer) -> some View {
        let rivals = offer.market.planes.indices.filter { $0 != me && offer.market.planes[$0] > 0 }
        let losses = rivals.map { i in
            let change = offer.projected.fares(i) - offer.market.fares(i)
            return "P\(i + 1) \(change.signed)"
        }
        let airports = offer.missing.map { "\($0.name) $\($0.fee)" }.joined(separator: " + ")
        let fee = airports.isEmpty ? String(localized: "No airport fees") : airports
        let hint = losses.isEmpty ? fee : losses.joined(separator: "  ·  ")
        return VStack(spacing: compact ? 4 : 7) {
            HStack(spacing: 2) {
                cell(String(localized: "New fares"), offer.faresGained.description)
                Text("−")
                cell(offer.missing.isEmpty ? String(localized: "Airports") : offer.airportLabel, "$\(offer.fee)")
                Text("=")
                cell(String(localized: "Est. change"), offer.change.signed, total: true)
            }
            .padding(.vertical, compact ? 6 : 9).padding(.horizontal, 4)
            .background(Color.mint, in: .rect(cornerRadius: 12))
            Text("If others pass · \(hint)")
                .font(.label(13)).foregroundStyle(Color.mutedInk)
        }
        .lineLimit(1).minimumScaleFactor(0.72)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "One plane, 3 seats, $2 per ticket. If others pass, new fares \(offer.faresGained.description). \(fee). Your change \(offer.change.signed). \(losses.joined(separator: ", "))"
        )
        .accessibilityIdentifier("Route estimate")
    }

    private func cell(_ title: String, _ amount: String, total: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.label(12)).foregroundStyle(Color.mutedInk)
            Text(amount).font(.label(total ? 20 : 18)).monospacedDigit()
                .foregroundStyle(total ? Color.pine : Color.ink)
        }
        .frame(maxWidth: .infinity)
    }
}
