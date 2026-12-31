import ImageIO
import PorticCore
import UIKit

enum CoverKind: String, CaseIterable, Sendable {
    /// Карточка, вытянутая на весь экран айфона, широкая для айпада.
    case card, tall, wide

    func url(of game: Game) -> URL {
        switch self {
        case .card: game.coverURL
        case .tall: game.coverTallURL ?? game.coverURL
        case .wide: game.coverWideURL ?? game.coverTallURL ?? game.coverURL
        }
    }
}

/// Обложки. Скачанные лежат в кэше, который можно очистить.
/// Обложки установленных игр хранятся отдельно и видны без интернета.
@MainActor
final class CoverStore {
    private let memory = NSCache<NSString, UIImage>()
    private var active: [URL: Task<Data, Error>] = [:]
    private let cache = Storage.cache.appendingPathComponent("Covers", isDirectory: true)
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
        memory.totalCostLimit = 150_000_000
    }

    private func cached(_ url: URL) -> URL { cache.appendingPathComponent(FileHash.sha256(of: url.absoluteString)) }
    private func kept(_ url: URL, _ id: String) -> URL {
        Storage.covers.appendingPathComponent(id, isDirectory: true).appendingPathComponent(FileHash.sha256(of: url.absoluteString))
    }

    func image(of game: Game, _ kind: CoverKind, pixels: CGFloat) async -> UIImage? {
        let url = kind.url(of: game)
        // Размеры округляем, чтобы не плодить копии одной картинки.
        let side = [240, 700, 1400, 2800].first { $0 >= Int(pixels) } ?? 2800
        let key = "\(url.absoluteString)#\(side)" as NSString
        if let image = memory.object(forKey: key) { return image }
        guard let data = await data(url, id: game.id) else { return nil }
        let image = await Task.detached(priority: .userInitiated) { Self.decode(data, side: side) }.value
        if let image { memory.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
        return image
    }

    private func data(_ url: URL, id: String) async -> Data? {
        for file in [kept(url, id), cached(url)] {
            if let data = try? Data(contentsOf: file) { return data }
        }
        let task = active[url] ?? Task { [session] in
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        }
        active[url] = task
        defer { active[url] = nil }
        guard let data = try? await task.value else { return nil }
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? data.write(to: cached(url), options: .atomic)
        return data
    }

    /// Сохраняет все обложки установленной игры, старые удаляет.
    func keep(_ game: Game) async {
        let folder = Storage.covers.appendingPathComponent(game.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var fresh = Set<String>()
        for kind in CoverKind.allCases {
            let url = kind.url(of: game), file = kept(url, game.id)
            guard let data = await data(url, id: game.id) else { return }
            try? data.write(to: file, options: .atomic)
            fresh.insert(file.lastPathComponent)
        }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !fresh.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    func forget(_ id: String) {
        try? FileManager.default.removeItem(at: Storage.covers.appendingPathComponent(id, isDirectory: true))
    }

    func clearCache() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: cache)
    }

    private nonisolated static func decode(_ data: Data, side: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
