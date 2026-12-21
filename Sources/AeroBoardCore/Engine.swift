import Foundation

enum Command: Sendable {
    case home
    case new(Level)
    case sameDevice
    case resume(String)
    case hide(String)
    case place(Stamp, Int)
    case rematch
    case nearby(GameKind)
    case localRoute(Int)
    case depart(Bytes)
    case plan(RouteTurn, [RouteAction])
    case arrange(Bytes, FleetLayout)
    case lockFleet(Bytes)
    case fire(Stamp, Int)
    case invite(GameKind, String)
    case confirm(String)
    case decline, declineRematch, reconnect, pause, branch
    case suspend(Bool)
    case stop
}

/// The only writer of game state. Commands, storage and radio events are serialized
/// off the main actor. Search works on a value copy and returns through the same queue.
final class Engine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.minifish.aeroboard.game", qos: .userInitiated)
    private let store: Store
    private let localServices = Radio.LocalServices()
    private let publish: @Sendable (Screen) -> Void
    private var library = Library()
    private var current: GameRecord?
    private var selection = GameKind.reversi
    private var kind: GameKind {
        if room != nil { return .route }
        return current?.kind ?? session?.kind ?? selection
    }
    private var access: GameAccess
    private var match: Match? { current?.discs }
    private var search: Task<Void, Never>?
    private var searchID: UUID?
    private var note = ""
    private var nearby = false
    private var radio: Radio?
    private var session: Session?
    private var room: RouteRoom?
    private var code: String?
    private var suspended = false
    private var resumeRadio = false
    private var stopped = false
    private var playable: Bool { !suspended && (!nearby || session?.phase == .playing) }

    init(store: Store, access: GameAccess = .free, publish: @escaping @Sendable (Screen) -> Void) {
        self.store = store
        self.access = access
        self.publish = publish
        send(.home)
    }

    func send(_ command: Command) {
        queue.async { self.perform { try self.handle(command) } }
    }

    #if os(macOS)
        /// The picker grants temporary read access. Keep the grant only for
        /// this operation and serialize it with normal game saves and loads.
        func importGames(from folder: URL) async throws -> Store.ImportReport {
            try await withCheckedThrowingContinuation { response in
                queue.async {
                    response.resume(
                        with: Result {
                            guard !self.stopped, self.current == nil, self.room == nil, !self.nearby else {
                                throw GameError.illegal
                            }
                            let scoped = folder.startAccessingSecurityScopedResource()
                            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                            let report = try self.store.importGames(from: folder)
                            self.library = try self.store.list()
                            self.note = ""
                            self.render()
                            return report
                        })
                }
            }
        }
    #endif

    /// Only the local StoreKit observer can change access. Invalidate an
    /// unstarted invitation on revocation, never a game already on disk.
    func updateAccess(_ value: GameAccess) {
        queue.async {
            guard !self.stopped, value != self.access else { return }
            self.access = value
            if !value.canStart(self.kind), self.current == nil,
                self.radio?.outgoing == true || self.room?.organizing == true
            {
                self.exitGame()
                self.note = String(localized: "Purchase access changed. You can still join a nearby game.")
            }
            self.render()
        }
    }

    private func perform(_ operation: () throws -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !stopped else { return }
        do {
            try operation()
            guard !stopped else { return }
            try advance()
        } catch {
            if let room, !room.organizing {
                room.fail(error)
            } else {
                if nearby { disconnect() }
                note =
                    (error as? GameError)?.errorDescription
                    ?? String(localized: "Couldn’t save or load this game. Reopen it from Home.")
            }
        }
        render()
    }

    private func render() {
        let search = lobby
        let route = room?.screen(search: search)
        publish(
            Screen(
                table: match.map { Table($0, playable: playable) }, nearby: route?.nearby ?? search,
                games: library.games, damaged: library.damaged, note: note.isEmpty ? route?.note ?? "" : note,
                access: access, kind: kind, fleet: current?.duel.map { FleetTable($0, playable: playable) },
                route: route))
    }

    private var lobby: Nearby? {
        guard nearby else { return nil }
        guard let radio else { return Nearby(state: .paused) }
        switch session?.phase {
        case .playing: return Nearby(state: .connected)
        case .offering: return Nearby(state: .offering)
        case .offered: return Nearby(state: .offered)
        case .starting: return Nearby(state: .synchronizing)
        case .verify(let incoming, let confirmed):
            return Nearby(
                state: .comparing, name: radio.chosen?.label, code: code,
                incoming: incoming, confirmed: confirmed)
        default:
            if current != nil { return Nearby(state: .reconnecting) }
            if let peer = radio.chosen { return Nearby(state: .contacting, name: peer.label) }
            return Nearby(state: .browsing, name: radio.me.label, peers: radio.players)
        }
    }

    private func disconnect(_ final: Message? = nil) {
        radio?.stop(final)
        radio = nil
        session = nil
        code = nil
    }

    private func exitGame() {
        cancelSearch()
        room?.stop(.leave)
        room = nil
        disconnect(current == nil ? .decline : .leave)
        nearby = false
        resumeRadio = false
        current = nil
        selection = .reversi
        note = ""
    }

    private func connect() throws {
        disconnect()
        nearby = true
        note = ""
        let radio = try Radio(queue: queue, saved: current, coordinator: room?.key) { [weak self] event in
            guard let self else { return }
            self.perform { try self.receive(event) }
        }
        self.radio = radio
        try radio.start(localServices: localServices, excluding: room?.seatedServices ?? [])
    }

    private func receive(_ event: Radio.Event) throws {
        guard let radio, !suspended else { return }
        switch event {
        case .players:
            if radio.chosen == nil {
                session = nil
                code = nil
            }
        case .secured(_, let pin, let code, let outgoing):
            self.code = code
            let game = room == nil ? current?.kind ?? selection : .route
            guard !outgoing || current != nil || access.canStart(game) else { throw GameError.illegal }
            var session = Session(local: radio.key, remote: pin, kind: game)
            if let first = try session.start(outgoing: outgoing, saved: current) { try radio.send(first) }
            self.session = session
        case .message(.leave), .message(.decline):
            disconnect()
            if current == nil {
                try connect()
                note = String(localized: "Invitation ended.")
            } else {
                note = String(localized: "The other player left. Reconnect when both players are ready.")
            }
        case .message(let message):
            guard var session else { throw GameError.invalid }
            let reply = try session.receive(message, store, &current)
            self.session = session
            if let reply { try radio.send(reply) }
            if current?.pending == false { radio.acknowledged() }
            if session.phase == .starting || session.phase == .playing { radio.lock() }
            note = message == .noRematch ? String(localized: "Rematch declined.") : ""
        case .lost:
            disconnect()
            if let current {
                if !current.finished || current.pending { try connect() }
            } else {
                try connect()
                note = String(localized: "Connection lost. Invite again when both players are ready.")
            }
        case .problem(.timeout) where current == nil:
            disconnect(.decline)
            try connect()
            note = String(localized: "Invitation timed out.")
        case .problem(let error): throw error
        }
    }

    private func start(_ game: Match) throws {
        try store.create(game)
        exitGame()
        current = .reversi(game)
    }

    private func openRoute(_ game: RouteMatch) throws {
        exitGame()
        let room = makeRoom(game: game)
        self.room = room
        try room.start()
    }

    private func makeRoom(game: RouteMatch? = nil, key: SigningKey? = nil) -> RouteRoom {
        RouteRoom(queue: queue, store: store, game: game, lobbyKey: key, localServices: localServices) { [weak self] in
            guard let self else { return }
            self.perform { try self.refreshGroup() }
        }
    }

    /// The lobby owns a single search. Only mutually verified AeroRoute
    /// channels move to the group. A guest never opens a second search.
    private func refreshGroup() throws {
        guard let room else { return }
        if room.empty {
            let reason = room.screen().note
            self.room = nil
            disconnect(.decline)
            nearby = true
            if suspended { resumeRadio = true } else { try connect() }
            note = reason
        } else if room.inviting {
            if radio == nil { try connect() }
        } else {
            disconnect(.decline)
            nearby = false
        }
    }

    private func handle(_ command: Command) throws {
        switch command {
        case .stop:
            exitGame()
            stopped = true
        case .suspend(let value):
            guard suspended != value else { return }
            suspended = value
            try room?.suspend(value)
            if value {
                cancelSearch()
                resumeRadio = radio != nil
                disconnect()
                if room?.empty == true { try refreshGroup() }
            } else if resumeRadio {
                resumeRadio = false
                try connect()
            }
        default:
            guard !suspended else { return }
            try handleActive(command)
        }
    }

    private func handleActive(_ command: Command) throws {
        // A guest still browses, accepts, reconnects and votes on a rematch
        // with the same people. Check the actual command, even from stale UI.
        switch command {
        case .localRoute:
            guard access.canStart(.route) else { return }
        case .rematch where room?.screen().table?.local == true:
            guard access.canStart(.route) else { return }
        default: break
        }
        switch command {
        case .home:
            exitGame()
            library = try store.list()
        case .nearby(let game):
            guard current == nil, room == nil, radio?.chosen == nil else { return }
            selection = game
            if !nearby { try connect() }
        case .new(let level): try start(Match(level))
        case .sameDevice: try start(Match(playerOne: .black))
        case .hide(let id):
            guard current == nil, room == nil, !nearby,
                let index = library.games.firstIndex(where: { $0.id == id && !$0.finished && !$0.hidden }),
                let bytes = Bytes(hex: id)
            else { return }
            try store.setHidden(true, id: bytes)
            library.games[index].hidden = true
            note = ""
        case .resume(let id):
            guard let bytes = Bytes(hex: id) else { throw GameError.damaged }
            let game = try store.loadRecord(bytes)
            if library.games.contains(where: { $0.id == id && $0.hidden }) {
                try store.setHidden(false, id: bytes)
            }
            if case .route(let saved) = game {
                try openRoute(saved)
                return
            }
            exitGame()
            nearby = game.key != nil
            current = game
            if nearby && (!game.finished || game.pending) { try connect() }
        case .localRoute(let count):
            let game = try RouteMatch(RouteSetup(count: count))
            try store.create(.route(game))
            try openRoute(game)
        case .invite(let game, let token):
            guard game == kind, access.canStart(game), current == nil, let radio, radio.chosen == nil,
                radio.players.contains(where: { $0.token == token })
            else { return }
            note = ""
            try radio.invite(token)
        case .confirm(let code):
            guard self.code == code, var session, case .verify(_, false) = session.phase else { return }
            let messages = try session.confirm(store, &current)
            self.session = session
            for message in messages { try radio?.send(message) }
            if session.phase == .starting { radio?.lock() }
        case .decline:
            if current == nil, radio?.chosen != nil {
                disconnect(.decline)
                try connect()
            }
        case .depart:
            guard access.canStart(.route), radio?.chosen == nil, let room else { return }
            try room.handle(command)
            try refreshGroup()
        case .reconnect where nearby:
            if !playable { try connect() }
        default:
            if let room { try room.handle(command) } else { try handleDuel(command) }
        }
    }

    private func handleDuel(_ command: Command) throws {
        switch command {
        case .place(let stamp, let square):
            guard playable, let match, match.stamp == stamp, !match.pending,
                match.humanTurn, match.board.applying(.place(square)) != nil
            else { return }
            try play(.place(square))
        case .arrange(let id, let placement):
            guard playable, var game = current?.duel, game.setup.id == id, !game.locked else { return }
            try store.update(&game) { try $0.arrange(placement) }
            current = .fleet(game)
            note = ""
        case .lockFleet(let id):
            // A shuffle or a move may already be queued when the player taps Ready.
            // Always lock the deployment from the engine, never a stale view copy.
            guard playable, var game = current?.duel, game.setup.id == id, !game.locked else { return }
            try store.update(&game) { try $0.lock() }
            current = .fleet(game)
            note = ""
        case .fire(let stamp, let square):
            guard playable, let game = current?.duel, game.stamp == stamp, !game.pending,
                game.sea.turn == game.us, game.sea.canFire(square)
            else { return }
            try playFleet(.fire(square))
        case .pause:
            if nearby && !playable {
                disconnect(.leave)
                note = String(localized: "Reconnect when both players are ready.")
            }
        case .branch:
            if nearby, radio == nil, let match, !match.board.finished {
                try start(match.branch(.medium))
            }
        case .rematch:
            if let game = match, game.sameDevice {
                try start(Match(playerOne: game.board.finished ? game.us.other : game.us))
            } else if let game = match, let level = game.level {
                try start(Match(level, us: game.board.finished ? game.us.other : .black))
            } else if current?.finished == true, current?.pending == false, var session,
                session.phase == .playing || session.phase == .offered
            {
                let reply = try session.rematch(store, &current)
                self.session = session
                try radio?.send(reply)
            }
        case .declineRematch:
            if session?.phase == .offered, let reply = try session?.declineRematch() { try radio?.send(reply) }
        default: break
        }
    }

    private func play(_ action: Action) throws {
        guard var game = match else { throw GameError.illegal }
        let step = try store.update(&game) { try $0.play(action) }
        current = .reversi(game)
        try radio?.send(.action(step))
        note = ""
    }

    private func playFleet(_ action: FleetAction) throws {
        guard var game = current?.duel, let radio else { throw GameError.illegal }
        let step = try store.update(&game) { try $0.play(action) }
        current = .fleet(game)
        try radio.send(.fleetStep(step))
        note = ""
    }

    private func advance() throws {
        if let session, case .joinedRoute(let inviter) = session.phase, let radio {
            let group = room ?? makeRoom(key: radio.key)
            try group.join(radio, pin: session.remote, inviter: inviter)
            room = group
            self.radio = nil
            self.session = nil
            code = nil
            note = ""
            try refreshGroup()
        }
        guard playable, search == nil else { return }
        if let duel = current?.duel {
            if let action = duel.automatic { try playFleet(action) }
            return
        }
        guard let game = match, !game.pending else { return }
        if game.board.mustPass && (game.key == nil || game.humanTurn) {
            try play(.pass)
        }
        guard let current = match, let level = current.level, current.board.turn != current.us,
            !current.board.finished
        else { return }
        let id = UUID()
        let stamp = current.stamp
        let board = current.board
        searchID = id
        search = Task.detached(priority: .userInitiated) { [weak self] in
            var search = Search(level)
            async let delay: Void = Task.sleep(for: .milliseconds(280))
            guard let answer = search.choose(on: board) else { return }
            do { try await delay } catch { return }
            guard !Task.isCancelled else { return }
            self?.complete(answer, for: stamp, id: id)
        }
    }

    private func complete(_ answer: Action, for stamp: Stamp, id: UUID) {
        queue.async {
            guard self.searchID == id, self.match?.stamp == stamp else { return }
            self.cancelSearch()
            self.perform { try self.play(answer) }
        }
    }

    private func cancelSearch() {
        search?.cancel()
        search = nil
        searchID = nil
    }
}
