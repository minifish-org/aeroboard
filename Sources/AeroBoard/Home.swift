import ImageIO
import SwiftUI

struct Home: View {
    @Environment(Game.self) private var game

    var body: some View {
        GeometryReader { geometry in
            let available = geometry.size
            let compact = available.height < 690
            let inset: CGFloat = compact ? 16 : 20
            let width = min(available.width - 2 * inset, 468)
            let saved = !game.screen.games.isEmpty
            let artHeight = min(width * 2 / 3, max(160, available.height - (saved ? 388 : 334)))
            ScrollView {
                VStack(spacing: compact ? 13 : 19) {
                    HStack(spacing: 8) {
                        Image(systemName: "airplane")
                            .rotationEffect(.degrees(-24))
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(Color.pine)
                            .accessibilityHidden(true)
                        Text("AeroBoard")
                            .font(.display(27))
                        Spacer()
                        HelpButton().padding(.trailing, -7)
                    }
                    Cover().frame(width: width, height: artHeight)
                    if !game.screen.note.isEmpty {
                        Notice(text: game.screen.note)
                    }
                    homeButton("Nearby", "person.2.fill", subtitle: "Play together, even offline", primary: true) {
                        game.send(.nearby)
                    }
                    if saved {
                        homeButton("Resume", "clock.arrow.circlepath") { game.page = .saves }
                    }
                    VStack(spacing: 0) {
                        homeButton("Play AI", "cpu") {
                            game.send(.new(game.level))
                        }
                        .keyboardShortcut("n", modifiers: .command)
                        difficulty.padding([.bottom, .horizontal], 12)
                    }
                    .background(Color.card, in: .rect(cornerRadius: 21))
                    .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(Color.edge) }
                    if game.screen.damaged > 0 {
                        Notice(text: "Couldn’t read \(game.screen.damaged) saved game(s). The files are unchanged.")
                    }
                }
                .frame(width: width)
                .padding(.vertical, compact ? 9 : 20)
                .frame(maxWidth: .infinity, minHeight: available.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func homeButton(
        _ title: String, _ icon: String, subtitle: String? = nil,
        primary: Bool = false, action: @escaping () -> Void
    ) -> some View {
        let resume = title == "Resume"
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 23, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(primary ? Color.gold : Color.pine)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.label(21))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.card.opacity(0.91))
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.label(16))
                    .foregroundStyle(primary ? Color.card : Color.pine)
            }
            .padding(.horizontal, 18)
            .frame(height: primary ? 81 : 66)
            .foregroundStyle(primary ? Color.card : Color.ink)
            .background(primary ? Color.pine : Color.card, in: .rect(cornerRadius: 21))
            .overlay { if resume { RoundedRectangle(cornerRadius: 21).strokeBorder(Color.edge) } }
        }
        .buttonStyle(Press())
        .accessibilityLabel(title)
        .accessibilityIdentifier(title)
    }

    private var difficulty: some View {
        HStack(spacing: 3) {
            ForEach(Level.allCases, id: \.self) { level in
                let selected = game.level == level
                Button {
                    game.level = level
                } label: {
                    Text(level.name)
                        .font(.label(16))
                        .foregroundStyle(selected ? Color.pine : Color.mutedInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? Color.mint : Color.clear, in: .rect(cornerRadius: 12))
                        .overlay {
                            if selected { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.pine, lineWidth: 1.5) }
                        }
                }
                .buttonStyle(Press())
                .accessibilityIdentifier(level.name)
                .accessibilityLabel(level.name + (selected ? ", selected" : ""))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI difficulty")
    }
}

private struct Cover: View {
    // The illustration is a standalone bundle resource on both platforms.
    // Load it off the main actor once, even when returning from several games.
    private static let landscape = Task.detached { () -> CGImage? in
        guard let url = Bundle.main.url(forResource: "Alpine", withExtension: "jpg"),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
    @State private var image: CGImage?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let diameter = width * 0.185
            ZStack(alignment: .bottom) {
                Color.pine
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: geometry.size.height, alignment: .top)
                        .clipped()
                }
                LinearGradient(
                    colors: [.clear, Color(hex: 0x002E33).opacity(0.84)],
                    startPoint: UnitPoint(x: 0.5, y: 0.46), endPoint: .bottom)
                HStack(alignment: .bottom, spacing: 0) {
                    Text("Reversi")
                        .font(.display(width * 0.145))
                        .tracking(-1.6)
                        .foregroundStyle(Color.paper)
                        .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    HStack(spacing: -diameter * 0.28) {
                        Disc(side: .white, size: diameter).offset(y: -diameter * 0.15)
                        Disc(side: .black, size: diameter)
                    }
                    .rotation3DEffect(.degrees(24), axis: (x: 1, y: 0, z: 0))
                }
                .padding(.horizontal, width * 0.053)
                .padding(.bottom, width * 0.046)
            }
            .clipShape(.rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.edge) }
            .shadow(color: Color.ink.opacity(0.13), radius: 8, y: 4)
        }
        .task { image = await Self.landscape.value }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reversi")
        .accessibilityAddTraits(.isHeader)
    }
}

struct LibraryPage: View {
    @Environment(Game.self) private var game

    var body: some View {
        VStack(spacing: 16) {
            Header(title: "Saved games")
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(game.screen.games) { item in
                        let detail = (item.finished ? "Final" : "Move \(item.sequence)") + " · You are " + item.us.name
                        Button {
                            game.page = .main
                            game.send(.resume(item.id))
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title).font(.label(17))
                                    Text(detail).font(.system(size: 13)).foregroundStyle(Color.mutedInk)
                                }
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 5) {
                                    Text("\(item.black) – \(item.white)").font(.label(17))
                                    Text(item.id.prefix(4).uppercased()).font(.system(size: 13, design: .monospaced))
                                        .foregroundStyle(Color.mutedInk)
                                }
                                Image(systemName: "chevron.right").font(.label(14)).foregroundStyle(Color.pine)
                            }
                            .padding(16)
                            .background(Color.card, in: .rect(cornerRadius: 17))
                            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Color.edge) }
                        }
                        .buttonStyle(Press())
                        .accessibilityLabel(
                            "\(item.title), \(detail), game \(item.id.prefix(4).uppercased()), Black \(item.black), White \(item.white)"
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: 520)
    }
}

struct RulesPage: View {
    var body: some View {
        VStack(spacing: 12) {
            Header(title: "How to play")
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    Text("Reversi").font(.display(32))
                    Text("Finish with more discs of your color. Black goes first.")
                    example
                    rule(
                        "Place a disc",
                        "Choose a gold ring. Your new disc must trap at least one opposing disc in a straight line between two of yours."
                    )
                    rule(
                        "Flip every line",
                        "All trapped discs change color, including diagonal lines. A gold dot marks the last move.")
                    rule(
                        "Pass and finish",
                        "If you have no legal move, you pass automatically. When neither side can play, count the discs. Equal scores are a draw."
                    )
                    #if os(macOS)
                        rule(
                            "Keyboard",
                            "Use the arrows to move and Return to play. Escape goes back. Press ⌘R for a fresh board or ⌘N from Home to play AI."
                        )
                    #endif
                }
                .font(.system(size: 17))
                .padding(.horizontal, 5)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(16)
        .frame(maxWidth: 520)
    }

    private var example: some View {
        HStack(spacing: 8) {
            Disc(side: .black, size: 30)
            Disc(side: .white, size: 30)
            Target(size: 30)
            Image(systemName: "arrow.right").foregroundStyle(Color.paper).padding(.horizontal, 4)
            ForEach(0..<3, id: \.self) { _ in Disc(side: .black, size: 30) }
        }
        .frame(maxWidth: .infinity, minHeight: 84)
        .background(Color.pine, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Place Black next to White to enclose it between two black discs. All three turn black.")
    }

    private func rule(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.label(19)).foregroundStyle(Color.pine)
            Text(detail).fixedSize(horizontal: false, vertical: true)
        }
    }
}
