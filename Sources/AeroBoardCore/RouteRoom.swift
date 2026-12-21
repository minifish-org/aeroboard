import Foundation

enum RouteMessage: Codable, Equatable, Sendable {
    case invite(rules: UInt8)
    case verified
    case roster(RouteSetup)
    case begin(RouteSetup)
    case history(RouteHistory)
    case received(Stamp)
    case ready(Stamp)
    case waiting([Int])
    case vote(Stamp, Bool)
    case votes(Stamp, [Int])
}

/// A screen contains the last settled map and lock indicators. It never
/// carries another player's orders, salts, signatures or private keys.
struct RouteTable: Sendable {
    let board: RouteBoard
    let position: Stamp
    let turn: RouteTurn?
    let locked: [Bool]
    let lockedOrders: [RouteAction]?
    let seat: Int?
    let agreed: Bool
    let connected: Bool

    var local: Bool { seat == nil }
    var player: Int { turn?.seat ?? seat ?? 0 }
    var id: String { String(position.id.hex.prefix(4)).uppercased() }
    var digest: String { String(position.digest.hex.prefix(6)).uppercased() }
    var finished: Bool { board.finished && agreed }
}

struct RouteScreen: Sendable {
    let nearby: Nearby?
    let seat, count: Int
    let roster: Bytes?
    let table: RouteTable?
    let waiting: [Int]
    let votes: [Int]
    let note: String

    var canStart: Bool {
        seat == 0 && count >= 2 && roster != nil && nearby?.state == .browsing
    }
}

/// Each endpoint runs on Engine's serial queue. The first inviter keeps one
/// authenticated Radio per other player. It forwards signed orders, never a
/// board. A replaced radio's UUID cannot deliver events to a new game.
final class RouteRoom {
    private final class Link {
        let id: UUID
        let radio: Radio
        var seat: Int
        var pin: Bytes?
        var live = false
        var sent, received: Stamp?

        init(_ id: UUID, _ radio: Radio, seat: Int) {
            self.id = id
            self.radio = radio
            self.seat = seat
        }

        func send(_ message: RouteMessage) throws { try radio.send(.route(message)) }
    }

    private let queue: DispatchQueue
    private let store: Store
    private let localServices: Radio.LocalServices
    private let changed: () -> Void
    let key: SigningKey?
    private var game: RouteMatch?
    private var roster: RouteSetup?
    private var seat = 0
    private var links: [Link] = []
    private var active: Stamp?
    private var waiting: [Int] = []
    private var votes: Set<Int> = []
    private var optedIn = false
    private var note = ""
    private var resume = false

    init(
        queue: DispatchQueue, store: Store, game: RouteMatch?, lobbyKey: SigningKey?,
        localServices: Radio.LocalServices, changed: @escaping () -> Void
    ) {
        self.queue = queue
        self.store = store
        self.localServices = localServices
        self.game = game
        self.changed = changed
        key = game?.key ?? lobbyKey
        seat = game?.seat ?? 0
    }

    var empty: Bool { game == nil && links.isEmpty }
    var inviting: Bool { organizing && links.count < 3 }
    var organizing: Bool { game == nil && seat == 0 }
    // A joined player has stopped advertising, but Bonjour can still return
    // their old service when we start looking for the next guest.
    var seatedServices: Set<String> { Set(links.compactMap { $0.radio.chosen?.name }) }

    func screen(search: Nearby? = nil) -> RouteScreen {
        let table = game.map {
            RouteTable(
                board: $0.board, position: $0.position, turn: $0.turn,
                locked: $0.row.map { $0 != nil }, lockedOrders: $0.lockedOrders, seat: $0.seat, agreed: $0.agreed,
                connected: key == nil || active == $0.position)
        }
        return RouteScreen(
            nearby: search ?? nearby, seat: seat, count: game?.setup.count ?? roster?.count ?? 1,
            roster: roster?.digest, table: table, waiting: waiting, votes: votes.sorted(), note: note)
    }

    private var nearby: Nearby? {
        guard key != nil else { return nil }
        if let game {
            if links.isEmpty { return Nearby(state: .paused) }
            if !waiting.isEmpty || links.contains(where: { !$0.live }) { return Nearby(state: .reconnecting) }
            return Nearby(state: active == game.position ? .connected : .synchronizing)
        }
        if links.isEmpty { return Nearby(state: .paused) }
        return Nearby(state: seat == 0 ? .browsing : .connected)
    }

    func start() throws {
        if key != nil, game?.agreed == false { try reconnect() }
    }

    func stop(_ final: Message? = nil) {
        for link in links { link.radio.stop(final) }
        links.removeAll()
        active = nil
        votes.removeAll()
        optedIn = false
        waiting = []
        roster = nil
    }

    func suspend(_ suspended: Bool) throws {
        if suspended {
            resume = !links.isEmpty && game?.agreed == false
            stop()
        } else if resume {
            resume = false
            try start()
        }
    }

    func fail(_ error: Error) {
        stop(.leave)
        note =
            (error as? GameError)?.errorDescription
            ?? String(localized: "Couldn’t save this game. Reopen it from Home.")
    }

    private func receiver(_ id: UUID) -> (Radio.Event) -> Void {
        { [weak self] event in
            guard let self, let link = self.links.first(where: { $0.id == id }) else { return }
            do { try self.receive(event, from: link) } catch { self.fail(error) }
            self.changed()
        }
    }

    private func makeLink(seat other: Int, setup: RouteSetup) throws -> Link {
        guard let key else { throw GameError.illegal }
        let id = UUID()
        // There is exactly one resume scope for each pair, even when the
        // coordinator is simultaneously searching for three missing guests.
        let scope = Peer.Scope.resumeRoute(setup.id + setup.pins[max(seat, other)])
        let radio = try Radio(
            queue: queue, key: key, expected: setup.pins[other], scope: scope, emit: receiver(id))
        let link = Link(id, radio, seat: other)
        try radio.start(localServices: localServices)
        return link
    }

    private func reconnect() throws {
        guard let game, key != nil else { return }
        stop()
        note = ""
        waiting = seat == 0 ? Array(1..<game.setup.count) : [0]
        for other in waiting { links.append(try makeLink(seat: other, setup: game.setup)) }
    }

    private func broadcast(_ message: RouteMessage) throws {
        for link in links where link.live { try link.send(message) }
    }

    func handle(_ command: Command) throws {
        switch command {
        case .depart(let digest):
            guard screen().canStart, let roster, roster.digest == digest else { return }
            try begin(roster)
        case .plan(let turn, let orders):
            guard let game, key == nil || active == game.position, game.turn == turn else { return }
            try update { try $0.submit(orders, for: turn) }
            if key != nil { try distribute() }
        case .pause:
            guard key != nil else { return }
            stop(.leave)
            note = String(localized: "Reconnect when everyone is ready.")
        case .reconnect:
            guard key != nil, active == nil else { return }
            note = ""
            try reconnect()
        case .rematch, .declineRematch:
            guard let game, game.agreed else { return }
            let yes: Bool
            if case .rematch = command { yes = true } else { yes = false }
            if key == nil {
                if yes { try begin(nextGame(game.setup)) }
            } else if active == game.position {
                if seat == 0 {
                    try vote(0, yes: yes)
                } else if let link = links.first {
                    optedIn = yes
                    if yes { votes.insert(seat) } else { votes.removeAll() }
                    try link.send(.vote(game.position, yes))
                }
            }
        default: break
        }
    }

    private func receive(_ event: Radio.Event, from link: Link) throws {
        switch event {
        case .players: break
        case .secured(_, let pin, _, _):
            guard let game, game.setup.pins[link.seat] == pin else { throw GameError.identity }
            link.radio.lock()
            link.live = true
            link.pin = pin
            waiting.removeAll { $0 == link.seat }
            try sendHistory(to: link)
        case .message(.leave), .message(.decline), .lost:
            if game == nil {
                link.radio.stop()
                links.removeAll { $0 === link }
                if seat == 0 { try updateRoster() } else { roster = nil }
                note = String(localized: "A player left. You can invite again.")
            } else {
                try lost(link)
            }
        case .message(.route(let message)): try receive(message, on: link)
        case .message: throw GameError.invalid
        case .problem(let error): throw error
        }
    }

    // MARK: Verified group

    /// The lobby has already checked the game, rules and both confirmations.
    /// Keep the authenticated channel and signing key for the entire group.
    func join(_ radio: Radio, pin: Bytes, inviter: Bool) throws {
        guard inviting, radio.key == key, inviter || links.isEmpty, !links.contains(where: { $0.pin == pin })
        else { throw GameError.identity }
        let link = Link(UUID(), radio, seat: 0)
        link.pin = pin
        link.live = true
        links.append(link)
        radio.joinRoute(receiver(link.id))
        note = ""
        if inviter { try updateRoster() } else { seat = 1 }
    }

    private func updateRoster() throws {
        guard let key, seat == 0 else { throw GameError.invalid }
        if links.isEmpty {
            roster = nil
            return
        }
        for (index, link) in links.enumerated() { link.seat = index + 1 }
        let setup = RouteSetup(count: links.count + 1, pins: [key.pin] + links.compactMap(\.pin))
        try setup.validate()
        roster = setup
        try broadcast(.roster(setup))
    }

    private func begin(_ setup: RouteSetup) throws {
        let next = try RouteMatch(setup, key: key)
        guard next.seat == (key == nil ? nil : seat) else { throw GameError.identity }
        try store.create(.route(next))
        game = next
        roster = nil
        note = ""
        active = nil
        waiting = []
        votes.removeAll()
        optedIn = false
        for link in links {
            link.received = nil
            link.sent = nil
        }
        if seat == 0 { try broadcast(.begin(setup)) }
        try distribute()
    }

    private func nextGame(_ setup: RouteSetup) -> RouteSetup {
        RouteSetup(count: setup.count, pins: setup.pins)
    }

    private func vote(_ player: Int, yes: Bool) throws {
        guard let game, game.agreed, seat == 0 else { throw GameError.invalid }
        if yes { votes.insert(player) } else { votes.removeAll() }
        try broadcast(.votes(game.position, votes.sorted()))
        if votes.count == game.setup.count { try begin(nextGame(game.setup)) }
    }

    // MARK: Signed history exchange

    private func validSeats(_ seats: [Int], in setup: RouteSetup) -> Bool {
        seats.count <= setup.count && Set(seats).count == seats.count
            && seats.allSatisfy { setup.pins.indices.contains($0) }
    }

    private func receive(_ message: RouteMessage, on link: Link) throws {
        guard link.live, let key else { throw GameError.invalid }
        if case .roster(let proposed) = message {
            try proposed.validate()
            guard proposed.rules == RouteBoard.currentRules else { throw GameError.version }
            guard game == nil, seat != 0, let mine = proposed.pins.firstIndex(of: key.pin),
                mine != 0, proposed.rotation == 0, proposed.pins.first == link.pin
            else { throw GameError.identity }
            roster = proposed
            seat = mine
            return
        }
        if case .begin(let proposed) = message {
            guard seat != 0 else { throw GameError.invalid }
            if let game {
                let next = nextGame(game.setup)
                guard game.agreed, optedIn, proposed.id != game.setup.id,
                    proposed.rules == next.rules, proposed.rotation == next.rotation, proposed.pins == next.pins
                else { throw GameError.invalid }
            } else if proposed != roster {
                throw GameError.identity
            }
            try begin(proposed)
            return
        }
        guard let game else { throw GameError.invalid }
        switch message {
        case .history(let history):
            // An incoming history is also a receipt for exactly that head.
            // Persist a verified union before acknowledging or forwarding it.
            try update { try $0.merge(history) }
            if self.game?.history.head == history.head {
                link.received = history.head
                link.radio.acknowledged()
                try link.send(.received(history.head))
            }
            if seat == 0 {
                try distribute()
            } else if self.game?.history.head != history.head {
                try sendHistory(to: link)
            }
        case .received(let head):
            guard head.id == game.setup.id else { throw GameError.invalid }
            if link.sent == head { link.radio.acknowledged() }
            if head == game.history.head {
                link.received = head
                if seat == 0 { try agreeIfReady() }
            }
        case .ready(let stamp) where seat != 0:
            guard stamp == game.position else { throw GameError.divergent }
            if game.board.finished && !game.agreed {
                try update { try $0.acknowledge(game.history.head) }
            }
            active = stamp
            waiting = []
            note = ""
        case .waiting(let missing) where seat != 0:
            guard validSeats(missing, in: game.setup) else { throw GameError.invalid }
            active = nil
            waiting = missing
            votes.removeAll()
            optedIn = false
        case .vote(let stamp, let yes) where seat == 0:
            guard stamp == game.position else { return }
            try vote(link.seat, yes: yes)
        case .votes(let stamp, let players) where seat != 0:
            guard game.agreed, stamp == game.position, validSeats(players, in: game.setup) else {
                throw GameError.invalid
            }
            votes = Set(players)
            if players.isEmpty { optedIn = false }
        default: throw GameError.invalid
        }
    }

    private func update(_ change: (inout RouteMatch) throws -> Void) throws {
        guard var next = game else { throw GameError.invalid }
        try store.update(&next, change)
        game = next
    }

    private func sendHistory(to link: Link) throws {
        guard let game, link.live, link.sent != game.history.head, link.received != game.history.head else { return }
        try link.send(.history(game.history))
        link.sent = game.history.head
    }

    private func distribute() throws {
        for link in links { try sendHistory(to: link) }
        if seat == 0 { try agreeIfReady() }
    }

    private func agreeIfReady() throws {
        guard let game, active != game.position, links.count == game.setup.count - 1,
            links.allSatisfy({ $0.live && $0.received == game.history.head })
        else { return }
        if game.board.finished && !game.agreed {
            try update { try $0.acknowledge(game.history.head) }
        }
        waiting = []
        active = game.position
        note = ""
        try broadcast(.ready(game.position))
    }

    private func lost(_ link: Link) throws {
        guard let game, let index = links.firstIndex(where: { $0 === link }) else { return }
        if game.agreed {
            stop()
            return
        }
        link.radio.stop()
        active = nil
        if !waiting.contains(link.seat) { waiting.append(link.seat) }
        links[index] = try makeLink(seat: link.seat, setup: game.setup)
        if seat == 0 { try broadcast(.waiting(waiting.sorted())) }
    }
}
