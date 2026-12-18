import Foundation

enum Command: Sendable {
    case home
    case new(Level)
    case resume(String)
    case place(Stamp, Int)
    case rematch
    case nearby
    case invite(String)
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
    private let publish: @Sendable (Screen) -> Void
    private var library = Library()
    private var match: Match?
    private var search: Task<Void, Never>?
    private var searchID: UUID?
    private var note = ""
    private var nearby = false
    private var radio: Radio?
    private var session: Session?
    private var code: String?
    private var suspended = false
    private var resumeRadio = false
    private var stopped = false
    private var playable: Bool { !suspended && (!nearby || session?.phase == .playing) }

    init(store: Store, publish: @escaping @Sendable (Screen) -> Void) {
        self.store = store
        self.publish = publish
        send(.home)
    }

    func send(_ command: Command) {
        queue.async { self.perform { try self.handle(command) } }
    }

    private func perform(_ operation: () throws -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !stopped else { return }
        do {
            try operation()
            guard !stopped else { return }
            try advance()
        } catch {
            if nearby { disconnect() }
            note = (error as? GameError)?.errorDescription ?? "Couldn’t save or load this game. Reopen it from Home."
        }
        publish(
            Screen(
                table: match.map { Table($0, playable: playable) }, nearby: lobby,
                games: library.games, damaged: library.damaged, note: note))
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
            if match != nil { return Nearby(state: .reconnecting) }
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
        disconnect(match == nil ? .decline : .leave)
        nearby = false
        resumeRadio = false
        match = nil
        note = ""
    }

    private func connect() throws {
        disconnect()
        nearby = true
        note = ""
        let radio = try Radio(queue: queue, saved: match) { [weak self] event in
            guard let self else { return }
            self.perform { try self.receive(event) }
        }
        self.radio = radio
        try radio.start()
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
            var session = Session(local: radio.key, remote: pin)
            if let first = try session.start(outgoing: outgoing, saved: match) { try radio.send(first) }
            self.session = session
        case .message(.leave), .message(.decline):
            disconnect()
            if match == nil {
                try connect()
                note = "Invitation ended."
            } else {
                note = "The other player left. Reconnect when both players are ready."
            }
        case .message(let message):
            guard var session else { throw GameError.invalid }
            let reply = try session.receive(message, store, &match)
            self.session = session
            if let reply { try radio.send(reply) }
            if match?.pending == false { radio.acknowledged() }
            if session.phase == .starting || session.phase == .playing { radio.lock() }
            note = message == .noRematch ? "Rematch declined." : ""
        case .lost:
            disconnect()
            if let match {
                if !match.board.finished || match.pending { try connect() }
            } else {
                try connect()
                note = "Connection lost. Invite again when both players are ready."
            }
        case .problem(let error): throw error
        }
    }

    private func start(_ game: Match) throws {
        try store.create(game)
        exitGame()
        match = game
    }

    private func handle(_ command: Command) throws {
        switch command {
        case .stop:
            exitGame()
            stopped = true
        case .suspend(let value):
            guard suspended != value else { return }
            suspended = value
            if value {
                cancelSearch()
                resumeRadio = radio != nil
                disconnect()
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
        switch command {
        case .home:
            exitGame()
            library = try store.list()
        case .new(let level): try start(Match(level))
        case .resume(let id):
            guard let bytes = Bytes(hex: id) else { throw GameError.damaged }
            let game = try store.load(bytes)
            exitGame()
            nearby = game.key != nil
            match = game
            if nearby && (!game.board.finished || game.pending) { try connect() }
        case .place(let stamp, let square):
            guard playable, let match, match.stamp == stamp, !match.pending,
                match.us == match.board.turn, match.board.applying(.place(square)) != nil
            else { return }
            try play(.place(square))
        case .nearby:
            exitGame()
            try connect()
        case .invite(let token):
            guard match == nil, radio?.chosen == nil,
                radio?.players.contains(where: { $0.token == token }) == true
            else { return }
            try radio?.invite(token)
        case .confirm(let code):
            guard self.code == code, var session, case .verify(_, false) = session.phase else { return }
            let messages = try session.confirm(store, &match)
            self.session = session
            for message in messages { try radio?.send(message) }
            if session.phase == .starting { radio?.lock() }
        case .decline:
            if nearby && match == nil {
                disconnect(.decline)
                try connect()
            }
        case .pause:
            if nearby && !playable {
                disconnect(.leave)
                note = "Reconnect when both players are ready."
            }
        case .reconnect:
            if nearby && !playable { try connect() }
        case .branch:
            if nearby, radio == nil, let match, !match.board.finished {
                try start(match.branch(.medium))
            }
        case .rematch:
            if let game = match, let level = game.level {
                try start(Match(level, us: game.board.finished ? game.us.other : .black))
            } else if match?.board.finished == true, match?.pending == false, var session,
                session.phase == .playing || session.phase == .offered
            {
                let reply = try session.rematch(store, &match)
                self.session = session
                try radio?.send(reply)
            }
        case .declineRematch:
            if session?.phase == .offered, let reply = try session?.declineRematch() { try radio?.send(reply) }
        case .suspend, .stop: break
        }
    }

    private func play(_ action: Action) throws {
        guard var game = match else { throw GameError.illegal }
        let step = try store.update(&game) { try $0.play(action) }
        match = game
        try radio?.send(.action(step))
        note = ""
    }

    private func advance() throws {
        guard playable, search == nil, let game = match, !game.pending else { return }
        if game.board.mustPass && (game.level != nil || game.board.turn == game.us) {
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
