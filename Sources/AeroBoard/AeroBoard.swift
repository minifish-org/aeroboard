import SwiftUI

@main
struct AeroBoardApp: App {
    var body: some Scene {
        #if os(macOS)
            Window("AeroBoard", id: "aeroboard") {
                Root()
                    .frame(minWidth: 360, minHeight: 545)
            }
            .windowResizability(.contentMinSize)
            .defaultSize(width: 1080, height: 752)
            .windowStyle(.hiddenTitleBar)
            .commands { SavedGameCommands() }
        #else
            WindowGroup { Root() }
        #endif
    }
}

private struct Root: View {
    @Environment(\.scenePhase) private var phase
    @State private var game = Game()

    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()
            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(game)
        .preferredColorScheme(.light)
        .foregroundStyle(Color.ink)
        .tint(.pine)
        #if os(iOS)
            .sheet(isPresented: $game.showUnlock) { UnlockSheet(shop: game.shop) }
            .task { await game.observePurchases() }
        #else
            .focusedSceneValue(game)
            .disabled(game.importing)
            .fileImporter(isPresented: $game.showImport, allowedContentTypes: [.folder]) { result in
                game.importGames(result)
            }
            .fileDialogDefaultDirectory(Game.previousSupportFolder)
            .fileDialogConfirmationLabel("Import")
            .fileDialogMessage("Choose your old AeroBoard Matches folder. Existing games will stay unchanged.")
        #endif
        .onChange(of: phase, initial: true) { _, phase in
            game.setAudible(phase == .active)
            if phase == .background { game.send(.suspend(true)) }
            if phase == .active {
                game.send(.suspend(false))
                #if os(iOS)
                    Task { await game.refreshPurchases() }
                #endif
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch game.page {
        case .rules: RulesPage()
        case .saves, .manage: LibraryPage()
        case .copy: CopyPage()
        case .main:
            if let room = game.screen.route, let table = room.table {
                RouteView(room: room, table: table)
                    .id(table.position.id)
                    #if os(iOS)
                        .privacySensitive()
                        .accessibilityHidden(phase != .active)
                        .allowsHitTesting(phase == .active)
                        .overlay {
                            if phase != .active { Color.paper.ignoresSafeArea() }
                        }
                    #endif
            } else if let table = game.screen.fleet, let nearby = game.screen.nearby {
                FleetView(table: table, lobby: nearby, note: game.screen.note)
                    .id(table.position.id)
                    #if os(iOS)
                        .privacySensitive()
                        .accessibilityHidden(phase != .active)
                        .allowsHitTesting(phase == .active)
                        .overlay {
                            if phase != .active {
                                Color.paper.ignoresSafeArea().overlay {
                                    Label("Fleet Duel", systemImage: "lock.fill").font(.display(27))
                                }
                            }
                        }
                    #endif
            } else if let table = game.screen.table {
                MatchView(table: table, nearby: game.screen.nearby, note: game.screen.note)
            } else if let nearby = game.screen.nearby {
                NearbyPage(lobby: nearby, note: game.screen.note)
            } else {
                Home()
            }
        }
    }
}

extension Color {
    init(hex: Int) {
        self.init(
            red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
            blue: Double(hex & 255) / 255)
    }

    static let paper = Color(hex: 0xFBF6EA)
    static let card = Color(hex: 0xFFFDFA)
    static let ink = Color(hex: 0x123439)
    static let mutedInk = Color(hex: 0x506865)
    static let pine = Color(hex: 0x06645B)
    static let mint = Color(hex: 0xE0EEE3)
    static let gold = Color(hex: 0xFFCE69)
    static let edge = Color.ink.opacity(0.13)
}

extension Font {
    static func display(_ size: CGFloat) -> Self {
        .system(size: size, weight: .bold, design: .serif)
    }

    static func label(_ size: CGFloat) -> Self {
        .system(size: size, weight: .semibold, design: .rounded)
    }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.76 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
    }
}

struct ActionButton: View {
    let title: String
    var symbol: String?
    var primary = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.label(16))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(primary ? Color.card : Color.pine)
            .background(primary ? Color.pine : Color.mint, in: .rect(cornerRadius: 15))
        }
        .buttonStyle(Press())
        .accessibilityLabel(title)
        .accessibilityIdentifier(title)
    }
}

struct HelpButton: View {
    @Environment(Game.self) private var game

    var body: some View {
        Button {
            game.page = .rules
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Color.pine)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(Press())
        .accessibilityLabel("How to play")
        .accessibilityIdentifier("How to play")
    }
}

struct Header: View {
    @Environment(Game.self) private var game
    let title: String
    var help = false

    var body: some View {
        HStack {
            Button {
                game.back()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.pine)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(Press())
            .accessibilityLabel("Back")
            .accessibilityIdentifier("Back")
            .keyboardShortcut(.cancelAction)
            Spacer()
            if help { HelpButton() }
        }
        .overlay {
            Text(title).font(.display(24)).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 43)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Small, on-demand receipt for comparing a recovered position in person.
struct GameDetails: View {
    let id, digest: String
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Image(systemName: "info.circle").font(.label(18))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityLabel("Game details")
        .accessibilityIdentifier("Game details")
        .popover(isPresented: $showing) {
            VStack(spacing: 12) {
                Text("Game \(id)").font(.display(22))
                Text("Position code \(digest)").font(.system(.body, design: .monospaced))
                    .accessibilityIdentifier("Position code")
                Button("Done") { showing = false }
                    .frame(minHeight: 44).keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("Close details")
            }
            .foregroundStyle(Color.ink)
            .padding(18)
            .background(Color.paper)
            .presentationCompactAdaptation(.popover)
        }
    }
}

struct Notice: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(Color(hex: 0x903B1F))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.gold.opacity(0.22), in: .rect(cornerRadius: 12))
    }
}
