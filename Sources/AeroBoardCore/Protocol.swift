import Foundation

enum Message: Codable, Equatable, Sendable {
    case hello(Proof)
    case invite(Setup)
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
    private var buffer = Data()
    private var expected: Int?
    var incomplete: Bool { !buffer.isEmpty || expected != nil }

    static func encode(_ message: Message) throws -> Data {
        let body = try JSONEncoder().encode(Packet(version: version, message: message))
        guard body.count <= limit else { throw GameError.invalid }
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
                    guard messages.count < 128 else { throw GameError.invalid }
                    messages.append(packet.message)
                    buffer.removeAll(keepingCapacity: true)
                    self.expected = nil
                }
            } else if buffer.count == 4 {
                let length = buffer.reduce(0) { ($0 << 8) | Int($1) }
                guard (1...Self.limit).contains(length) else { throw GameError.invalid }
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
        case recovering, starting
        case playing, offering, offered
    }

    let local: SigningKey
    let remote: Bytes
    private(set) var phase: Phase = .awaitingInvite
    private var proposal: Match?
    private var peerVerified = false

    init(local: SigningKey, remote: Bytes) {
        self.local = local
        self.remote = remote
    }

    mutating func start(outgoing: Bool, saved: Match?) throws -> Message? {
        if let saved {
            guard saved.key == local, saved.peer == remote else { throw GameError.identity }
            phase = .recovering
            return .history(try saved.history())
        }
        guard outgoing else { return nil }
        let setup = Setup(players: [local.pin, remote])
        proposal = try Match(setup, us: .black, key: local, peer: remote)
        phase = .verify(incoming: false, confirmed: false)
        return .invite(setup)
    }

    private mutating func install(_ store: Store, _ current: inout Match?) throws -> Message {
        guard let proposal else { throw GameError.invalid }
        try store.create(proposal)
        current = proposal
        self.proposal = nil
        phase = .starting
        return .ready(proposal.stamp)
    }

    mutating func confirm(_ store: Store, _ current: inout Match?) throws -> [Message] {
        guard case .verify(let incoming, false) = phase, let proposal else { throw GameError.illegal }
        var replies: [Message] = [.verified(proposal.stamp)]
        phase = .verify(incoming: incoming, confirmed: true)
        if peerVerified { replies.append(try install(store, &current)) }
        return replies
    }

    mutating func rematch(_ store: Store, _ current: inout Match?) throws -> Message {
        guard let game = current, game.board.finished, !game.pending,
            let players = game.setup.players
        else { throw GameError.illegal }
        switch phase {
        case .playing:
            let setup = Setup(players: Array(players.reversed()))
            proposal = try Match(setup, us: game.us.other, key: local, peer: remote)
            phase = .offering
            return .rematch(setup)
        case .offered:
            return try install(store, &current)
        default: throw GameError.illegal
        }
    }

    mutating func declineRematch() throws -> Message {
        guard phase == .offered else { throw GameError.illegal }
        proposal = nil
        phase = .playing
        return .noRematch
    }

    mutating func receive(_ message: Message, _ store: Store, _ current: inout Match?) throws -> Message? {
        switch (phase, message) {
        case (_, .ping): return .pong
        case (_, .pong): return nil
        case (.awaitingInvite, .invite(let setup)):
            proposal = try Match(setup, us: .white, key: local, peer: remote)
            phase = .verify(incoming: true, confirmed: false)
        case (.verify(_, let confirmed), .verified(let stamp)):
            guard stamp == proposal?.stamp else { throw GameError.invalid }
            peerVerified = true
            if confirmed { return try install(store, &current) }
        case (.recovering, .history(let history)):
            guard var game = current else { throw GameError.invalid }
            let head = try store.update(&game) { try $0.reconcile(history) }
            current = game
            phase = .starting
            return .ready(head)
        case (.starting, .ready(let stamp)):
            guard var game = current, game.stamp == stamp else { throw GameError.divergent }
            try store.update(&game) { try $0.acknowledge(stamp) }
            current = game
            phase = .playing
        case (.playing, .action(let step)), (.offering, .action(let step)), (.offered, .action(let step)):
            guard var game = current else { throw GameError.invalid }
            let ack = try store.update(&game) { try $0.receive(step) }
            current = game
            return .ack(ack)
        case (.playing, .ack(let ack)), (.offering, .ack(let ack)), (.offered, .ack(let ack)):
            guard var game = current else { throw GameError.invalid }
            try store.update(&game) { try $0.acknowledge(ack) }
            current = game
        case (.playing, .rematch(let setup)), (.offering, .rematch(let setup)):
            guard let game = current, game.board.finished, !game.pending,
                game.setup.id != setup.id
            else { throw GameError.illegal }
            let offer = try Match(setup, us: game.us.other, key: local, peer: remote)
            if phase == .playing {
                proposal = offer
                phase = .offered
            } else if game.us == .white {
                // Crossed offers already imply consent. The previous Black player's ID wins.
                proposal = offer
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
}
