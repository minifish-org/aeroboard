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
        var code: String?
        var outgoing = false
        var invited = false
        var confirmed = false
        var accepted = false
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
    private let key: SigningKey?
    private var game: RouteMatch?
    private var roster: RouteSetup?
    private var seat = 0
    private var search: Link?
    private var links: [Link] = []
    private var active: Stamp?
    private var waiting: [Int] = []
    private var votes: Set<Int> = []
    private var optedIn = false
    private var note = ""
    private var resume = false

    init(
        queue: DispatchQueue, store: Store, game: RouteMatch?, localServices: Radio.LocalServices,
        changed: @escaping () -> Void
    ) {
        self.queue = queue
        self.store = store
        self.localServices = localServices
        self.game = game
        self.changed = changed
        key = game == nil ? SigningKey() : game?.key
        seat = game?.seat ?? 0
    }

    var screen: RouteScreen {
        let table = game.map {
            RouteTable(
                board: $0.board, position: $0.position, turn: $0.turn,
                locked: $0.row.map { $0 != nil }, lockedOrders: $0.lockedOrders, seat: $0.seat, agreed: $0.agreed,
                connected: key == nil || active == $0.position)
        }
        return RouteScreen(
            nearby: nearby, seat: seat, count: game?.setup.count ?? roster?.count ?? 1,
            roster: roster?.digest, table: table, waiting: waiting, votes: votes.sorted(), note: note)
    }

    private var nearby: Nearby? {
        guard key != nil else { return nil }
        if let game {
            if links.isEmpty { return Nearby(state: .paused) }
            if !waiting.isEmpty || links.contains(where: { !$0.live }) { return Nearby(state: .reconnecting) }
            return Nearby(state: active == game.position ? .connected : .synchronizing)
        }
        if let search {
            if search.invited {
                return Nearby(
                    state: .comparing, name: search.radio.chosen?.label, code: search.code,
                    incoming: !search.outgoing, confirmed: search.confirmed)
            }
            if let peer = search.radio.chosen { return Nearby(state: .contacting, name: peer.label) }
            return Nearby(state: .browsing, name: search.radio.me.label, peers: search.radio.players)
        }
        if links.isEmpty { return Nearby(state: .paused) }
        return Nearby(state: seat == 0 ? .browsing : .connected)
    }

    func start() throws {
        guard key != nil else { return }
        if game == nil { try browse() } else if game?.agreed == false { try reconnect() }
    }

    func stop(_ final: Message? = nil) {
        search?.radio.stop(final)
        search = nil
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
            resume = search != nil || (!links.isEmpty && game?.agreed != true)
            stop()
        } else if resume {
            resume = false
            try start()
        }
    }

    func fail(_ error: Error) {
        stop(.leave)
        note = (error as? GameError)?.errorDescription ?? "Couldn’t save this game. Reopen it from Home."
    }

    private func makeLink(seat other: Int, setup: RouteSetup? = nil) throws -> Link {
        guard let key else { throw GameError.illegal }
        let id = UUID()
        // There is exactly one resume scope for each pair, even when the
        // coordinator is simultaneously searching for three missing guests.
        let scope: Peer.Scope = setup.map { .resumeRoute($0.id + $0.pins[max(seat, other)]) } ?? .route
        let radio = try Radio(queue: queue, key: key, expected: setup?.pins[other], scope: scope) { [weak self] event in
            guard let self, let link = self.lookup(id) else { return }
            do { try self.receive(event, from: link) } catch { self.fail(error) }
            self.changed()
        }
        let link = Link(id, radio, seat: other)
        try radio.start(localServices: localServices)
        return link
    }

    private func lookup(_ id: UUID) -> Link? {
        if search?.id == id { return search }
        return links.first { $0.id == id }
    }

    private func browse() throws {
        guard game == nil, search == nil, links.count < 3 else { return }
        if links.isEmpty { seat = 0 }
        if seat == 0 { search = try makeLink(seat: 0) }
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
        case .invite(let token):
            guard let search, search.radio.chosen == nil,
                search.radio.players.contains(where: { $0.token == token })
            else { return }
            note = ""
            try search.radio.invite(token)
        case .confirm(let code):
            guard let search, search.invited, !search.confirmed, code == search.code else { return }
            search.confirmed = true
            try search.send(.verified)
            try join(search)
        case .decline:
            if let search { try cancel(search, message: "Invitation ended.") }
        case .depart(let digest):
            guard screen.canStart, let roster, roster.digest == digest else { return }
            try begin(roster)
        case .plan(let turn, let orders):
            guard let game, key == nil || active == game.position, game.turn == turn else { return }
            try update { try $0.submit(orders, for: turn) }
            if key != nil { try distribute() }
        case .pause:
            guard key != nil else { return }
            stop(.leave)
            note = "Reconnect when everyone is ready."
        case .reconnect:
            guard key != nil, active == nil else { return }
            note = ""
            if game != nil {
                try reconnect()
            } else {
                search?.radio.stop(.decline)
                search = nil
                try browse()
            }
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
        case .players:
            if link === search, link.radio.chosen == nil {
                link.invited = false
                link.code = nil
            }
        case .secured(_, let pin, let code, let outgoing):
            if let game {
                guard game.setup.pins[link.seat] == pin else { throw GameError.identity }
                link.radio.lock()
                link.live = true
                link.pin = pin
                waiting.removeAll { $0 == link.seat }
                try sendHistory(to: link)
            } else if link === search {
                guard outgoing || links.isEmpty, !links.contains(where: { $0.pin == pin }) else {
                    try cancel(link, message: "Only one player needs to send invitations.")
                    return
                }
                link.pin = pin
                link.code = code
                link.outgoing = outgoing
                link.invited = outgoing
                link.confirmed = false
                link.accepted = false
                if outgoing { try link.send(.invite(rules: RouteBoard.currentRules)) }
            }
        case .message(.leave), .message(.decline), .lost:
            if game == nil { try cancel(link, message: "A player left. You can invite again.") } else { try lost(link) }
        case .message(.route(let message)):
            if link === search { try pair(message, link) } else { try receive(message, on: link) }
        case .message: throw GameError.invalid
        case .problem(let error):
            if link === search, error == .timeout {
                try cancel(link, message: "Invitation timed out.")
            } else {
                throw error
            }
        }
    }

    // MARK: Invitation and roster

    private func pair(_ message: RouteMessage, _ link: Link) throws {
        switch message {
        case .invite(let rules) where !link.outgoing:
            guard rules == RouteBoard.currentRules else { throw GameError.version }
            link.invited = true
        case .verified where link.invited:
            link.accepted = true
            try join(link)
        default: throw GameError.invalid
        }
    }

    private func join(_ link: Link) throws {
        guard link.confirmed && link.accepted else { return }
        link.radio.lock()
        link.live = true
        search = nil
        links.append(link)
        note = ""
        if link.outgoing {
            try updateRoster()
            try browse()
        } else {
            seat = 1
        }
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

    private func cancel(_ link: Link, message: String) throws {
        link.radio.stop(.decline)
        if link === search {
            search = nil
        } else {
            links.removeAll { $0 === link }
            if seat == 0 { try updateRoster() } else { roster = nil }
        }
        note = message
        try browse()
    }

    private func begin(_ setup: RouteSetup) throws {
        let next = try RouteMatch(setup, key: key)
        guard next.seat == (key == nil ? nil : seat) else { throw GameError.identity }
        try store.create(.route(next))
        search?.radio.stop(.decline)
        search = nil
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
