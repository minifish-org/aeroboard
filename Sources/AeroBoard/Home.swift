import ImageIO
import SwiftUI

struct GamePicker: View {
    static let height: CGFloat = 52
    let selected: GameKind
    let select: (GameKind) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(spacing: 0) {
                ForEach([GameKind.reversi, .fleet, .route], id: \.self) { kind in
                    let active = selected == kind
                    Button {
                        select(kind)
                    } label: {
                        HStack(spacing: 5) {
                            if width >= 394 {
                                Image(
                                    systemName: kind == .fleet
                                        ? "ferry.fill" : kind == .route ? "airplane" : "circle.lefthalf.filled"
                                )
                                .accessibilityHidden(true)
                            }
                            Text(kind.title)
                        }
                        .font(.label(width >= 428 ? 16 : 15)).lineLimit(1).minimumScaleFactor(0.86)
                        .foregroundStyle(active ? Color.card : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: Self.height - 8)
                        .background(active ? Color.ink : Color.clear, in: .rect(cornerRadius: 14))
                        .padding(.vertical, 4)
                        .padding(.horizontal, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    .accessibilityIdentifier(kind.rawValue)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .background(Color.ink.opacity(0.075), in: .rect(cornerRadius: 18))
        }
        .frame(height: Self.height)
    }
}

struct Home: View {
    @Environment(Game.self) private var game
    @State private var choosePlayers = false

    private let primaryHeight: CGFloat = 81
    private let rowHeight: CGFloat = 66
    private let tabHeight = GamePicker.height

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let wide = size.width >= 740 && size.width > size.height
            let compact = !wide && size.height < 710
            let spacing: CGFloat = compact ? 10 : 15
            // Center against the full menu, including the 44-point difficulty picker.
            // Fleet Duel has one fewer action. Changing tabs must not move the controls.
            let rows: CGFloat = game.screen.resumeGames.isEmpty ? 2 : 3
            let menu = primaryHeight + rows * (rowHeight + spacing) + 44 + 12
            if wide {
                wideHome(size, menu: menu, spacing: spacing)
            } else {
                stackedHome(size, compact: compact, menu: menu, spacing: spacing)
            }
        }
    }

    private func wideHome(_ size: CGSize, menu: CGFloat, spacing: CGFloat) -> some View {
        let width = min(1180, size.width - 64)
        let column = min(430, max(308, width * 0.37))
        let gap = width * 0.033
        let art = width - column - gap
        let height = max(330, art * 2 / 3)
        let picker = min(width * 0.55, 478)
        let inset = max(16, (size.height - tabHeight - 30 - max(menu, height)) / 2)
        return VStack(spacing: 30) {
            HStack(spacing: 18) {
                brand(large: true)
                Spacer(minLength: 4)
                gamePicker.frame(width: picker)
                optionsMenu
                HelpButton()
            }
            .frame(width: width)
            menuArea(width: width, available: size.width, bottom: 16) {
                HStack(alignment: .top, spacing: gap) {
                    cover(width: art, height: height)
                        .padding(.top, max(0, (menu - height) / 2))
                    options(spacing: spacing).frame(width: column)
                        .padding(.top, max(0, (height - menu) / 2))
                }
            }
        }
        .padding(.top, inset)
    }

    private func stackedHome(_ size: CGSize, compact: Bool, menu: CGFloat, spacing: CGFloat) -> some View {
        let width = min(size.width - 40, size.width >= 640 ? 660 : 468)
        let gap: CGFloat = compact ? 10 : 18
        let margin: CGFloat = compact ? 8 : 18
        let remaining = size.height - 44 - tabHeight - 3 * gap - menu
        let minimumCover = width * (compact ? 0.28 : 0.35)
        let height = min(width * 2 / 3, max(minimumCover, remaining - 2 * margin))
        return VStack(spacing: gap) {
            HStack {
                brand(large: width >= 500)
                Spacer()
                optionsMenu
                HelpButton().padding(.trailing, -7)
            }
            .frame(width: width)
            gamePicker.frame(width: width)
            menuArea(width: width, available: size.width, bottom: margin) {
                VStack(spacing: gap) {
                    cover(width: width, height: height)
                    options(spacing: spacing)
                }
            }
        }
        .padding(.top, max(margin, (remaining - height) / 2))
    }

    private func menuArea(
        width: CGFloat, available: CGFloat, bottom: CGFloat, @ViewBuilder content: () -> some View
    ) -> some View {
        ScrollView {
            // A persistent Mac scroll bar can take 17 points from the scroll view.
            // Align to the same leading edge as the stationary header above it.
            content()
                .frame(width: width)
                .padding(.leading, (available - width) / 2)
                .padding(.bottom, bottom)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .id(game.selected)
    }

    private var optionsMenu: some View {
        Menu {
            SoundToggle()
            if !game.screen.games.isEmpty {
                Button {
                    game.page = .manage
                } label: {
                    Label("Manage saved games", systemImage: "tray.full")
                }
                .accessibilityIdentifier("Manage saved games")
            }
        } label: {
            Image(systemName: "gearshape").font(.system(size: 22, weight: .medium))
                .frame(width: 44, height: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .foregroundStyle(Color.pine)
        .accessibilityLabel("Options")
        .accessibilityIdentifier("Options")
    }

    private func brand(large: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "airplane")
                .rotationEffect(.degrees(-24))
                .font(.system(size: large ? 31 : 26, weight: .bold))
                .foregroundStyle(Color.pine)
                .accessibilityHidden(true)
            Text("AeroBoard").font(.display(large ? 34 : 27))
        }
    }

    private func cover(width: CGFloat, height: CGFloat) -> some View {
        Cover(kind: game.selected).frame(width: width, height: height)
            .allowsHitTesting(false)
    }

    private func options(spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            if !game.screen.note.isEmpty { Notice(text: game.screen.note) }
            let route = game.selected == .route
            let guest = !game.screen.access.canStart(game.selected)
            homeButton(
                "Nearby", "person.3.fill",
                subtitle: guest
                    ? String(localized: "Join any game for free by invitation")
                    : String(localized: "Invite friends or join any game"),
                primary: true
            ) {
                game.send(.nearby(game.selected))
            }
            let games = game.screen.resumeGames
            if let first = games.first {
                let summary = games.count == 1 ? first.title : String(localized: "\(games.count) recent games")
                homeButton("Resume", "clock.arrow.circlepath", subtitle: summary) {
                    if games.count == 1 {
                        game.open(first)
                    } else {
                        game.page = .saves
                    }
                }
            }
            if guest {
                #if os(iOS)
                    homeButton(
                        "Unlock both games", "lock.open",
                        subtitle: route
                            ? String(localized: "Invite friends or share one device")
                            : String(localized: "Invite friends · One-time purchase")
                    ) {
                        game.showUnlock = true
                    }
                #endif
            } else if route {
                homeButton(
                    "Same device", "arrow.triangle.2.circlepath",
                    subtitle: String(localized: "2–4 players · Pass and play")
                ) {
                    choosePlayers = true
                }
                .confirmationDialog("How many airlines?", isPresented: $choosePlayers, titleVisibility: .visible) {
                    ForEach(2...4, id: \.self) { count in
                        Button("\(count) players") { game.send(.localRoute(count)) }
                    }
                }
            }
            if game.selected == .reversi {
                homeButton(
                    "Same device", "rectangle.split.2x1.fill", subtitle: String(localized: "Two players · One board")
                ) {
                    game.send(.sameDevice)
                }
            }
            if game.selected != .reversi {
                introduction(route: route)
            } else {
                VStack(spacing: 0) {
                    homeButton("Play AI", "cpu") { game.send(.new(game.level)) }
                        .keyboardShortcut("n", modifiers: .command)
                    difficulty.padding([.bottom, .horizontal], 12)
                }
                .background(Color.card, in: .rect(cornerRadius: 21))
                .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(Color.edge) }
            }
            if game.screen.damaged > 0 {
                Notice(
                    text: String(
                        localized: "Couldn’t read \(game.screen.damaged) saved game(s). The files are unchanged."))
            }
        }
    }

    private var gamePicker: some View {
        GamePicker(selected: game.selected) { game.selected = $0 }
    }

    private func introduction(route: Bool) -> some View {
        Button {
            game.page = .rules
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(route ? String(localized: "Build an airline") : String(localized: "Hide three ships")).font(
                        .label(21))
                    Text(
                        route
                            ? String(
                                localized: "Send one plane or pass. Win with the most ticket money after airport fees.")
                            : String(
                                localized: "Take turns firing. Follow the ripples to find and sink the other fleet.")
                    )
                    .font(.system(size: 15)).foregroundStyle(Color.mutedInk)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.label(16)).foregroundStyle(Color.pine)
            }
            .padding(18).frame(minHeight: 108)
            .background(Color.card, in: .rect(cornerRadius: 21))
            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(Color.edge) }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityLabel(route ? String(localized: "AeroRoute rules") : String(localized: "Fleet Duel rules"))
    }

    private func homeButton(
        _ title: String, _ icon: String, subtitle: String? = nil,
        primary: Bool = false, action: @escaping () -> Void
    ) -> some View {
        let bordered = !primary && title != "Play AI"
        let label = LocalizedStringKey(title)
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 23, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(primary ? Color.gold : Color.pine)
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.label(21))
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 14, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .foregroundStyle(primary ? Color.card.opacity(0.91) : Color.mutedInk)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.label(16))
                    .foregroundStyle(primary ? Color.card : Color.pine)
            }
            .padding(.horizontal, 18)
            .frame(height: primary ? primaryHeight : rowHeight)
            .foregroundStyle(primary ? Color.card : Color.ink)
            .background(primary ? Color.pine : Color.card, in: .rect(cornerRadius: 21))
            .overlay {
                if bordered { RoundedRectangle(cornerRadius: 21).strokeBorder(Color.edge).allowsHitTesting(false) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityLabel(label)
        .accessibilityIdentifier(title)
        .accessibilityValue(subtitle ?? "")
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
                .accessibilityLabel(level.name + (selected ? String(localized: ", selected") : ""))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI difficulty")
    }
}

struct Cover: View {
    let kind: GameKind
    // The illustration is a standalone bundle resource on both platforms.
    // Load it off the main actor once, even when returning from several games.
    private static func load(_ name: String) -> Task<CGImage?, Never> {
        Task.detached { () -> CGImage? in
            guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
                let source = CGImageSourceCreateWithURL(url as CFURL, nil)
            else { return nil }
            return CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
    }
    private static let alpine = load("Alpine")
    private static let harbor = load("Harbor")
    private static let airways = load("Airways")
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
                        .frame(width: width, height: geometry.size.height, alignment: kind == .reversi ? .top : .center)
                        .clipped()
                }
                LinearGradient(
                    colors: [.clear, Color(hex: 0x002E33).opacity(0.84)],
                    startPoint: UnitPoint(x: 0.5, y: 0.46), endPoint: .bottom)
                HStack(alignment: .bottom, spacing: 0) {
                    Text(kind.title)
                        .font(.display(width * 0.131))
                        .tracking(-1.6)
                        .foregroundStyle(Color.paper)
                        .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    if kind == .reversi {
                        HStack(spacing: -diameter * 0.28) {
                            Disc(side: .white, size: diameter).offset(y: -diameter * 0.15)
                            Disc(side: .black, size: diameter)
                        }
                        .rotation3DEffect(.degrees(24), axis: (x: 1, y: 0, z: 0))
                    }
                }
                .padding(.horizontal, width * 0.053)
                .padding(.bottom, width * 0.046)
            }
            .clipShape(.rect(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.edge) }
            .shadow(color: Color.ink.opacity(0.13), radius: 8, y: 4)
        }
        .task {
            switch kind {
            case .route: image = await Self.airways.value
            case .fleet: image = await Self.harbor.value
            case .reversi: image = await Self.alpine.value
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(.isHeader)
    }
}

#if os(macOS)
    /// Available even when a new sandbox has no games and Home has no Resume button.
    struct SavedGameCommands: Commands {
        @FocusedValue(Game.self) private var game

        var body: some Commands {
            CommandGroup(after: .newItem) {
                Button("Import Saved Games…") { game?.showImport = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(game?.canImport != true)
            }
        }
    }

    extension Store.ImportReport {
        var message: String {
            if self == Self() {
                return String(localized: "No games found. Choose the Matches folder from your old AeroBoard library.")
            }
            var lines: [String] = []
            if imported > 0 {
                lines.append(
                    imported == 1
                        ? String(localized: "Imported 1 game.") : String(localized: "Imported \(imported) games."))
            }
            if identical > 0 { lines.append(String(localized: "\(identical) already saved.")) }
            if conflicts > 0 {
                lines.append(
                    conflicts == 1
                        ? String(localized: "Kept 1 different local copy.")
                        : String(localized: "Kept \(conflicts) different local copies."))
            }
            if unreadable > 0 {
                let files = unreadable == 1 ? String(localized: "file") : String(localized: "files")
                lines.append(String(localized: "Skipped \(unreadable) unreadable or incompatible \(files)."))
            }
            if failed > 0 {
                lines.append(String(localized: "Couldn’t save \(failed). Check free space and try again."))
            }
            return lines.joined(separator: " ")
        }
    }
#endif

struct LibraryPage: View {
    @Environment(Game.self) private var game

    @State private var expanded = false
    private var managing: Bool { game.page == .manage }

    var body: some View {
        let active = game.screen.resumeGames
        VStack(spacing: 16) {
            Header(title: managing ? String(localized: "Saved games") : String(localized: "Resume"))
            if !game.screen.note.isEmpty { Notice(text: game.screen.note) }
            #if os(macOS)
                if game.importing {
                    ProgressView("Checking saved games…")
                } else if let message = game.importMessage {
                    Text(message).font(.label(15)).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("Import result")
                }
            #endif
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(active) { item in
                        row(item, canHide: true)
                    }
                    if managing {
                        let ids = Set(active.map(\.id))
                        let other = game.screen.games.filter { !ids.contains($0.id) }
                        if !other.isEmpty {
                            Button {
                                expanded.toggle()
                            } label: {
                                HStack {
                                    Text("Other saves (\(other.count))")
                                    Spacer()
                                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                                        .accessibilityHidden(true)
                                }
                                .font(.label(16)).foregroundStyle(Color.pine)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(Press())
                            .accessibilityIdentifier("Other saves")
                            .accessibilityValue(
                                expanded ? String(localized: "Expanded") : String(localized: "Collapsed"))
                            if expanded {
                                ForEach(other) { item in
                                    row(item, canHide: false)
                                }
                            }
                        }
                    }
                }
            }
            #if os(macOS)
                if managing {
                    ActionButton(
                        title: String(localized: "Import saved games…"), symbol: "square.and.arrow.down", primary: false
                    ) {
                        game.showImport = true
                    }
                    .disabled(!game.canImport)
                }
            #endif
        }
        .padding(16)
        .frame(maxWidth: 520)
        .onChange(of: active.isEmpty) { _, empty in
            if empty && !managing { game.back() }
        }
    }

    private func row(_ item: SavedGame, canHide: Bool) -> some View {
        let code = String(item.id.prefix(4)).uppercased()
        return HStack(spacing: 6) {
            Button {
                game.open(item)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.label(17))
                        Text(item.detail).font(.system(size: 13)).foregroundStyle(Color.mutedInk)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(item.score).font(.label(17))
                        if item.isNearby {
                            Text(code).font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(Color.mutedInk)
                        }
                    }
                    Image(systemName: "chevron.right").font(.label(14)).foregroundStyle(Color.pine)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityLabel("\(item.title), \(item.detail), \(item.scoreLabel)")
            .accessibilityValue(item.isNearby ? String(localized: "Game \(code)") : "")
            if canHide {
                Button {
                    game.send(.hide(item.id))
                } label: {
                    Image(systemName: "archivebox").frame(width: 44, height: 44)
                }
                .buttonStyle(Press()).foregroundStyle(Color.pine)
                .accessibilityLabel("Hide from Resume")
                .accessibilityHint("You can reopen this game under Options, Manage saved games.")
                .accessibilityIdentifier("Hide from Resume")
                .help("Hide from Resume")
                .padding(.trailing, 6)
            }
        }
        .background(Color.card, in: .rect(cornerRadius: 17))
        .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Color.edge).allowsHitTesting(false) }
    }
}

struct RulesPage: View {
    @Environment(Game.self) private var game
    var body: some View {
        VStack(spacing: 12) {
            Header(title: String(localized: "How to play"))
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    if game.selected == .route {
                        RouteGuide()
                    } else if game.selected == .fleet {
                        Text("Fleet Duel").font(.display(32))
                        Text("Two players, two devices. Sink your opponent’s three ships first.")
                        FleetLegend()
                        rule(
                            String(localized: "Hide your ships"),
                            String(
                                localized:
                                    "Drag the Flagship (4 squares), Cutter (3) or Scout (2). You can also select a ship and tap open water to move it. Rotate turns the ship. Ships can touch but cannot overlap. Tap Ready to lock your fleet."
                            )
                        )
                        rule(
                            String(localized: "Two charts"),
                            String(
                                localized:
                                    "In a wide landscape window, aim on Targets and track incoming shots on My fleet. In a smaller window, switch charts with the two buttons."
                            )
                        )
                        rule(
                            String(localized: "Take a shot"),
                            String(
                                localized:
                                    "The inviter goes first. Choose a square on Targets, then tap Fire. Players alternate after every shot, even a hit. Tap a marker on your turn to review an earlier shot."
                            )
                        )
                        rule(
                            String(localized: "Follow the ripples"),
                            String(
                                localized:
                                    "A blue ripple means a ship is one square up, down, left or right. A white dot means clear water. A red cross marks a hit. Ripples still count damaged and sunken ships."
                            )
                        )
                        rule(
                            String(localized: "Keep your fleet private"),
                            String(
                                localized:
                                    "Your fleet stays on your device. Each shot reveals just its result. Both layouts are checked and shown when the game ends. A rematch swaps who fires first."
                            )
                        )
                        #if os(macOS)
                            rule(
                                String(localized: "Keyboard"),
                                String(
                                    localized:
                                        "Use arrows and Return to place a ship or aim. Press R to rotate, S to shuffle and Space to fire. Escape goes back."
                                )
                            )
                        #endif
                    } else {
                        Text("Reversi").font(.display(32))
                        Text("Finish with more discs of your color. Black goes first.")
                        example
                        rule(
                            String(localized: "Same device"),
                            String(
                                localized:
                                    "Take turns on one board. Player 1 starts as Black. The highlighted score shows whose turn it is. A rematch swaps colors. On iPad, choose Face to face to read the score from both ends."
                            )
                        )
                        rule(
                            String(localized: "Place a disc"),
                            String(
                                localized:
                                    "Choose a gold ring. Your new disc must trap at least one opposing disc in a straight line between two of yours."
                            )
                        )
                        rule(
                            String(localized: "Flip every line"),
                            String(
                                localized:
                                    "All trapped discs change color, including diagonal lines. A gold dot marks the last move."
                            ))
                        rule(
                            String(localized: "Pass and finish"),
                            String(
                                localized:
                                    "If you have no legal move, you pass automatically. When neither side can play, count the discs. Equal scores are a draw."
                            )
                        )
                        #if os(macOS)
                            rule(
                                String(localized: "Keyboard"),
                                String(
                                    localized:
                                        "Use the arrows to move and Return to play. Escape goes back. Press ⌘R for a fresh board or ⌘N from Home to play AI."
                                )
                            )
                        #endif
                    }
                }
                .font(.system(size: 17))
                .padding(.horizontal, 5)
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack {
                SoundToggle().fixedSize()
                Spacer()
                PrivacyButton()
            }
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
