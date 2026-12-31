import Foundation

/// Снимок сохранений одной игры.
public struct GameSave: Codable, Equatable, Sendable {
    /// Растёт с каждым изменением. По нему решаем, что новее: файл или localStorage.
    public var revision: Int
    /// Содержимое localStorage как JSON-текст. Храним текстом, чтобы не потерять ни одного символа.
    public var items: String

    public init(revision: Int, items: String) {
        self.revision = revision
        self.items = items
    }
}

/// Резервная копия сохранений в файлах приложения. У каждой игры свой файл и ещё одна прошлая копия.
/// Папка не связана с папкой игры, поэтому обновление и удаление игры сохранения не трогают.
public final class SaveStore: @unchecked Sendable {
    public static let maxSize = 20_000_000

    private let folder: URL
    private let lock = NSLock()

    public init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }
    private func backup(_ id: String) -> URL { folder.appendingPathComponent("\(id).previous.json") }

    public func load(_ id: String) -> GameSave? {
        guard Game.isValidID(id) else { return nil }
        return lock.withLock { read(file(id)) ?? read(backup(id)) }
    }

    /// Возвращает false, если снимок старый или негодный и записывать его не стали.
    @discardableResult
    public func store(_ save: GameSave, for id: String) throws -> Bool {
        guard Game.isValidID(id), Self.isValid(save) else { return false }
        return try lock.withLock {
            let current = read(file(id))
            if let known = current ?? read(backup(id)), save.revision <= known.revision { return false }
            let data = try JSONEncoder().encode(save)
            if current != nil {
                try? FileManager.default.removeItem(at: backup(id))
                try? FileManager.default.copyItem(at: file(id), to: backup(id))
            }
            try data.write(to: file(id), options: .atomic)
            return true
        }
    }

    public func remove(_ id: String) {
        guard Game.isValidID(id) else { return }
        lock.withLock {
            try? FileManager.default.removeItem(at: file(id))
            try? FileManager.default.removeItem(at: backup(id))
        }
    }

    private func read(_ url: URL) -> GameSave? {
        guard let data = try? Data(contentsOf: url), let save = try? JSONDecoder().decode(GameSave.self, from: data),
              Self.isValid(save) else { return nil }
        return save
    }

    static func isValid(_ save: GameSave) -> Bool {
        save.revision > 0 && save.items.utf8.count <= maxSize && save.items.hasPrefix("{") && save.items.hasSuffix("}")
    }
}
