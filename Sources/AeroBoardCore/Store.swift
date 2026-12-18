import Darwin
import Foundation

struct Library: Sendable {
    var games: [SavedGame] = []
    var damaged = 0
}

struct Store: Sendable {
    let directory: URL
    private static let limit = 64 * 1024

    private struct File: Codable {
        let format: Int
        let data: Match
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
        guard id.count == 16 else { throw GameError.damaged }
        let handle = try FileHandle(forReadingFrom: url(id))
        defer { try? handle.close() }
        guard let raw = try handle.read(upToCount: Self.limit + 1), raw.count <= Self.limit,
            let file = try? JSONDecoder().decode(File.self, from: raw), file.data.setup.id == id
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
        return file.data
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
                let match = try? load(id)
            else {
                damaged += 1
                continue
            }
            let summary = SavedGame(
                id: id.hex, us: match.us, level: match.level, branch: match.source != nil,
                finished: match.board.finished, black: match.board.score(.black),
                white: match.board.score(.white), sequence: match.log.count)
            entries.append((values.contentModificationDate ?? .distantPast, summary))
        }
        entries.sort { ($0.0, $0.1.id) > ($1.0, $1.1.id) }
        return Library(games: entries.map(\.1), damaged: damaged)
    }

    func create(_ match: Match) throws { try write(match, replacing: nil) }

    /// A failed write never publishes the new board or releases an acknowledgement.
    @discardableResult
    func update<T>(_ match: inout Match, _ change: (inout Match) throws -> T) throws -> T {
        var next = match
        let result = try change(&next)
        if next != match {
            try write(next, replacing: match)
            match = next
        }
        return result
    }

    private func write(_ match: Match, replacing old: Match?) throws {
        try match.validate()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = open(directory.appending(path: ".writer").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw GameError.conflict }
        let id = match.setup.id
        if let old {
            guard old.setup == match.setup, old.us == match.us, old.key == match.key,
                old.level == match.level, old.source == match.source,
                match.log.starts(with: old.log), match.confirmed >= old.confirmed,
                try load(id) == old
            else { throw GameError.conflict }
        }
        let checksum = try Bytes(encoder.encode(match)).sha256
        let raw = try encoder.encode(File(format: 2, data: match, checksum: checksum))
        guard raw.count <= Self.limit else { throw GameError.damaged }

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
