import CryptoKit
import Foundation
import Network
import Security

/// The ephemeral certificate changes on every search. Fit both commitments in a DNS label.
struct Peer: Hashable, Sendable {
    let name: String
    let certificate: Bytes
    enum Scope: Hashable, Sendable {
        case lobby, assembling, resumeReversi
        case resumeRoute(Bytes)
        case resumeFleet(Bytes)

        var prefix: String {
            switch self {
            case .lobby: "l1-"
            case .assembling: "a4-"
            case .resumeReversi: "r2-"
            case .resumeFleet: "d2-"
            case .resumeRoute: "g3-"
            }
        }

        var context: Bytes {
            if case .resumeFleet(let id) = self { return id }
            if case .resumeRoute(let pair) = self { return pair }
            return []
        }

        // An inviter adding more people must still be discoverable for TLS
        // verification, but is no longer a candidate for a new table.
        func discover(_ name: String) -> Peer? {
            switch self {
            case .lobby: Peer(name: name, scope: .lobby) ?? Peer(name: name, scope: .assembling)
            case .assembling: Peer(name: name, scope: .lobby)
            default: Peer(name: name, scope: self)
            }
        }
    }

    let scope: Scope

    init(certificate: Bytes, pin: Bytes, scope: Scope) {
        self.certificate = certificate
        self.scope = scope
        let prefix = scope.prefix
        let tag = (Bytes(prefix.utf8) + certificate + pin + scope.context).sha256.prefix(14)
        name = prefix + certificate.hex + Bytes(tag).hex
    }

    init?(name: String, scope: Scope) {
        guard name.utf8.count == 63, name.hasPrefix(scope.prefix),
            let bytes = Bytes(hex: String(name.dropFirst(3))), bytes.count == 30
        else { return nil }
        self.name = name
        self.scope = scope
        certificate = Bytes(bytes.prefix(16))
    }

    var label: String {
        let birds = ["Swift", "Kite", "Crane", "Puffin", "Finch", "Robin", "Tern", "Swan"]
        return birds[Int(certificate[0]) % birds.count] + " " + name.suffix(6).uppercased()
    }

    func matches(_ pin: Bytes) -> Bool {
        self == Peer(certificate: certificate, pin: pin, scope: scope)
    }

    static func choices(_ peers: [Peer]) -> [Player] {
        Dictionary(grouping: peers.filter { $0.scope == .lobby }, by: \.label).map { label, peers in
            Player(label: label, token: peers.count == 1 ? peers.first?.name : nil)
        }.sorted { $0.label < $1.label }
    }

    func prefersOutgoing(to peer: Peer) -> Bool { name < peer.name }
}

/// Bind the durable match identity to this TLS handshake and this advertisement.
struct Proof: Codable, Equatable, Sendable {
    let pin: Bytes
    let signature: String

    private static func challenge(_ peer: Peer, _ binding: Bytes) -> Bytes {
        Bytes("AeroBoard/Proof/v2\0".utf8) + Bytes(peer.name.utf8) + binding
    }

    init(key: SigningKey, peer: Peer, binding: Bytes) throws {
        pin = key.pin
        signature = try key.sign(Self.challenge(peer, binding))
    }

    func verify(_ peer: Peer, binding: Bytes, expected: Bytes?) throws {
        guard pin.count == 32, peer.matches(pin), expected == nil || expected == pin
        else { throw GameError.identity }
        try SigningKey.verify(signature, for: Self.challenge(peer, binding), pin: pin)
    }
}

/// A short-lived in-memory TLS identity. Security performs the TLS handshake and key checks.
/// No keychain entry, certificate authority, clock synchronization or account is required.
struct Identity {
    let certificate: Bytes
    private let identity: sec_identity_t

    init() throws {
        let key = P256.Signing.PrivateKey()
        let der = try Self.certificate(for: key)
        let attributes =
            [
                kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
                kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            ] as CFDictionary
        guard let privateKey = SecKeyCreateWithData(key.x963Representation as CFData, attributes, nil),
            let leaf = SecCertificateCreateWithData(nil, der as CFData),
            let pair = SecIdentityCreate(nil, leaf, privateKey),
            let identity = sec_identity_create(pair)
        else { throw GameError.identity }
        self.identity = identity
        certificate = Bytes(Bytes(der).sha256.prefix(16))
    }

    // Encode the fixed X.509 structure needed by SecIdentity. CryptoKit provides
    // the SPKI and ECDSA-with-SHA256 signature. Only public data enters this DER.
    private static func certificate(for key: P256.Signing.PrivateKey) throws -> Data {
        func field(_ tag: UInt8, _ bytes: Bytes) -> Bytes {
            let n = bytes.count
            let size: Bytes =
                n < 128
                ? [UInt8(n)]
                : n < 256
                    ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 255)]
            return [tag] + size + bytes
        }
        let name = field(0x30, field(0x31, field(0x30, [6, 3, 0x55, 4, 3] + field(12, Bytes("AeroBoard".utf8)))))
        let algorithm = field(0x30, [6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2])
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss'Z'"
        let now = Date()
        let validity = field(
            0x30,
            [-86400.0, 86400.0].flatMap {
                field(0x18, Bytes(formatter.string(from: now.addingTimeInterval($0)).utf8))
            })
        var body = field(0xa0, [2, 1, 2])
        body += field(2, [1] + Bytes.randomID())
        body += algorithm + name + validity + name
        body += key.publicKey.derRepresentation
        let tbs = field(0x30, body)
        let signature = try key.signature(for: Data(tbs)).derRepresentation
        return Data(field(0x30, tbs + algorithm + field(3, [0] + signature)))
    }

    private static func fingerprint(_ leaf: SecCertificate) -> Bytes {
        Bytes(Bytes(SecCertificateCopyData(leaf) as Data).sha256.prefix(16))
    }

    func parameters(
        queue: DispatchQueue, verify: @escaping @Sendable (Bytes, @escaping (Bool) -> Void) -> Void
    ) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_local_identity(options, identity)
        sec_protocol_options_set_tls_tickets_enabled(options, false)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_peer_authentication_required(options, true)
        sec_protocol_options_set_verify_block(
            options,
            { _, trust, complete in
                let trust = sec_trust_copy_ref(trust).takeRetainedValue()
                guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
                    chain.count == 1, let leaf = chain.first
                else {
                    complete(false)
                    return
                }
                // The exact advertised certificate is the trust anchor. A second check
                // proves possession of the advertised Ed25519 key before any game traffic.
                verify(Self.fingerprint(leaf), complete)
            }, queue)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    struct Channel {
        let certificate, binding: Bytes
        let code: String
    }

    static func channel(_ connection: NWConnection) throws -> Channel {
        guard let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata
        else { throw GameError.identity }
        let metadata = tls.securityProtocolMetadata
        var chain: [Bytes] = []
        guard
            sec_protocol_metadata_access_peer_certificate_chain(
                metadata,
                { certificate in
                    chain.append(fingerprint(sec_certificate_copy_ref(certificate).takeRetainedValue()))
                }), chain.count == 1
        else { throw GameError.identity }
        func export(_ label: String) throws -> Bytes {
            guard let secret = sec_protocol_metadata_create_secret(metadata, label.utf8.count, label, 32)
            else { throw GameError.identity }
            let bytes = Bytes(secret as DispatchData)
            guard bytes.count == 32 else { throw GameError.identity }
            return bytes
        }
        let code = try export("EXPORTER-AeroBoard-Verification-v2").hex.uppercased()
        return try Channel(
            certificate: chain[0], binding: export("EXPORTER-Channel-Binding"),
            code: String(code.prefix(6)) + " " + String(code.dropFirst(6).prefix(6)))
    }
}
