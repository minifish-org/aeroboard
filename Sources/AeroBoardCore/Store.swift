import Darwin
import Foundation

struct Library: Sendable {
    var games: [SavedGame] = []
    var damaged = 0
}

struct Store: Sendable {
    let directory: URL
    private static let limit = 64 * 1024
    // Sorted JSON on disk also escapes slashes in base64 signatures and salts.
    private static let routeLimit = 160 * 1024

    private struct Header: Decodable { let format: Int }

    private struct File<Value: Codable>: Codable {
        let format: Int
        let data: Value
        let checksum: Bytes
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    func url(_ id: Bytes) -> URL {
        directory.appending(path: id.hex + ".json")
    }

    func load(_ id: Bytes) throws -> Match {
        guard case .reversi(let match) = try loadRecord(id) else { throw GameError.damaged }
        return match
    }

    func loadRecord(_ id: Bytes) throws -> GameRecord {
        guard id.count == 16 else { throw GameError.damaged }
        let handle = try FileHandle(forReadingFrom: url(id))
        defer { try? handle.close() }
        guard let raw = try handle.read(upToCount: Self.routeLimit + 1), raw.count <= Self.routeLimit,
            let header = try? JSONDecoder().decode(Header.self, from: raw)
        else { throw GameError.damaged }
        if header.format == 4 {
            guard let file = try? JSONDecoder().decode(File<RouteArchive>.self, from: raw),
                file.data.setup.id == id, try encoder.encode(file) == raw,
                try Bytes(encoder.encode(file.data)).sha256 == file.checksum
            else { throw GameError.damaged }
            return .route(try RouteMatch(restoring: file.data))
        }
        guard raw.count <= Self.limit else { throw GameError.damaged }
        if header.format == 3 {
            guard let file = try? JSONDecoder().decode(File<FleetMatch>.self, from: raw),
                file.data.setup.id == id, try encoder.encode(file) == raw,
                try Bytes(encoder.encode(file.data)).sha256 == file.checksum
            else { throw GameError.damaged }
            try file.data.validate()
            return .fleet(file.data)
        }
        guard let file = try? JSONDecoder().decode(File<Match>.self, from: raw), file.data.setup.id == id
        else { throw GameError.damaged }
        let payload: Bytes
        switch file.format {
        case 1:
            // Original files hash the exact compact JSON object, including explicit nulls.
            let start = Data(#"{"format":1,"data":"#.utf8)
            guard raw.starts(with: start),
                let end = raw.range(of: Data(#","checksum":"#.utf8), options: .backwards),
                end.lowerBound > start.count
            else { throw GameError.damaged }
            payload = Bytes(raw[start.count..<end.lowerBound])
        case 2:
            guard try encoder.encode(file) == raw else { throw GameError.damaged }
            payload = try Bytes(encoder.encode(file.data))
        default: throw GameError.damaged
        }
        guard payload.sha256 == file.checksum else { throw GameError.damaged }
        try file.data.validate()
        return .reversi(file.data)
    }

    func list() throws -> Library {
        guard FileManager.default.fileExists(atPath: directory.path) else { return Library() }
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        var entries: [(Date, SavedGame)] = []
        var damaged = 0
        for file in urls where file.pathExtension == "json" {
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                values.isRegularFile == true,
                let id = Bytes(hex: file.deletingPathExtension().lastPathComponent),
                let match = try? loadRecord(id)
            else {
                damaged += 1
                continue
            }
            entries.append((values.contentModificationDate ?? .distantPast, match.summary))
        }
        entries.sort { ($0.0, $0.1.id) > ($1.0, $1.1.id) }
        return Library(games: entries.map(\.1), damaged: damaged)
    }

    func create(_ match: Match) throws { try create(.reversi(match)) }
    func create(_ record: GameRecord) throws { try write(record, replacing: nil) }

    /// A failed write never publishes the new board or releases an acknowledgement.
    @discardableResult
    func update<T>(_ match: inout Match, _ change: (inout Match) throws -> T) throws -> T {
        var next = match
        let result = try change(&next)
        if next != match {
            try write(.reversi(next), replacing: .reversi(match))
            match = next
        }
        return result
    }

    @discardableResult
    func update<T>(_ match: inout FleetMatch, _ change: (inout FleetMatch) throws -> T) throws -> T {
        var next = match
        let result = try change(&next)
        if next != match {
            try write(.fleet(next), replacing: .fleet(match))
            match = next
        }
        return result
    }

    func update(_ match: inout RouteMatch, _ change: (inout RouteMatch) throws -> Void) throws {
        var next = match
        try change(&next)
        if next != match {
            try write(.route(next), replacing: .route(match))
            match = next
        }
    }

    private func encode<Value: Codable>(_ value: Value, format: Int) throws -> Data {
        let checksum = try Bytes(encoder.encode(value)).sha256
        return try encoder.encode(File(format: format, data: value, checksum: checksum))
    }

    private func write(_ record: GameRecord, replacing old: GameRecord?) throws {
        let raw: Data
        switch record {
        case .route(let match):
            raw = try encode(match.archive, format: 4)
        case .reversi(let match):
            try match.validate()
            raw = try encode(match, format: 2)
        case .fleet(let match):
            try match.validate()
            raw = try encode(match, format: 3)
        }
        guard raw.count <= (record.kind == .route ? Self.routeLimit : Self.limit) else { throw GameError.damaged }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = open(directory.appending(path: ".writer").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw GameError.conflict }
        let id = record.stamp.id
        if let old {
            guard record.follows(old), try loadRecord(id) == old else { throw GameError.conflict }
        }

        // Keep the temporary file on the same volume, owner-only even before rename.
        let temp = directory.appending(path: "." + UUID().uuidString)
        let fd = open(temp.path, O_CREAT | O_WRONLY | O_EXCL, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { unlink(temp.path) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: raw)
        try handle.synchronize()
        try handle.close()
        guard renamex_np(temp.path, url(id).path, old == nil ? UInt32(RENAME_EXCL) : 0) == 0
        else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let folder = open(directory.path, O_RDONLY)
        if folder >= 0 {
            _ = fsync(folder)
            close(folder)
        }
    }
}
