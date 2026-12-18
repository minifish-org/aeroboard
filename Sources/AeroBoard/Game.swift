import SwiftUI

@MainActor @Observable
final class Game {
    enum Page { case main, rules, saves, copy }
    var page = Page.main
    var selected = GameKind.reversi
    var level = Level.medium
    private(set) var screen = Screen(table: nil, nearby: nil, games: [], damaged: 0, note: "")
    @ObservationIgnored private var engine: Engine?

    init() {
        engine = Engine(store: Store(directory: Self.saveDirectory)) { [weak self] screen in
            DispatchQueue.main.async { [weak self] in self?.screen = screen }
        }
    }

    deinit { engine?.send(.stop) }

    private static var saveDirectory: URL {
        #if DEBUG
            if let override = ProcessInfo.processInfo.environment["AEROBOARD_SAVES"] {
                return URL(
                    filePath: override, relativeTo: URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory))
            }
        #endif
        return URL.applicationSupportDirectory.appending(path: "org.minifish.aeroboard/Matches")
    }

    func send(_ command: Command) { engine?.send(command) }

    func back() {
        if page != .main { page = .main } else { send(.home) }
    }
}
