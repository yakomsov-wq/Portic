import Foundation

public struct InstalledGame: Codable, Identifiable, Hashable, Sendable {
    public var game: Game
    public var installedAt: Date
    /// Сколько игра занимает на диске после распаковки.
    public var diskSize: Int64
    public var id: String { game.id }
}

/// Установленные игры на диске.
///
///     Games/<id>/game.json     описание установленной версии
///     Games/<id>/content/      файлы игры
///     Staging/<uuid>/          сюда распаковывается новая версия
///     Previous/<id>/           старая версия на время подмены
///
/// Новая версия встаёт на место двумя переименованиями. Если приложение упало между ними,
/// `recover()` при следующем запуске вернёт старую.
public final class GameLibrary: @unchecked Sendable {
    public enum Failure: LocalizedError, Equatable {
        case checksumMismatch
        case missingEntryPoint
        case unsupportedEngine

        public var errorDescription: String? {
            switch self {
            case .checksumMismatch: "Файл скачался с ошибкой: контрольная сумма не совпала."
            case .missingEntryPoint: "В архиве нет файла запуска игры."
            case .unsupportedEngine: "Эта версия Portic не умеет запускать такие игры."
            }
        }
    }

    private let files = FileManager.default
    private let lock = NSLock()
    private let games: URL, staging: URL, previous: URL

    public init(root: URL) throws {
        games = root.appendingPathComponent("Games", isDirectory: true)
        staging = root.appendingPathComponent("Staging", isDirectory: true)
        previous = root.appendingPathComponent("Previous", isDirectory: true)
        try recover()
    }

    public func installed() -> [InstalledGame] {
        lock.withLock {
            let folders = (try? files.contentsOfDirectory(at: games, includingPropertiesForKeys: nil)) ?? []
            return folders.compactMap { read(in: $0) }.sorted { $0.installedAt < $1.installedAt }
        }
    }

    public func contentURL(for id: String) -> URL {
        games.appendingPathComponent(id, isDirectory: true).appendingPathComponent("content", isDirectory: true)
    }

    /// Проверяет sha256, распаковывает и ставит игру. При любой ошибке прежняя версия остаётся на месте.
    @discardableResult
    public func install(_ game: Game, from archive: URL, limits: SafeUnzip.Limits = .init(), now: Date = .now) throws -> InstalledGame {
        guard let entryPoint = game.engine.entryPoint else { throw Failure.unsupportedEngine }
        guard try FileHash.sha256(of: archive) == game.sha256 else { throw Failure.checksumMismatch }

        let work = staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: work) }
        let content = work.appendingPathComponent("content", isDirectory: true)
        try SafeUnzip.unzip(archive, to: content, limits: limits)
        guard files.fileExists(atPath: content.appendingPathComponent(entryPoint).path) else { throw Failure.missingEntryPoint }

        let record = InstalledGame(game: game, installedAt: now, diskSize: Self.size(of: content))
        try Self.encoder.encode(record).write(to: work.appendingPathComponent("game.json"), options: .atomic)

        try lock.withLock {
            let place = games.appendingPathComponent(game.id, isDirectory: true)
            let old = previous.appendingPathComponent(game.id, isDirectory: true)
            try? files.removeItem(at: old)
            let hadOld = files.fileExists(atPath: place.path)
            if hadOld { try files.moveItem(at: place, to: old) }
            do {
                try files.moveItem(at: work, to: place)
            } catch {
                if hadOld { try? files.moveItem(at: old, to: place) }
                throw error
            }
            try? files.removeItem(at: old)
        }
        return record
    }

    public func remove(_ id: String) throws {
        guard Game.isValidID(id) else { return }
        try lock.withLock {
            // Сначала переименовать, потом удалять: полуудалённая игра не останется в списке.
            let trash = staging.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try files.moveItem(at: games.appendingPathComponent(id, isDirectory: true), to: trash)
            try? files.removeItem(at: trash)
        }
    }

    /// Возвращает старую версию, если подмена оборвалась, и убирает мусор от незаконченных установок.
    private func recover() throws {
        for folder in [games, previous] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        for old in (try? files.contentsOfDirectory(at: previous, includingPropertiesForKeys: nil)) ?? [] {
            let place = games.appendingPathComponent(old.lastPathComponent, isDirectory: true)
            if read(in: place) == nil, read(in: old) != nil {
                try? files.removeItem(at: place)
                try? files.moveItem(at: old, to: place)
            }
            try? files.removeItem(at: old)
        }
        try? files.removeItem(at: staging)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
    }

    private func read(in folder: URL) -> InstalledGame? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("game.json")),
              let record = try? Self.decoder.decode(InstalledGame.self, from: data),
              record.id == folder.lastPathComponent else { return nil }
        return record
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public static func size(of folder: URL) -> Int64 {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}

extension GameEngine {
    /// Файл, с которого запускается игра. nil значит, что запускать такие игры мы пока не умеем.
    public var entryPoint: String? {
        switch self {
        case .html5: "index.html"
        case .godot, .doom, .unknown: nil
        }
    }
}
