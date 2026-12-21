import SwiftUI

// A printed sea chart. The linework, shoals and compass are static while idle.
private struct Chart: View {
    let rail: CGFloat

    var body: some View {
        Canvas { context, size in
            let area = CGRect(origin: .zero, size: size)
            let field = area.insetBy(dx: rail, dy: rail)
            let pitch = field.width / 6
            context.fill(
                Path(roundedRect: area, cornerRadius: 18),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x385D68), Color(hex: 0x092D43)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            context.stroke(
                Path(roundedRect: area.insetBy(dx: 3, dy: 3), cornerRadius: 15),
                with: .color(Color.gold.opacity(0.55)), lineWidth: 0.9)
            let sea = Path(roundedRect: field, cornerRadius: 6)
            context.fill(
                sea,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: 0x147983), Color(hex: 0x0D536D), Color(hex: 0x103D5A)]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width * 0.78, y: size.height)))
            context.drawLayer { water in
                water.clip(to: sea)
                // Nested depth contours at opposite corners.
                for scale in [-1.0, 1.0] {
                    water.drawLayer { layer in
                        layer.translateBy(x: area.midX, y: area.midY)
                        layer.scaleBy(x: scale, y: scale)
                        for i in 0..<5 {
                            let d = CGFloat(i) * pitch * 0.17
                            var p = Path()
                            p.move(to: CGPoint(x: -pitch * 3.7, y: -pitch * 0.65 - d))
                            p.addCurve(
                                to: CGPoint(x: -pitch * 1.7 - d, y: -pitch * 2.05 - d),
                                control1: CGPoint(x: -pitch * 2, y: -pitch * 1.13 - d),
                                control2: CGPoint(x: -pitch * 2.85 - d, y: -pitch * 1.68 - d))
                            p.addQuadCurve(
                                to: CGPoint(x: pitch * 0.25 - d, y: -pitch * 3.5),
                                control: CGPoint(x: -pitch * 0.5 - d, y: -pitch * 2.3 - d))
                            layer.stroke(p, with: .color(Color.mint.opacity(0.145)), lineWidth: 0.85)
                        }
                    }
                }
                let rose = Color.mint.opacity(0.10)
                water.drawLayer { center in
                    center.translateBy(x: field.midX, y: field.midY)
                    let r = pitch * 1.45
                    center.stroke(
                        Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(rose),
                        lineWidth: 1.2)
                    for i in 0..<8 {
                        let radius = i % 2 == 0 ? r * 1.24 : r * 0.85
                        var ray = Path()
                        ray.move(to: .zero)
                        ray.addLine(to: CGPoint(x: -r * 0.13, y: -r * 0.12))
                        ray.addLine(to: CGPoint(x: 0, y: -radius))
                        ray.closeSubpath()
                        center.fill(ray, with: .color(rose))
                        center.rotate(by: .degrees(45))
                    }
                }
                for i in 1...5 {
                    let x = rail + pitch * CGFloat(i)
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: rail))
                    line.addLine(to: CGPoint(x: x, y: field.maxY))
                    line.move(to: CGPoint(x: rail, y: x))
                    line.addLine(to: CGPoint(x: field.maxX, y: x))
                    water.stroke(line, with: .color(Color.paper.opacity(0.43)), lineWidth: 0.85)
                    for j in 1...5 {
                        let y = rail + pitch * CGFloat(j)
                        water.fill(
                            Path(ellipseIn: CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)),
                            with: .color(Color.paper.opacity(0.6)))
                    }
                }
            }
            context.stroke(sea, with: .color(Color.paper.opacity(0.7)), lineWidth: 1)
            for i in 0..<6 {
                let offset = rail + pitch * (CGFloat(i) + 0.5)
                let style = Font.system(size: max(10, rail * 0.54), weight: .bold, design: .rounded)
                let letter = String(UnicodeScalar(65 + i)!)
                context.draw(
                    Text(letter).font(style).foregroundStyle(Color.paper), at: CGPoint(x: offset, y: rail * 0.54))
                context.draw(
                    Text("\(i+1)").font(style).foregroundStyle(Color.paper), at: CGPoint(x: rail * 0.54, y: offset))
                for edge in [
                    CGPoint(x: offset, y: area.height - rail / 2), CGPoint(x: area.width - rail / 2, y: offset),
                ] {
                    context.fill(
                        Path(ellipseIn: CGRect(x: edge.x - 1.6, y: edge.y - 1.6, width: 3.2, height: 3.2)),
                        with: .color(.gold))
                }
            }
        }
        .shadow(color: Color.ink.opacity(0.23), radius: 6, y: 5)
    }
}

/// Top-down hull, deck, bridge and portholes. The pointed bow marks the first square.
struct Vessel: View {
    let length: Int
    var selected = false
    var sunk = false

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let accent = length == 4 ? Color(hex: 0xE66F3E) : length == 3 ? Color(hex: 0x1F8E90) : Color(hex: 0xE4A32D)
            let deck = Color(hex: 0xF6DFAC)
            let navy = Color(hex: 0x193C4C)
            var hull = Path()
            hull.move(to: CGPoint(x: w * 0.02, y: h * 0.5))
            hull.addQuadCurve(to: CGPoint(x: w * 0.28, y: h * 0.08), control: CGPoint(x: w * 0.12, y: h * 0.08))
            hull.addLine(to: CGPoint(x: w * 0.91, y: h * 0.08))
            hull.addQuadCurve(to: CGPoint(x: w * 0.98, y: h * 0.26), control: CGPoint(x: w * 0.98, y: h * 0.08))
            hull.addLine(to: CGPoint(x: w * 0.98, y: h * 0.74))
            hull.addQuadCurve(to: CGPoint(x: w * 0.91, y: h * 0.92), control: CGPoint(x: w * 0.98, y: h * 0.92))
            hull.addLine(to: CGPoint(x: w * 0.28, y: h * 0.92))
            hull.addQuadCurve(to: CGPoint(x: w * 0.02, y: h * 0.5), control: CGPoint(x: w * 0.12, y: h * 0.92))
            hull.closeSubpath()
            context.fill(
                hull,
                with: .linearGradient(
                    Gradient(colors: [.white, deck, Color(hex: 0xD8A772)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            context.stroke(hull, with: .color(selected ? Color.gold : navy), lineWidth: h * (selected ? 0.13 : 0.065))
            if selected { context.stroke(hull, with: .color(navy), lineWidth: h * 0.036) }
            func panel(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                let rect = CGRect(x: x * w, y: y * h, width: width * w, height: height * h)
                context.fill(Path(roundedRect: rect, cornerRadius: h * 0.07), with: .color(color))
            }
            panel(0.18, 0.30, 0.04, 0.40, accent)
            panel(0.32, 0.17, 0.28, 0.66, navy)
            panel(0.375, 0.22, 0.205, 0.56, .white)
            panel(0.41, 0.30, 0.13, 0.40, accent)
            panel(0.65, 0.27, 0.17, 0.46, navy)
            panel(0.67, 0.32, 0.13, 0.36, accent)
            panel(0.87, 0.18, 0.035, 0.64, accent)
        }
        .opacity(sunk ? 0.52 : 1)
        .shadow(color: .black.opacity(0.34), radius: 2, y: 3)
        .accessibilityHidden(true)
    }
}

struct Splash: View {
    let reading: FleetLayout.Reading
    let size: CGFloat

    var body: some View {
        ZStack {
            switch reading {
            case .water:
                Circle().fill(Color.card.opacity(0.94)).frame(width: size * 0.22, height: size * 0.22)
            case .ripple:
                ForEach([0.41, 0.68], id: \.self) { fraction in
                    Circle().strokeBorder(Color(hex: 0x80F2F4), lineWidth: max(1.5, size * 0.045))
                        .frame(width: size * fraction, height: size * fraction)
                }
                Circle().fill(Color.card).frame(width: size * 0.17, height: size * 0.17)
            case .hit:
                Circle().fill(Color(hex: 0xC7472C)).strokeBorder(Color(hex: 0xFFCC87), lineWidth: max(1, size * 0.05))
                    .frame(width: size * 0.70, height: size * 0.70)
                Image(systemName: "xmark").font(.system(size: size * 0.34, weight: .heavy)).foregroundStyle(Color.card)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.24), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}

struct FleetLegend: View {
    var body: some View {
        HStack(spacing: 10) {
            mark(.water, String(localized: "Miss"))
            mark(.ripple, String(localized: "Ripple"))
            mark(.hit(3), String(localized: "Hit"))
        }.frame(maxWidth: .infinity, minHeight: 48)
            .background(Color(hex: 0x104660), in: .rect(cornerRadius: 15))
    }

    private func mark(_ reading: FleetLayout.Reading, _ title: String) -> some View {
        HStack(spacing: 0) {
            Splash(reading: reading, size: 31)
            Text(title).font(.label(15)).foregroundStyle(Color.paper)
        }
    }
}

struct FleetGrid: View {
    let width: CGFloat
    var chartName = ""
    var identifierPrefix = ""
    let layout: FleetLayout?
    let selectedShip: Int?
    let shots: [FleetShot]
    let target: Int?
    let interactive: Bool
    let tap: (Int) -> Void
    let dropShip: (Int, FleetLayout?) -> Void
    private struct Shift {
        let index: Int
        let placement: FleetLayout?
    }
    @GestureState private var shift: Shift?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cursor: Int?
    @State private var hover: Int?
    @FocusState private var focused: Bool

    private var rail: CGFloat { max(16, width * 0.055) }
    private var pitch: CGFloat { (width - rail * 2) / 6 }

    var body: some View {
        ZStack {
            Chart(rail: rail).accessibilityHidden(true)
            vessels.allowsHitTesting(false).accessibilityHidden(true)
            VStack(spacing: 0) {
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<6, id: \.self) { column in
                            cell(row * 6 + column)
                        }
                    }
                }
            }
        }
        .frame(width: width, height: width)
        .highPriorityGesture(
            DragGesture(minimumDistance: 9)
                .updating($shift) { value, current, _ in current = preview(value) }
                .onEnded { value in
                    if let result = preview(value) { dropShip(result.index, result.placement) }
                },
            including: selectedShip != nil && interactive ? .all : .subviews
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: shots.count)
        .onChange(of: interactive) {
            cursor = nil
            focused = interactive
        }
        #if os(macOS)
            .focusable(interactive)
            .focusEffectDisabled()
            .focused($focused)
            .onAppear { focused = interactive }
            .onKeyPress(.leftArrow) { move(-1, 0) }
            .onKeyPress(.rightArrow) { move(1, 0) }
            .onKeyPress(.upArrow) { move(0, -1) }
            .onKeyPress(.downArrow) { move(0, 1) }
            .onKeyPress(.return) {
                guard interactive else { return .ignored }
                tap(cursor ?? target ?? 0)
                return .handled
            }
        #endif
    }

    // Keep the grabbed segment under the pointer. Preview locally and write
    // only once on release. An overlap snaps back without changing the save.
    private func preview(_ drag: DragGesture.Value) -> Shift? {
        guard let layout, selectedShip != nil, interactive else { return nil }
        let x = Int(floor((drag.startLocation.x - rail) / pitch))
        let y = Int(floor((drag.startLocation.y - rail) / pitch))
        guard (0..<6).contains(x), (0..<6).contains(y), let index = layout.ship(at: y * 6 + x) else { return nil }
        let ship = layout.ships[index]
        let column = min(5, max(0, ship.start % 6 + Int((drag.translation.width / pitch).rounded())))
        let row = min(5, max(0, ship.start / 6 + Int((drag.translation.height / pitch).rounded())))
        return Shift(index: index, placement: layout.placing(index, at: row * 6 + column, vertical: ship.vertical))
    }

    private var vessels: some View {
        ZStack {
            if let layout {
                ForEach(Array((shift?.placement ?? layout).ships.enumerated()), id: \.offset) { index, ship in
                    vessel(ship, selected: (shift?.index ?? selectedShip) == index)
                        .opacity(shift?.index == index && shift?.placement == nil ? 0.35 : 1)
                }
            } else {
                // Only draw an enemy hull after every one of its cells has been opened.
                ForEach(sunkShips, id: \.length) { ship in vessel(ship, selected: false) }
            }
        }.frame(width: width, height: width)
    }

    private var sunkShips: [FleetLayout.Ship] {
        shots.compactMap { shot in
            guard shot.sunk, case .hit(let length) = shot.reading else { return nil }
            let positions = shots.filter { $0.reading == shot.reading }.map(\.square).sorted()
            guard positions.count == length else { return nil }
            let ship = FleetLayout.Ship(start: positions[0], vertical: positions[1] - positions[0] == 6, length: length)
            return ship.cells == positions ? ship : nil
        }
    }

    private func vessel(_ ship: FleetLayout.Ship, selected: Bool) -> some View {
        let length = CGFloat(ship.length)
        let x = CGFloat(ship.start % 6) + (ship.vertical ? 1 : length) * 0.5
        let y = CGFloat(ship.start / 6) + (ship.vertical ? length : 1) * 0.5
        let sunk = shots.contains { $0.sunk && $0.reading == .hit(ship.length) }
        return Vessel(length: ship.length, selected: selected, sunk: sunk)
            .frame(width: (length - 0.12) * pitch, height: pitch * 0.74)
            .rotationEffect(.degrees(ship.vertical ? 90 : 0))
            .position(x: rail + x * pitch, y: rail + y * pitch)
    }

    private func cell(_ i: Int) -> some View {
        let shot = shots.first { $0.square == i }
        let name = FleetLayout.coordinate(i)
        let last = shots.last?.square == i
        let reviewing = shot != nil && i == target
        let mark = ZStack {
            Color.clear
            if let shot {
                Splash(reading: shot.reading, size: pitch)
                    .transition(reduceMotion ? .identity : .scale(scale: 1.45).combined(with: .opacity))
            }
            if i == target && shot == nil {
                Image(systemName: "scope")
                    .font(.system(size: pitch * 0.77, weight: .medium))
                    .foregroundStyle(Color.gold).shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            }
            if last || reviewing || (interactive && (cursor == i || hover == i)) {
                RoundedRectangle(cornerRadius: 6).strokeBorder(last && !reviewing ? Color.gold : .white, lineWidth: 2.5)
                    .padding(2)
            }
        }.frame(width: pitch, height: pitch)
        let description = label(at: i, shot: shot) + (last ? String(localized: ", latest shot") : "")
        return Group {
            if interactive {
                Button {
                    tap(i)
                } label: {
                    mark
                }
                .buttonStyle(Press())
                .accessibilityHint(shot == nil ? "" : String(localized: "Review this shot"))
                .onHover { value in
                    if value { hover = i } else if hover == i { hover = nil }
                }
            } else {
                mark.accessibilityElement(children: .ignore)
            }
        }
        .accessibilityIdentifier(identifierPrefix + name)
        .accessibilityLabel(chartName + name + ", " + description)
    }

    private func label(at i: Int, shot: FleetShot?) -> String {
        if let shot { return shot.description }
        if let layout {
            if let index = layout.ship(at: i) {
                return FleetLayout.name(layout.ships[index].length)
                    + (index == selectedShip ? String(localized: ", selected") : "")
            }
            return String(localized: "open water")
        }
        return i == target ? String(localized: "aimed") : String(localized: "untried")
    }

    #if os(macOS)
        private func move(_ dx: Int, _ dy: Int) -> KeyPress.Result {
            guard interactive else { return .ignored }
            let i = cursor ?? target ?? 0
            let x = min(5, max(0, i % 6 + dx))
            let y = min(5, max(0, i / 6 + dy))
            cursor = y * 6 + x
            return .handled
        }
    #endif
}

extension FleetShot {
    var description: String {
        switch reading {
        case .water: String(localized: "Miss")
        case .ripple: String(localized: "Ripple")
        case .hit(let length):
            FleetLayout.name(length) + (sunk ? String(localized: " sunk") : String(localized: " hit"))
        }
    }
}
