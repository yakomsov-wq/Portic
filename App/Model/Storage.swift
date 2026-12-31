import Foundation

/// Папки приложения. Сохранения и игры лежат в Application Support: он переживает установку новой IPA поверх старой.
enum Storage {
    static let root = folder(.applicationSupportDirectory, "Portic")
    static let library = root.appendingPathComponent("Library", isDirectory: true)
    static let saves = root.appendingPathComponent("Saves", isDirectory: true)
    static let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
    static let covers = root.appendingPathComponent("Covers", isDirectory: true)
    static let cache = folder(.cachesDirectory, "Portic")

    private static func folder(_ kind: FileManager.SearchPathDirectory, _ name: String) -> URL {
        FileManager.default.urls(for: kind, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }

    static func prepare() {
        let files = FileManager.default
        for url in [root, library, saves, downloads, covers, cache] {
            try? files.createDirectory(at: url, withIntermediateDirectories: true)
        }
        // Игры можно скачать заново, а сохранения нет: в резервную копию айфона идут только они.
        for url in [library, downloads, covers] {
            var url = url, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }

    static var freeSpace: Int64 {
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let important = values?.volumeAvailableCapacityForImportantUsage ?? 0
        return important > 0 ? important : Int64(values?.volumeAvailableCapacity ?? 0)
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func write<T: Encodable>(_ value: T, to url: URL) {
        try? JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
