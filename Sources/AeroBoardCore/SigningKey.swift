import CryptoKit
import Foundation

typealias Bytes = [UInt8]

extension Array where Element == UInt8 {
    static func randomID() -> Self {
        var generator = SystemRandomNumberGenerator()
        return (0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) }
    }

    var sha256: Self { Array(SHA256.hash(data: Data(self))) }

    var hex: String {
        let digits = Array("0123456789abcdef".utf8)
        return String(decoding: flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, as: UTF8.self)
    }

    init?(hex: String) {
        let chars = Array(hex.utf8)
        guard chars.count.isMultiple(of: 2) else { return nil }
        func nibble(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: byte - 48
            case 97...102: byte - 87
            default: nil
            }
        }
        self = []
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let high = nibble(chars[i]), let low = nibble(chars[i + 1]) else { return nil }
            append(high << 4 | low)
        }
    }
}

/// Only the save file contains the local Ed25519 seed. Wire messages carry public keys and signatures.
struct SigningKey: Codable, Equatable, Sendable {
    private let privateKey: Curve25519.Signing.PrivateKey
    var pin: Bytes { Array(privateKey.publicKey.rawRepresentation) }

    init() { privateKey = .init() }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.pin == rhs.pin }

    func sign(_ bytes: Bytes) throws -> String {
        try Bytes(rawSignature(for: bytes)).hex
    }

    func rawSignature(for bytes: Bytes) throws -> Data {
        try privateKey.signature(for: Data(bytes))
    }

    static func verify(_ signature: String?, for bytes: Bytes, pin: Bytes) throws {
        guard let signature, signature.utf8.count == 128, let raw = Bytes(hex: signature) else {
            throw GameError.identity
        }
        try verifyRaw(Data(raw), for: bytes, pin: pin)
    }

    static func verifyRaw(_ signature: Data, for bytes: Bytes, pin: Bytes) throws {
        guard signature.count == 64,
            let key = try? Curve25519.Signing.PublicKey(rawRepresentation: Data(pin)),
            key.isValidSignature(signature, for: Data(bytes))
        else { throw GameError.identity }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Bytes(privateKey.rawRepresentation))
    }

    init(from decoder: Decoder) throws {
        let bytes = try decoder.singleValueContainer().decode(Bytes.self)
        if bytes.count == 32 {
            privateKey = try .init(rawRepresentation: Data(bytes))
        } else {
            // Version 1 files used the fixed 83-byte Ed25519 OneAsymmetricKey encoding.
            guard bytes.count == 83,
                bytes.prefix(16).elementsEqual([
                    0x30, 0x51, 2, 1, 1, 0x30, 5, 6, 3, 0x2b, 0x65, 0x70, 4, 0x22, 4, 0x20,
                ]), bytes[48..<51].elementsEqual([0x81, 0x21, 0])
            else { throw GameError.identity }
            privateKey = try .init(rawRepresentation: Data(bytes[16..<48]))
            guard bytes.suffix(32).elementsEqual(pin) else { throw GameError.identity }
        }
    }
}
