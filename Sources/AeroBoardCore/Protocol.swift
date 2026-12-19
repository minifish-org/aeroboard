import Foundation

enum Message: Codable, Equatable, Sendable {
    case hello(Proof)
    case invite(Setup)
    case route(RouteMessage)
    case fleetInvite(FleetSetup)
    case fleetRematch(FleetSetup)
    case fleetHistory(FleetHistory)
    case fleetStep(FleetStep)
    case verified(Stamp)
    case decline
    case history(History)
    case ready(Stamp)
    case action(Step)
    case ack(Stamp)
    case rematch(Setup)
    case noRematch
    case ping, pong, leave
}

struct Packet: Codable, Sendable {
    let version: Int
    let message: Message
}

struct Frames {
    static let version = 2
    static let limit = 32 * 1024
    // Four players can reveal up to 84 rows including individual passes.
    // Keep the original bound on other links and every non-history packet.
    static let routeLimit = 96 * 1024
    private var maximum: Int
    private var buffer = Data()
    private var expected: Int?
    var incomplete: Bool { !buffer.isEmpty || expected != nil }

    init(routeGroup: Bool = false) {
        maximum = routeGroup ? Self.routeLimit : Self.limit
    }

    mutating func allowRouteHistory() { maximum = Self.routeLimit }

    private static func limit(for message: Message) -> Int {
        if case .route(.history) = message { return routeLimit }
        return limit
    }

    static func encode(_ message: Message) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let body = try encoder.encode(Packet(version: version, message: message))
        guard body.count <= limit(for: message) else { throw GameError.invalid }
        var bytes = withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) }
        bytes.append(body)
        return bytes
    }

    mutating func push(_ bytes: Data) throws -> [Message] {
        var messages: [Message] = []
        var offset = bytes.startIndex
        while offset < bytes.endIndex {
            let count = min((expected ?? 4) - buffer.count, bytes.endIndex - offset)
            buffer.append(bytes[offset..<(offset + count)])
            offset += count
            if let expected {
                if buffer.count == expected {
                    let packet = try JSONDecoder().decode(Packet.self, from: buffer)
                    guard packet.version == Self.version else { throw GameError.version }
                    guard expected <= Self.limit(for: packet.message), messages.count < 128 else {
                        throw GameError.invalid
                    }
                    messages.append(packet.message)
                    buffer.removeAll(keepingCapacity: true)
                    self.expected = nil
                }
            } else if buffer.count == 4 {
                let length = buffer.reduce(0) { ($0 << 8) | Int($1) }
                guard (1...maximum).contains(length) else { throw GameError.invalid }
                expected = length
                buffer.removeAll(keepingCapacity: true)
            }
        }
        return messages
    }
}

/// One ordered and authenticated channel. Save new state before returning any reply.
struct Session {
    enum Phase: Equatable {
        case awaitingInvite
        case verify(incoming: Bool, confirmed: Bool)
        case joinedRoute(inviter: Bool)
        case recovering, starting
        case playing, offering, offered
    }

    let local: SigningKey
    let remote: Bytes
    private(set) var phase: Phase = .awaitingInvite
    private(set) var kind: GameKind
    private var proposal: GameRecord?
    private var peerVerified = false

    init(local: SigningKey, remote: Bytes, kind: GameKind = .reversi) {
        self.local = local
        self.remote = remote
        self.kind = kind
    }

    private func proposed(_ message: Message, us: Side) throws -> GameRecord {
        switch (kind, message) {
        case (_, .invite(let setup)), (.reversi, .rematch(let setup)):
            return .reversi(try Match(setup, us: us, key: local, peer: remote))
        case (_, .fleetInvite(let setup)), (.fleet, .fleetRematch(let setup)):
            return .fleet(try FleetMatch(setup, us: us, key: local, peer: remote))
        default: throw GameError.version
        }
    }

    private mutating func offer(us: Side, rematch: Bool) throws -> Message {
        let players = us == .black ? [local.pin, remote] : [remote, local.pin]
        let message: Message
        switch kind {
        case .route: throw GameError.illegal
        case .reversi:
            let setup = Setup(players: players)
            message = rematch ? .rematch(setup) : .invite(setup)
        case .fleet:
            let setup = FleetSetup(players: players)
            message = rematch ? .fleetRematch(setup) : .fleetInvite(setup)
        }
        proposal = try proposed(message, us: us)
        phase = rematch ? .offering : .verify(incoming: false, confirmed: false)
        return message
    }

    mutating func start(outgoing: Bool, saved: GameRecord?) throws -> Message? {
        if let saved {
            guard saved.kind == kind, saved.key == local, saved.peer == remote else { throw GameError.identity }
            phase = .recovering
            switch saved {
            case .route: throw GameError.illegal
            case .reversi(let match): return .history(try match.history())
            case .fleet(let match): return .fleetHistory(try match.history())
            }
        }
        guard outgoing else { return nil }
        if kind == .route {
            phase = .verify(incoming: false, confirmed: false)
            return .route(.invite(rules: RouteBoard.currentRules))
        }
        return try offer(us: .black, rematch: false)
    }

    private mutating func install(_ store: Store, _ current: inout GameRecord?) throws -> Message {
        guard let proposal else { throw GameError.invalid }
        try store.create(proposal)
        current = proposal
        self.proposal = nil
        phase = .starting
        return .ready(proposal.stamp)
    }

    mutating func confirm(_ store: Store, _ current: inout GameRecord?) throws -> [Message] {
        guard case .verify(let incoming, false) = phase else { throw GameError.illegal }
        phase = .verify(incoming: incoming, confirmed: true)
        if kind == .route {
            if peerVerified { phase = .joinedRoute(inviter: !incoming) }
            return [.route(.verified)]
        }
        guard let proposal else { throw GameError.illegal }
        var replies: [Message] = [.verified(proposal.stamp)]
        if peerVerified { replies.append(try install(store, &current)) }
        return replies
    }

    mutating func rematch(_ store: Store, _ current: inout GameRecord?) throws -> Message {
        guard let game = current, let side = game.us, game.finished, !game.pending, game.key != nil
        else { throw GameError.illegal }
        switch phase {
        case .playing: return try offer(us: side.other, rematch: true)
        case .offered: return try install(store, &current)
        default: throw GameError.illegal
        }
    }

    mutating func declineRematch() throws -> Message {
        guard phase == .offered else { throw GameError.illegal }
        proposal = nil
        phase = .playing
        return .noRematch
    }

    mutating func receive(_ message: Message, _ store: Store, _ current: inout GameRecord?) throws -> Message? {
        switch (phase, message) {
        case (_, .ping): return .pong
        case (_, .pong): return nil
        // Only the first authenticated invitation can choose the game. The
        // receiver's home selection is just a default for outbound invites.
        case (.awaitingInvite, .invite), (.awaitingInvite, .fleetInvite):
            let game = try proposed(message, us: .white)
            kind = game.kind
            proposal = game
            phase = .verify(incoming: true, confirmed: false)
        case (.awaitingInvite, .route(.invite(let rules))):
            guard rules == RouteBoard.currentRules else { throw GameError.version }
            kind = .route
            phase = .verify(incoming: true, confirmed: false)
        case (.verify(let incoming, let confirmed), .route(.verified)) where kind == .route:
            peerVerified = true
            if confirmed { phase = .joinedRoute(inviter: !incoming) }
        case (.verify(_, let confirmed), .verified(let stamp)):
            guard stamp == proposal?.stamp else { throw GameError.invalid }
            peerVerified = true
            if confirmed { return try install(store, &current) }
        case (.recovering, .history(let history)):
            guard var game = current?.discs else { throw GameError.invalid }
            let head = try store.update(&game) { try $0.reconcile(history) }
            current = .reversi(game)
            phase = .starting
            return .ready(head)
        case (.recovering, .fleetHistory(let history)):
            guard var game = current?.duel else { throw GameError.invalid }
            let head = try store.update(&game) { try $0.reconcile(history) }
            current = .fleet(game)
            phase = .starting
            return .ready(head)
        case (.starting, .ready(let stamp)):
            guard current?.stamp == stamp else { throw GameError.divergent }
            try acknowledge(stamp, store, &current)
            phase = .playing
        case (.playing, .action(let step)), (.offering, .action(let step)), (.offered, .action(let step)):
            guard var game = current?.discs else { throw GameError.invalid }
            let ack = try store.update(&game) { try $0.receive(step) }
            current = .reversi(game)
            return .ack(ack)
        case (.playing, .fleetStep(let step)), (.offering, .fleetStep(let step)), (.offered, .fleetStep(let step)):
            guard var game = current?.duel else { throw GameError.invalid }
            let ack = try store.update(&game) { try $0.receive(step) }
            current = .fleet(game)
            return .ack(ack)
        case (.playing, .ack(let ack)), (.offering, .ack(let ack)), (.offered, .ack(let ack)):
            try acknowledge(ack, store, &current)
        case (.playing, .rematch), (.offering, .rematch), (.playing, .fleetRematch), (.offering, .fleetRematch):
            guard let game = current, let side = game.us, game.finished, !game.pending else { throw GameError.illegal }
            let next = try proposed(message, us: side.other)
            guard next.stamp.id != game.stamp.id else { throw GameError.invalid }
            if phase == .playing {
                proposal = next
                phase = .offered
            } else if side == .white {
                // Crossed offers already imply consent. The previous first player's ID wins.
                proposal = next
                return try install(store, &current)
            }
        case (.offering, .ready(let stamp)):
            guard stamp == proposal?.stamp else { throw GameError.invalid }
            let ready = try install(store, &current)
            phase = .playing
            return ready
        case (.offering, .noRematch):
            proposal = nil
            phase = .playing
        default: throw GameError.invalid
        }
        return nil
    }

    private func acknowledge(_ ack: Stamp, _ store: Store, _ current: inout GameRecord?) throws {
        switch current {
        case .reversi(var match):
            try store.update(&match) { try $0.acknowledge(ack) }
            current = .reversi(match)
        case .fleet(var match):
            try store.update(&match) { try $0.acknowledge(ack) }
            current = .fleet(match)
        case .route, nil: throw GameError.invalid
        }
    }
}
