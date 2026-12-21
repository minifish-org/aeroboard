import SwiftUI

@MainActor @Observable
final class Game {
    enum Page { case main, rules, saves, manage, copy }
    var page = Page.main {
        didSet {
            #if os(macOS)
                if page != .manage { importMessage = nil }
            #endif
        }
    }
    private let sound = SoundPlayer()
    private var audible = true
    var soundsEnabled = !UserDefaults.standard.bool(forKey: "muteSounds") {
        didSet {
            UserDefaults.standard.set(!soundsEnabled, forKey: "muteSounds")
            if !soundsEnabled { sound.stop() } else if audible { sound.play([.settle]) }
        }
    }

    func setAudible(_ active: Bool) {
        audible = active
        if !active { sound.stop() }
    }

    var selected = GameKind.reversi
    var level = Level.medium
    #if os(iOS)
        let shop = GameStore()
        var showUnlock = false
        private let usesStoreKit: Bool
    #else
        var showImport = false
        private(set) var importing = false
        private(set) var importMessage: String?
    #endif
    private(set) var screen: Screen
    @ObservationIgnored private var engine: Engine?

    init() {
        #if os(macOS)
            // Mac includes every game and never contacts the App Store.
            let initial = GameAccess.full
        #else
            var fixture: GameAccess?
            #if DEBUG
                // Only the separately identified UI test app can have a fixed role.
                if Bundle.main.bundleIdentifier == "org.minifish.aeroboard.testing" {
                    switch ProcessInfo.processInfo.environment["AEROBOARD_TEST_ACCESS"] {
                    case "full": fixture = .full
                    case "free": fixture = .free
                    default: break
                    }
                }
            #endif
            usesStoreKit = fixture == nil
            let initial = fixture ?? .free
        #endif
        screen = Screen(table: nil, nearby: nil, games: [], damaged: 0, note: "", access: initial)
        engine = Engine(store: Store(directory: Self.saveDirectory), access: initial) { [weak self] screen in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if screen.table != nil || screen.fleet != nil || screen.route != nil { self.selected = screen.kind }
                if self.soundsEnabled && self.audible {
                    self.sound.play(GameSound.changes(from: self.screen, to: screen))
                }
                self.screen = screen
            }
        }
        #if os(iOS)
            shop.onChange = { [weak self] access in self?.engine?.updateAccess(access) }
        #endif
    }

    deinit {
        sound.stop()
        engine?.send(.stop)
    }

    #if os(iOS)
        func observePurchases() async {
            if usesStoreKit { await shop.observe() }
        }

        func refreshPurchases() async {
            if usesStoreKit { await shop.refresh() }
        }
    #else
        var canImport: Bool {
            !importing && !showImport && (page == .main || page == .saves || page == .manage)
                && screen.nearby == nil && screen.table == nil && screen.fleet == nil && screen.route == nil
        }

        // Suggest the pre-sandbox location to the system picker. Only the
        // folder the player actually selects will be read.
        static let previousSupportFolder: URL? = {
            #if DEBUG
                if ProcessInfo.processInfo.environment["AEROBOARD_SAVES"] != nil {
                    return saveDirectory.deletingLastPathComponent()
                }
            #endif
            guard let id = Bundle.main.bundleIdentifier else { return nil }
            return FileManager.default.homeDirectory(forUser: NSUserName())?
                .appending(path: "Library/Application Support/\(id)", directoryHint: .isDirectory)
        }()

        func importGames(_ selection: Result<URL, Error>) {
            guard let engine, !importing else { return }
            importing = true
            importMessage = nil
            page = .manage
            Task {
                defer { importing = false }
                do {
                    let report = try await engine.importGames(from: selection.get())
                    importMessage = report.message
                } catch {
                    importMessage = String(
                        localized: "Couldn’t open this folder. Choose your AeroBoard Matches folder and try again.")
                }
            }
        }
    #endif

    private static var saveDirectory: URL {
        #if DEBUG
            if let override = ProcessInfo.processInfo.environment["AEROBOARD_SAVES"] {
                return URL(
                    filePath: override, relativeTo: URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory))
            }
        #endif
        let identifier = Bundle.main.bundleIdentifier ?? "org.minifish.aeroboard"
        return URL.applicationSupportDirectory.appending(path: "\(identifier)/Matches")
    }

    func send(_ command: Command) {
        if case .home = command { sound.stop() }
        engine?.send(command)
    }

    func open(_ item: SavedGame) {
        selected = item.kind
        page = .main
        send(.resume(item.id))
    }

    func back() {
        if page != .main { page = .main } else { send(.home) }
    }
}
