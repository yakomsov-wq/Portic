import Foundation

public struct PlayRecord: Codable, Equatable, Sendable {
    public var lastPlayed: Date
    public var seconds: Double
}

/// Когда и сколько играли. Нужен для «последней игры» на главном экране.
public struct PlayHistory: Codable, Equatable, Sendable {
    public private(set) var records: [String: PlayRecord] = [:]

    public init() {}

    public subscript(id: String) -> PlayRecord? { records[id] }

    public mutating func started(_ id: String, at date: Date = .now) {
        records[id] = PlayRecord(lastPlayed: date, seconds: records[id]?.seconds ?? 0)
    }

    public mutating func add(seconds: Double, to id: String) {
        guard seconds > 0, seconds.isFinite, var record = records[id] else { return }
        record.seconds += seconds
        records[id] = record
    }

    public mutating func forget(_ id: String) { records[id] = nil }

    /// Последняя запущенная игра, а если ни одну не запускали, то последняя установленная.
    public func latest(among games: [InstalledGame]) -> InstalledGame? {
        games.filter { records[$0.id] != nil }.max { records[$0.id]!.lastPlayed < records[$1.id]!.lastPlayed }
            ?? games.max { $0.installedAt < $1.installedAt }
    }
}
