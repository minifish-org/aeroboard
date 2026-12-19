import SwiftUI

@MainActor @Observable
final class Game {
    enum Page { case main, rules, saves, copy }
    var page = Page.main
    var selected = GameKind.reversi
    var level = Level.medium
    #if os(iOS)
        let shop = GameStore()
        var showUnlock = false
        private let usesStoreKit: Bool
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
            DispatchQueue.main.async { [weak self] in self?.screen = screen }
        }
        #if os(iOS)
            shop.onChange = { [weak self] access in self?.engine?.updateAccess(access) }
        #endif
    }

    deinit { engine?.send(.stop) }

    #if os(iOS)
        func observePurchases() async {
            if usesStoreKit { await shop.observe() }
        }

        func refreshPurchases() async {
            if usesStoreKit { await shop.refresh() }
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

    func send(_ command: Command) { engine?.send(command) }

    func back() {
        if page != .main { page = .main } else { send(.home) }
    }
}
