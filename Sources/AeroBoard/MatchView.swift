import SwiftUI

struct MatchView: View {
    @Environment(Game.self) private var game
    let table: Table
    let nearby: Nearby?
    let note: String
    @State private var faceToFace = false

    private var headline: String {
        switch nearby?.state {
        case .reconnecting: return "Reconnecting…"
        case .synchronizing: return "Checking moves…"
        case .offered: return "Rematch?"
        case .paused where !table.finished || table.pending: return "Game paused"
        default: break
        }
        if table.finished {
            if table.pending { return "Confirming score…" }
            if table.sameDevice { return localResult(black: table.score(.black), white: table.score(.white)) }
            let mine = table.score(table.us)
            let other = table.score(table.us == .black ? .white : .black)
            return mine == other ? "Draw" : (mine > other ? "You win" : "You lose")
        }
        if table.sameDevice { return table.turn.name + " to play" }
        if table.pending { return "Confirming move…" }
        if table.turn == table.us { return "Your turn" }
        return table.level == nil ? "Opponent’s turn" : "AI is thinking…"
    }

    private var detail: String {
        if table.finished && !table.pending {
            return "Final score  ·  Black \(table.score(.black))   White \(table.score(.white))"
        }
        switch nearby?.state {
        case .reconnecting: return "Open game \(table.id) on both devices."
        case .synchronizing: return "Comparing both saved games."
        case .paused: return "Game \(table.id) · Move \(table.sequence)"
        default: break
        }
        if let passed = table.passed { return "\(passed.name) had no move and passed" }
        if let square = table.last, let side = table.lastSide { return "\(side.name) played \(coordinate(square))" }
        return table.sameDevice || table.us == .black ? "Choose a gold ring to play" : "Black plays first"
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            #if os(iOS)
                let canFace = table.sameDevice && min(size.width, size.height) >= 560
            #else
                let canFace = false
            #endif
            Group {
                if canFace && faceToFace {
                    tabletop(size)
                } else if size.width >= 720 && size.width > size.height {
                    landscape(size, canFace: canFace)
                } else {
                    portrait(size, canFace: canFace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        Header(title: nearby == nil ? "Reversi" : "Reversi · \(table.id)", help: true)
    }

    private func status(_ compact: Bool) -> some View {
        VStack(spacing: 3) {
            Text(headline).font(.display(compact ? 23 : 27))
            Text(detail).font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.mutedInk)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(height: compact ? 51 : 57)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("Game status")
        .accessibilityLabel("\(headline). \(detail)")
    }

    @ViewBuilder private var notice: some View {
        if !note.isEmpty {
            ScrollView { Notice(text: note) }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: 64)
        }
    }

    private func portrait(_ size: CGSize, canFace: Bool) -> some View {
        let compact = size.height < 660 || size.width < 375
        let gap: CGFloat = compact ? 9 : 14
        let extra: CGFloat = note.isEmpty ? 0 : 64 + gap
        let reserve = (compact ? 218 : 244) + gap * 4 + extra
        let width = min(size.width - (canFace || size.width > 600 ? 48 : 20), max(184, size.height - reserve), 900)
        let controls = min(size.width - 28, max(width, 340))
        return VStack(spacing: gap) {
            header
            HStack(spacing: 10) {
                score(.black, compact)
                score(.white, compact)
            }
            status(compact)
            notice
            BoardView(table: table, width: width)
            footer(canFace: canFace).frame(height: 48).padding(.top, 5)
        }
        .frame(width: controls)
    }

    private func landscape(_ size: CGSize, canFace: Bool) -> some View {
        let gap: CGFloat = size.width > 1000 ? 36 : 20
        let panel = min(406, max(302, size.width * 0.32))
        let width = min(size.width - panel - gap * 2, size.height - 32, 890)
        return HStack(spacing: gap) {
            BoardView(table: table, width: width)
            ScrollView {
                VStack(spacing: size.height < 550 ? 12 : 22) {
                    header
                    status(false)
                    VStack(spacing: 12) {
                        score(.black, false)
                        score(.white, false)
                    }
                    notice
                    footer(canFace: canFace).frame(height: 48)
                }
                .frame(minHeight: size.height - 32)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: panel, height: size.height - 32)
        }
    }

    // Opposite seats read the same state from their own edge. The board itself
    // never rotates, so a change of turn cannot move a square under a finger.
    private func tabletop(_ size: CGSize) -> some View {
        let extra: CGFloat = note.isEmpty ? 0 : 72
        let width = min(size.width - 44, size.height - 230 - extra, 900)
        let controls = min(size.width - 32, max(480, width))
        return VStack(spacing: 8) {
            header
            readout.rotationEffect(.degrees(180)).accessibilityHidden(true)
            BoardView(table: table, width: width)
            readout
            notice
            footer(canFace: true).frame(height: 48)
        }
        .frame(width: controls)
    }

    private var readout: some View {
        HStack(spacing: 10) {
            tally(.black)
            Spacer(minLength: 0)
            status(true)
            Spacer(minLength: 0)
            tally(.white)
        }
    }

    private func player(_ side: Side) -> String {
        if table.sameDevice { return side == table.us ? "Player 1" : "Player 2" }
        if side == table.us { return "You" }
        return table.level.map { $0.name + " AI" } ?? "Opponent"
    }

    private func scoreLabel(_ side: Side) -> String {
        let count = table.score(side)
        return "\(player(side)), \(side.name), \(count) " + (count == 1 ? "disc" : "discs")
    }

    private func tally(_ side: Side) -> some View {
        HStack(spacing: 7) {
            Disc(side: side, size: 26)
            Text(player(side)).font(.label(15)).lineLimit(1).minimumScaleFactor(0.8)
            Text("\(table.score(side))").font(.label(20)).monospacedDigit()
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(!table.finished && table.turn == side ? Color.mint : .card, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scoreLabel(side))
    }

    private func score(_ side: Side, _ compact: Bool) -> some View {
        let active = !table.finished && side == table.turn
        return HStack(spacing: 8) {
            Disc(side: side, size: compact ? 28 : 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(player(side)).font(.label(15)).lineLimit(1).minimumScaleFactor(0.73)
                Text(side.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.mutedInk)
            }
            Spacer(minLength: 0)
            Text("\(table.score(side))")
                .font(.system(size: compact ? 25 : 29, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, compact ? 10 : 12)
        .frame(maxWidth: .infinity, minHeight: compact ? 55 : 63)
        .background(active ? Color.mint : Color.card, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(active ? Color.pine : Color.edge, lineWidth: active ? 2 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scoreLabel(side))
    }

    private var receipt: some View {
        Text("Move \(table.sequence) · \(table.digest)")
            .font(.system(size: 14, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.mutedInk)
            .lineLimit(1).minimumScaleFactor(0.78)
    }

    @ViewBuilder private func footer(canFace: Bool) -> some View {
        HStack(spacing: 10) {
            switch nearby?.state {
            case nil:
                if canFace {
                    ActionButton(
                        title: faceToFace ? "Side by side" : "Face to face", symbol: "arrow.triangle.2.circlepath",
                        primary: false
                    ) {
                        faceToFace.toggle()
                    }
                }
                if table.finished {
                    rematch
                } else {
                    if !canFace {
                        Label("Move \(table.sequence)", systemImage: "square.grid.3x3")
                            .font(.label(15)).foregroundStyle(Color.mutedInk)
                    }
                    Spacer()
                    ActionButton(title: "New game", symbol: "arrow.clockwise", primary: false) {
                        game.send(.rematch)
                    }
                    .frame(maxWidth: 158)
                    .keyboardShortcut("r", modifiers: .command)
                }
            case .offered:
                ActionButton(title: "Decline", primary: false) { game.send(.declineRematch) }
                ActionButton(title: "Accept rematch") { game.send(.rematch) }
            case .offering:
                Text("Rematch requested…").font(.label(17)).foregroundStyle(Color.pine)
            case .connected:
                if table.finished && !table.pending {
                    receipt
                    rematch
                } else {
                    Label("Connected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.pine).font(.label(15))
                    Spacer()
                    receipt
                }
            default:
                let paused = nearby?.state == .paused
                if paused && table.finished && !table.pending { receipt }
                ActionButton(title: paused ? "Reconnect" : "Stop searching", primary: paused) {
                    game.send(paused ? .reconnect : .pause)
                }
                if !table.finished {
                    ActionButton(title: "Continue vs AI", primary: false) {
                        // Stop recovery before asking for a separate local save.
                        // The worker rechecks that no human peer is connected.
                        if !paused { game.send(.pause) }
                        game.page = .copy
                    }
                }
            }
        }
    }

    private var rematch: some View {
        ActionButton(title: "Rematch", symbol: "arrow.clockwise") { game.send(.rematch) }
            .keyboardShortcut("r", modifiers: .command)
    }
}

struct CopyPage: View {
    @Environment(Game.self) private var game

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.on.square").font(.system(size: 40)).foregroundStyle(Color.pine)
            Text("Continue with AI?").font(.display(26))
            Text(
                "Start a separate game from this position against Medium AI. Your shared match stays saved. Moves in this copy can’t be merged back."
            )
            .font(.system(size: 17)).multilineTextAlignment(.center)
            ActionButton(title: "Create AI copy") {
                game.page = .main
                game.send(.branch)
            }
            ActionButton(title: "Cancel", primary: false) { game.back() }.keyboardShortcut(.cancelAction)
        }
        .padding(24)
        .frame(maxWidth: 460)
    }
}
