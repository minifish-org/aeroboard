import SwiftUI

// The top and rim use separate gradients so the two sides remain legible
// over both the felt and the paper. The light always comes from upper left.
struct Disc: View {
    let side: Side
    let size: CGFloat

    var body: some View {
        let dark = side == .black
        let face = dark ? [0x606B72, 0x242C33, 0x0B1117] : [0xFFFFFF, 0xFFFCEE, 0xE9DECA]
        let edge = dark ? Color(hex: 0x060C11) : Color(hex: 0xBAA991)
        ZStack {
            Circle().fill(edge).offset(y: size * 0.057)
            Circle()
                .fill(
                    RadialGradient(
                        colors: face.map { Color(hex: $0) },
                        center: UnitPoint(x: 0.26, y: 0.14),
                        startRadius: 0, endRadius: size * 0.88)
                )
                .overlay {
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(dark ? 0.44 : 0.95), edge.opacity(0.36)],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: max(0.6, size * 0.032))
                }
                .overlay {
                    Circle().strokeBorder(edge.opacity(dark ? 0.4 : 0.27), lineWidth: max(0.6, size * 0.018))
                        .padding(size * 0.10)
                        .shadow(color: .white.opacity(0.4), radius: 0.5, y: 0.7)
                }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.39), radius: size * 0.043, x: size * 0.027, y: size * 0.071)
        .accessibilityHidden(true)
    }
}

// Change the face only when the rotating disc is edge-on.
private struct Flip: View, Animatable {
    nonisolated var angle: Double
    let size: CGFloat
    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        Disc(side: angle < 90 ? .black : .white, size: size)
            .rotation3DEffect(.degrees(angle < 90 ? angle : angle - 180), axis: (x: 1, y: 0, z: 0))
    }
}

struct Target: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color.gold.opacity(0.13))
            .strokeBorder(Color.gold, lineWidth: max(2, size * 0.055))
            .frame(width: size * 0.40, height: size * 0.40)
            .shadow(color: Color.ink.opacity(0.35), radius: 1, y: 1)
    }
}

struct BoardView: View {
    @Environment(Game.self) private var game
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let table: Table
    let width: CGFloat

    @State private var cursor: Int?
    @State private var hovered: Int?
    @FocusState private var focused: Bool

    var body: some View {
        let rail = max(13, width * 0.042)
        let pitch = (width - rail * 2) / 8
        ZStack {
            BoardSurface(rail: rail, pitch: pitch)
            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { col in
                            square(8 * row + col, pitch: pitch)
                        }
                    }
                }
            }
        }
        .frame(width: width, height: width)
        .onChange(of: table.position) { cursor = nil }
        #if os(macOS)
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onAppear { focused = true }
            .onKeyPress(.leftArrow) { moveCursor(-1, 0) }
            .onKeyPress(.rightArrow) { moveCursor(1, 0) }
            .onKeyPress(.upArrow) { moveCursor(0, -1) }
            .onKeyPress(.downArrow) { moveCursor(0, 1) }
            .onKeyPress(.return) {
                guard table.legal != 0 else { return .ignored }
                place(cursor ?? table.legal.trailingZeroBitCount)
                return .handled
            }
        #endif
    }

    private func square(_ i: Int, pitch: CGFloat) -> some View {
        let side = table.disc(at: i)
        let name = coordinate(i)
        let last = table.last == i
        return ZStack {
            if table.canPlay(i) {
                Button {
                    place(i)
                } label: {
                    ZStack {
                        if hovered == i {
                            Disc(side: table.turn, size: pitch * 0.77).opacity(0.6)
                        }
                        Target(size: pitch)
                    }
                    .frame(width: pitch, height: pitch)
                }
                .buttonStyle(Press())
                .onHover { inside in
                    if inside { hovered = i } else if hovered == i { hovered = nil }
                }
                .accessibilityLabel(String(localized: "\(name), legal move"))
                .accessibilityIdentifier(name)
            } else {
                ZStack {
                    Color.clear
                    if let side {
                        Flip(angle: side == .black ? 0 : 180, size: pitch * 0.806)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: side)
                            .transition(reduceMotion ? .identity : .scale(scale: 0.72).combined(with: .opacity))
                    }
                    if last {
                        Circle().fill(Color.gold)
                            .strokeBorder(Color(hex: 0x965B11), lineWidth: 1)
                            .frame(width: pitch * 0.20, height: pitch * 0.20)
                    }
                }
                .frame(width: pitch, height: pitch)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    name + ", " + (side?.name ?? String(localized: "empty"))
                        + (last ? String(localized: ", last move") : "")
                )
                .accessibilityIdentifier(name)
            }
            if cursor == i {
                RoundedRectangle(cornerRadius: 4).strokeBorder(Color.paper, lineWidth: 2.5)
                    .padding(2).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(width: pitch, height: pitch)
    }

    private func place(_ index: Int) {
        guard table.canPlay(index) else { return }
        cursor = nil
        hovered = nil
        focused = true
        game.send(.place(table.position, index))
    }

    private func moveCursor(_ dx: Int, _ dy: Int) -> KeyPress.Result {
        guard table.legal != 0 else { return .ignored }
        if let index = cursor {
            let x = min(7, max(0, index % 8 + dx))
            let y = min(7, max(0, index / 8 + dy))
            cursor = y * 8 + x
        } else {
            cursor = table.legal.trailingZeroBitCount
        }
        return .handled
    }
}

// One static drawing for the rails, coordinates and felt. Only the squares
// above it change when a move arrives. There is no timer or rendering loop.
private struct BoardSurface: View {
    let rail: CGFloat
    let pitch: CGFloat

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let bounds = CGRect(origin: .zero, size: size)
            let frame = Path(roundedRect: bounds, cornerRadius: rail * 0.83)
            let board = Path(roundedRect: bounds.insetBy(dx: rail, dy: rail), cornerRadius: 3)
            let wood = Gradient(colors: [0xAD693F, 0x8A4E2C, 0xBB7745, 0x854626, 0x9D5930].map { Color(hex: $0) })
            context.fill(
                frame, with: .linearGradient(wood, startPoint: .zero, endPoint: CGPoint(x: width, y: width * 0.5)))
            context.clip(to: frame)
            // Fine irregular grain in the walnut border.
            for i in 0..<180 {
                let y = width * Double(i) / 178
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addQuadCurve(
                    to: CGPoint(x: width, y: y + sin(y) * 2),
                    control: CGPoint(x: width * 0.43, y: y + cos(y) * 4))
                context.stroke(line, with: .color(.black.opacity(0.08)), lineWidth: 0.45 + abs(cos(y)) * 0.6)
            }
            context.stroke(frame, with: .color(.black.opacity(0.32)), lineWidth: 2)
            context.stroke(
                Path(roundedRect: bounds.insetBy(dx: 2, dy: 2), cornerRadius: rail * 0.72),
                with: .color(Color.gold.opacity(0.55)), lineWidth: 1)
            let green = Gradient(colors: [Color(hex: 0x348A68), Color(hex: 0x196449)])
            context.fill(
                board, with: .linearGradient(green, startPoint: .zero, endPoint: CGPoint(x: width * 0.55, y: width)))
            let grid = Color(hex: 0x06382C)
            for i in 0..<8 {
                let start = rail + CGFloat(i) * pitch
                let center = start + pitch / 2
                if i > 0 {
                    var line = Path()
                    line.move(to: CGPoint(x: rail, y: start))
                    line.addLine(to: CGPoint(x: width - rail, y: start))
                    line.move(to: CGPoint(x: start, y: rail))
                    line.addLine(to: CGPoint(x: start, y: width - rail))
                    context.stroke(line, with: .color(grid.opacity(0.85)), lineWidth: 1)
                }
                let font = Font.system(size: min(14, rail * 0.68), weight: .semibold, design: .rounded)
                let letter = Text(String(UnicodeScalar(65 + i)!)).font(font).foregroundColor(.paper)
                let number = Text(String(i + 1)).font(font).foregroundColor(.paper)
                context.draw(letter, at: CGPoint(x: center, y: rail * 0.53))
                context.draw(number, at: CGPoint(x: rail * 0.52, y: center))
            }
            for col in [2, 6] {
                for row in [2, 6] {
                    let x = rail + CGFloat(col) * pitch
                    let y = rail + CGFloat(row) * pitch
                    let radius = pitch * 0.058
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)),
                        with: .color(grid))
                }
            }
            context.stroke(board, with: .color(.black.opacity(0.58)), lineWidth: 2.2)
        }
        .background(Color(hex: 0x60341E).clipShape(.rect(cornerRadius: rail * 0.83)).offset(y: 3))
        .shadow(color: Color(hex: 0x50301F).opacity(0.19), radius: 8, y: 7)
        .accessibilityHidden(true)
    }
}
