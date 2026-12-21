import SwiftUI

extension Color {
    static func airline(_ seat: Int) -> Color {
        switch seat {
        case 0: Color(hex: 0x1363A0)
        case 1: Color(hex: 0xAD441B)
        case 2: Color(hex: 0x663A95)
        default: Color(hex: 0x007352)
        }
    }
}

extension RouteCity {
    /// Diagram coordinates, matching the links on the original concept map.
    func point(_ size: CGSize) -> CGPoint {
        let p: (CGFloat, CGFloat) =
            switch self {
            case .pek: (0.11, 0.08)
            case .icn: (0.54, 0.08)
            case .tyo: (0.90, 0.16)
            case .sha: (0.35, 0.275)
            case .tpe: (0.68, 0.36)
            case .hkg: (0.385, 0.525)
            case .bkk: (0.09, 0.495)
            case .mnl: (0.90, 0.565)
            case .kul: (0.09, 0.82)
            case .sin: (0.415, 0.785)
            case .cgk: (0.647, 0.925)
            case .dps: (0.90, 0.90)
            }
        return CGPoint(x: p.0 * size.width, y: p.1 * size.height)
    }
}

struct RouteMap: View {
    let board: RouteBoard
    let player: Int
    let airline: Airline
    let selected: Int
    let select: (Int) -> Void
    let showCity: (RouteCity) -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = min(1.5, max(0.9, min(size.width / 375, size.height / 280)))
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    Self.coast(&context, size)
                    for line in RouteLine.all {
                        draw(line, in: &context, size: size, scale: scale)
                    }
                }
                .allowsHitTesting(false)
                ForEach(RouteLine.all) { line in
                    let a = line.a.point(size)
                    let b = line.b.point(size)
                    Button {
                        select(line.id)
                    } label: {
                        marker(line, scale)
                            .frame(width: 42 * scale, height: 40 * scale)
                            .contentShape(Circle())
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel(marketDescription(line))
                    .accessibilityIdentifier("Market \(line.label)")
                    .accessibilityAddTraits(line.id == selected ? .isSelected : [])
                    .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                }
                ForEach(RouteCity.allCases, id: \.self) { city in
                    Button {
                        showCity(city)
                    } label: {
                        airport(city, scale)
                            .frame(minHeight: 30 * scale)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel(airportDescription(city))
                    .accessibilityIdentifier("Airport \(city.code)")
                    .position(city.point(size))
                }
            }
            .background(Color(hex: 0xCEEBE9))
            .clipShape(.rect(cornerRadius: 21))
            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(Color.ink.opacity(0.16)) }
        }
    }

    private func marketDescription(_ line: RouteLine) -> String {
        let mine = airline.flights[line.id]
        let other = board.airlines.indices.filter { $0 != player }.reduce(0) {
            $0 + board.airlines[$1].flights[line.id]
        }
        let status = board.classic ? "" : String(localized: ", \(board.market(line).waiting) waiting")
        return
            String(
                localized:
                    "\(line.a.name) to \(line.b.name), \(line.demand) passengers\(status), your planes \(mine), competing planes \(other)"
            )
    }

    private func airportDescription(_ city: RouteCity) -> String {
        if city == airline.home { return String(localized: "\(city.name), your base, P\(player + 1), routes") }
        let fee =
            airline.airports.contains(city)
            ? String(localized: "your airport") : String(localized: "airport $\(city.fee)")
        return "\(city.name), \(fee)" + (airline.hubs.contains(city) ? String(localized: ", hub") : "")
            + String(localized: ", routes")
    }

    private func marker(_ line: RouteLine, _ scale: CGFloat) -> some View {
        let chosen = selected == line.id
        let open = airline.flights[line.id] > 0
        let waiting = board.classic ? line.demand : board.market(line).waiting
        let reachable = board.classic ? airline.openingFee(line) != nil : board.offer(line, for: player).available
        let diameter = (chosen ? 26.0 : 20.0) * scale
        return Group {
            if waiting == 0 {
                Image(systemName: "checkmark")
            } else {
                Text("\(waiting)")
            }
        }
        .font(.label((chosen ? 15 : 12) * scale))
        .foregroundStyle(chosen ? Color.ink : open ? Color.white : reachable ? Color.ink : Color.mutedInk)
        .frame(width: diameter, height: diameter)
        .background(
            chosen ? Color.gold : open ? .airline(player) : Color.card.opacity(reachable ? 1 : 0.75), in: Circle()
        )
        .overlay {
            Circle().strokeBorder(
                chosen ? Color.ink : Color.ink.opacity(reachable ? 0.45 : 0.2), lineWidth: chosen ? 2 : 1)
        }
    }

    private func airport(_ city: RouteCity, _ scale: CGFloat) -> some View {
        let own = airline.airports.contains(city)
        let home = board.classic ? board.airlines.firstIndex { $0.home == city } : (own ? player : nil)
        let selectedLine = RouteLine.all[selected]
        let endpoint = selectedLine.a == city || selectedLine.b == city
        return HStack(spacing: 2) {
            if city == airline.home {
                Image(systemName: "person.fill").font(.system(size: 10 * scale))
            } else if own && !board.classic {
                Image(systemName: "building.2.fill").font(.system(size: 9 * scale))
            }
            if airline.hubs.contains(city) {
                Image(systemName: "star.fill").font(.system(size: 9 * scale))
            }
            Text(city.code).font(.system(size: 12.5 * scale, weight: .bold, design: .rounded))
            if !own && !board.classic {
                Text("$\(city.fee)").font(.label(11 * scale)).foregroundStyle(Color.mutedInk)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 7 * scale)
        .frame(height: 23 * scale)
        .foregroundStyle(home == nil ? Color.ink : Color.white)
        .background(home.map(Color.airline) ?? Color.card, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                endpoint ? Color(hex: 0xF1AD29) : own ? Color.airline(player) : Color.ink.opacity(0.18),
                lineWidth: endpoint || own ? 2 : 1)
        }
        .shadow(color: Color.ink.opacity(0.13), radius: 1.5, y: 1)
    }

    private func draw(_ line: RouteLine, in context: inout GraphicsContext, size: CGSize, scale: CGFloat) {
        let a = line.a.point(size)
        let b = line.b.point(size)
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        let operators = board.airlines.indices.filter {
            ($0 == player ? airline : board.airlines[$0]).flights[line.id] > 0
        }
        if line.id == selected {
            context.stroke(path, with: .color(.gold), lineWidth: CGFloat(8 + 3 * operators.count) * scale)
        }
        if operators.isEmpty {
            let reachable = !board.classic || airline.openingFee(line) != nil
            context.stroke(
                path, with: .color(Color.ink.opacity(reachable ? 0.56 : 0.27)),
                style: StrokeStyle(lineWidth: reachable ? 1.9 : 1.3, lineCap: .round, dash: [4, 4]))
        } else {
            let length = hypot(b.x - a.x, b.y - a.y)
            for (offset, seat) in operators.enumerated() {
                let lane = (CGFloat(offset) - CGFloat(operators.count - 1) / 2) * 3.7 * scale / max(1, length)
                let path = path.applying(CGAffineTransform(translationX: (a.y - b.y) * lane, y: (b.x - a.x) * lane))
                context.stroke(path, with: .color(.airline(seat)), lineWidth: (seat == player ? 3.6 : 2.7) * scale)
            }
        }
    }

    /// The coast is decorative. City positions follow the route diagram.
    static func coast(_ context: inout GraphicsContext, _ size: CGSize) {
        let shapes: [[(CGFloat, CGFloat)]] = [
            [
                (0, 0), (0.59, 0), (0.61, 0.06), (0.56, 0.16), (0.50, 0.13), (0.48, 0.045), (0.4, 0.11), (0.29, 0.15),
                (0.41, 0.18), (0.37, 0.22), (0.44, 0.27), (0.46, 0.37), (0.38, 0.47), (0.26, 0.51), (0.24, 0.59),
                (0.18, 0.64), (0.11, 0.55), (0.075, 0.6), (0.135, 0.7), (0.15, 0.77), (0.23, 0.84), (0.15, 0.86),
                (0.06, 0.76), (0.04, 0.62), (0, 0.52),
            ],
            [
                (0.73, 0.25), (0.83, 0.18), (0.91, 0.1), (0.95, 0.06), (0.95, 0.15), (0.88, 0.21), (0.83, 0.215),
                (0.78, 0.27),
            ],
            [(0.7, 0.3), (0.695, 0.4), (0.64, 0.44), (0.65, 0.36)],
            [(0.83, 0.475), (0.91, 0.50), (0.89, 0.58), (0.93, 0.62), (0.865, 0.64), (0.84, 0.57)],
            [(0.92, 0.65), (0.97, 0.68), (0.95, 0.765), (0.89, 0.73)],
            [(0.61, 0.65), (0.71, 0.605), (0.77, 0.68), (0.72, 0.78), (0.625, 0.81), (0.575, 0.75)],
            [(0.15, 0.91), (0.235, 0.935), (0.40, 1), (0.26, 1)],
            [(0.46, 0.90), (0.54, 0.875), (0.765, 0.93), (0.73, 0.96), (0.535, 0.94)],
            [(0.82, 0.89), (0.94, 0.865), (0.92, 0.925), (0.88, 0.92)],
        ]
        for island in shapes {
            var path = Path()
            path.addLines(island.map { CGPoint(x: size.width * $0.0, y: size.height * $0.1) })
            path.closeSubpath()
            context.stroke(path, with: .color(.white.opacity(0.24)), lineWidth: 6)
            context.fill(path, with: .color(Color(hex: 0xE9EEDB)))
            context.stroke(path, with: .color(Color(hex: 0xA4C9BA)), lineWidth: 1)
        }
        var grid = Path()
        for i in 1...9 {
            let x = size.width * CGFloat(i) / 10
            let y = size.height * CGFloat(i) / 10
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(grid, with: .color(Color.pine.opacity(0.08)), lineWidth: 0.75)
    }
}
