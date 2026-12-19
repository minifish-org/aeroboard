import Foundation
import Network

/// All Network.framework handlers, state and timer callbacks run on the game's serial queue.
/// A new Nearby activity gets a new Radio. Every handler is weak and checks the live link ID.
final class Radio: @unchecked Sendable {
    /// Bonjour can return retired advertisements while their withdrawals are
    /// propagating. One engine owns this history on its game queue. Other
    /// clients on the same Mac must still be able to discover us.
    final class LocalServices {
        private var recent: [String] = []

        func register(_ peer: Peer) -> Set<String> {
            recent.append(peer.name)
            if recent.count > 64 { recent.removeFirst() }
            return Set(recent)
        }
    }

    enum Event {
        case players
        case secured(Peer, Bytes, String, outgoing: Bool)
        case message(Message)
        case lost
        case problem(GameError)
    }

    enum Maintenance: Equatable {
        case wait, ping, retry, reconnect

        static func next(silent: TimeInterval, down: TimeInterval?, pending: (age: TimeInterval, retried: Bool)?)
            -> Self
        {
            if silent >= 5 { return .reconnect }
            if let down { return down >= 0.25 ? .reconnect : .wait }
            if let pending {
                if pending.age >= 4 { return .reconnect }
                if pending.age >= 1 && !pending.retried { return .retry }
            }
            // The direct iPhone/Mac path previously went idle in just over two seconds.
            return silent >= 0.5 ? .ping : .wait
        }
    }

    private final class Link {
        let connection: NWConnection
        let outgoing: Bool
        let started = ProcessInfo.processInfo.systemUptime
        var peer: Peer?
        var channel: Identity.Channel?
        var authenticated = false
        var frames = Frames()
        var partialSince: TimeInterval?
        var lastRead = ProcessInfo.processInfo.systemUptime
        var downSince: TimeInterval?
        var queued = 0

        init(_ connection: NWConnection, to peer: Peer?) {
            self.connection = connection
            self.peer = peer
            outgoing = peer != nil
        }
    }

    private static let service = "_aeroboard._tcp"
    private let queue: DispatchQueue
    private let identity: Identity
    let me: Peer
    let key: SigningKey
    private let expected: Bytes?
    private var emit: (Event) -> Void
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var timer: DispatchSourceTimer?
    private var endpoints: [Peer: NWEndpoint] = [:]
    private var verifying: [(certificate: Bytes, deadline: TimeInterval, complete: (Bool) -> Void)] = []
    private var links: [UUID: Link] = [:]
    private var selected: UUID?
    private var paired = false
    private var pending: (message: Message, sent: TimeInterval, retried: Bool)?
    private let started = ProcessInfo.processInfo.systemUptime
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var chosen: Peer? { selected.flatMap { links[$0]?.peer } }
    var outgoing: Bool { selected.flatMap { links[$0]?.outgoing } == true }
    var players: [Player] { Peer.choices(Array(endpoints.keys)) }

    convenience init(
        queue: DispatchQueue, saved: GameRecord?, coordinator: SigningKey?, emit: @escaping (Event) -> Void
    ) throws {
        if let saved, saved.key == nil || coordinator != nil { throw GameError.illegal }
        let scope: Peer.Scope
        switch saved {
        case nil: scope = coordinator == nil ? .lobby : .assembling
        case .reversi: scope = .resumeReversi
        case .fleet(let game): scope = .resumeFleet(game.stamp.id)
        case .route: throw GameError.illegal
        }
        try self.init(
            queue: queue, key: saved?.key ?? coordinator ?? SigningKey(), expected: saved?.peer, scope: scope,
            emit: emit)
    }

    init(queue: DispatchQueue, key: SigningKey, expected: Bytes?, scope: Peer.Scope, emit: @escaping (Event) -> Void)
        throws
    {
        self.queue = queue
        self.emit = emit
        identity = try Identity()
        self.key = key
        self.expected = expected
        me = Peer(certificate: identity.certificate, pin: key.pin, scope: scope)
    }

    func start(localServices: LocalServices, excluding seated: Set<String> = []) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        let parameters = identity.parameters(queue: queue) { [weak self] fingerprint, complete in
            guard let self, self.browser != nil else { return complete(false) }
            if self.peer(for: fingerprint) != nil { return complete(true) }
            // A new inviter may see us before Bonjour delivers their service
            // to us. Wait for that exact certificate, never a display name.
            guard self.chosen == nil, self.verifying.count < 4 else { return complete(false) }
            self.verifying.append((fingerprint, self.now + 3, complete))
        }
        let listener = try NWListener(using: parameters)
        self.listener = listener
        var advertisement = NWListener.Service(name: me.name, type: Self.service)
        advertisement.noAutoRename = true
        listener.service = advertisement
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, self.listener != nil, self.me.scope != .assembling, self.links.count < 4 else {
                connection.cancel()
                return
            }
            self.add(connection, to: nil)
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, self.listener != nil else { return }
            switch state {
            case .failed, .waiting: self.emit(.problem(.unavailable))
            default: break
            }
        }
        let search = NWParameters.tcp
        search.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: search)
        self.browser = browser
        let excluded = localServices.register(me).union(seated)
        browser.stateUpdateHandler = { [weak self] state in
            guard let self, self.browser != nil else { return }
            switch state {
            case .failed, .waiting: self.emit(.problem(.unavailable))
            default: break
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.browser != nil else { return }
            var found: [Peer: NWEndpoint] = [:]
            for result in results {
                guard case .service(let name, _, _, _) = result.endpoint, !excluded.contains(name),
                    let peer = self.me.scope.discover(name),
                    self.expected.map(peer.matches) ?? true
                else { continue }
                found[peer] = result.endpoint
                if found.count == 64 { break }
            }
            if self.endpoints != found {
                self.endpoints = found
                self.resolveCertificates()
                self.emit(.players)
            }
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        self.timer = timer
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        listener.start(queue: queue)
        browser.start(queue: queue)
    }

    private func peer(for certificate: Bytes) -> Peer? {
        let matches = endpoints.keys.filter { $0.certificate == certificate }
        guard matches.count == 1, let peer = matches.first,
            chosen == nil || chosen == peer
        else { return nil }
        return peer
    }

    private func resolveCertificates() {
        verifying.removeAll { request in
            let known = peer(for: request.certificate) != nil
            guard known || browser == nil || now >= request.deadline else { return false }
            request.complete(known)
            return true
        }
    }

    func invite(_ token: String) throws {
        guard selected == nil, let peer = me.scope.discover(token), peer.scope != .assembling,
            let endpoint = endpoints[peer], links.count < 4
        else { throw GameError.unavailable }
        let parameters = identity.parameters(queue: queue) { fingerprint, complete in
            complete(fingerprint == peer.certificate)
        }
        add(NWConnection(to: endpoint, using: parameters), to: peer)
    }

    private func add(_ connection: NWConnection, to peer: Peer?) {
        let id = UUID()
        let pendingLink = Link(connection, to: peer)
        if case .resumeRoute = me.scope { pendingLink.frames = Frames(routeGroup: true) }
        links[id] = pendingLink
        if peer != nil { selected = id }
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, let link = self.links[id] else { return }
            switch state {
            case .ready:
                do {
                    let channel = try Identity.channel(link.connection)
                    guard let peer = link.peer ?? self.peer(for: channel.certificate),
                        peer.certificate == channel.certificate
                    else { throw GameError.identity }
                    link.peer = peer
                    link.channel = channel
                    try self.write(.hello(Proof(key: self.key, peer: self.me, binding: channel.binding)), to: id)
                    self.read(id)
                } catch { self.drop(id) }
            case .failed, .cancelled: self.drop(id)
            case .waiting: link.downSince = link.downSince ?? self.now
            default: break
            }
        }
        connection.viabilityUpdateHandler = { [weak self] viable in
            guard let self, let link = self.links[id] else { return }
            link.downSince = viable ? nil : link.downSince ?? self.now
        }
        connection.start(queue: queue)
    }

    private func read(_ id: UUID) {
        links[id]?.connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) {
            [weak self] data, _, complete, error in
            guard let self, let link = self.links[id] else { return }
            do {
                if let data {
                    let messages = try link.frames.push(data)
                    if !messages.isEmpty { link.partialSince = nil }
                    if link.frames.incomplete { link.partialSince = link.partialSince ?? self.now }
                    for message in messages {
                        guard self.links[id] != nil else { return }
                        link.lastRead = self.now
                        if !link.authenticated {
                            try self.authenticate(message, on: id, link: link)
                        } else if self.selected == id {
                            switch message {
                            case .ping: try self.send(.pong)
                            case .pong: break
                            default: self.emit(.message(message))
                            }
                        }
                    }
                }
                if complete || error != nil { self.drop(id) } else { self.read(id) }
            } catch {
                if self.selected == id {
                    self.emit(.problem(error as? GameError ?? .invalid))
                }
                self.close(id)
            }
        }
    }

    private func authenticate(_ message: Message, on id: UUID, link: Link) throws {
        guard case .hello(let proof) = message, let peer = link.peer, let channel = link.channel,
            proof.pin != key.pin
        else { throw GameError.identity }
        try proof.verify(peer, binding: channel.binding, expected: expected)
        link.authenticated = true
        if let old = selected, old != id {
            guard !paired, !link.outgoing, links[old]?.outgoing == true, peer == chosen
            else {
                close(id)
                return
            }
            // Retain the losing inbound link until its owner has seen the winner.
            guard !me.prefersOutgoing(to: peer) else { return }
            close(old)
        }
        selected = id
        emit(.secured(peer, proof.pin, channel.code, outgoing: link.outgoing))
    }

    func lock() {
        paired = true
        stopDiscovery()
        for id in Array(links.keys) where id != selected { close(id) }
    }

    /// Both people verified this channel for AeroRoute. Transfer subsequent
    /// events on the same queue, including the next frame in a coalesced read.
    func joinRoute(_ receive: @escaping (Event) -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        lock()
        if let selected { links[selected]?.frames.allowRouteHistory() }
        emit = receive
    }

    private func stopDiscovery() {
        browser?.cancel()
        browser = nil
        listener?.cancel()
        listener = nil
        endpoints.removeAll()
        resolveCertificates()
    }

    func send(_ message: Message) throws {
        guard let selected, links[selected]?.authenticated == true else { throw GameError.unavailable }
        try write(message, to: selected)
        switch message {
        case .action, .fleetStep, .route(.history): pending = (message, now, false)
        default: break
        }
    }

    func acknowledged() { pending = nil }

    private func write(_ message: Message, to id: UUID) throws {
        guard let link = links[id], link.queued < 16 else { throw GameError.unavailable }
        link.queued += 1
        link.connection.send(
            content: try Frames.encode(message),
            completion: .contentProcessed { [weak self] error in
                guard let self, let link = self.links[id] else { return }
                link.queued -= 1
                if error != nil { self.drop(id) }
            })
    }

    private func close(_ id: UUID) {
        links.removeValue(forKey: id)?.connection.cancel()
        if id == selected { selected = nil }
    }

    private func drop(_ id: UUID) {
        let active = id == selected
        close(id)
        if active {
            if expected != nil && !paired { emit(.players) } else { emit(.lost) }
        }
    }

    func stop(_ final: Message? = nil) {
        timer?.cancel()
        timer = nil
        stopDiscovery()
        if let final, let id = selected, let link = links[id], link.authenticated,
            let bytes = try? Frames.encode(final)
        {
            links.removeValue(forKey: id)
            selected = nil
            let connection = link.connection
            connection.send(
                content: bytes, contentContext: .finalMessage, isComplete: true,
                completion: .contentProcessed { _ in connection.cancel() })
            queue.asyncAfter(deadline: .now() + 1) { connection.cancel() }
        }
        for id in Array(links.keys) { close(id) }
    }

    private func tick() {
        resolveCertificates()
        let time = now
        for (id, link) in links {
            if !link.authenticated && time - link.started >= 12 || link.partialSince.map({ time - $0 >= 10 }) == true {
                drop(id)
            }
        }
        guard timer != nil else { return }
        if expected != nil && !paired {
            guard time - started < 45 else {
                emit(.problem(.timeout))
                return
            }
            if selected == nil, let peer = endpoints.keys.first(where: { me.prefersOutgoing(to: $0) }) {
                try? invite(peer.name)
            }
        }
        guard let id = selected, let link = links[id], link.authenticated else { return }
        if !paired && time - link.started >= 90 {
            emit(.problem(.timeout))
            return
        }
        do {
            switch Maintenance.next(
                silent: time - link.lastRead, down: link.downSince.map { time - $0 },
                pending: pending.map { (time - $0.sent, $0.retried) })
            {
            case .wait: break
            case .ping: try send(.ping)
            case .retry:
                if let message = pending?.message {
                    pending?.retried = true
                    try write(message, to: id)
                }
            case .reconnect: drop(id)
            }
        } catch { drop(id) }
    }
}
