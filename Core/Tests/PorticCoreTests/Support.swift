import XCTest
import ZIPFoundation
@testable import PorticCore

class TemporaryFolderTestCase: XCTestCase {
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("portic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    enum Item { case file(String, String), folder(String), symlink(String, String) }

    /// Пути пишутся в архив как есть, в том числе заведомо опасные.
    func makeZip(_ items: [Item], name: String = UUID().uuidString) throws -> URL {
        let url = folder.appendingPathComponent(name + ".zip")
        let archive = try Archive(url: url, accessMode: .create)
        for item in items {
            switch item {
            case .file(let path, let text):
                let data = Data(text.utf8)
                try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate) {
                    data.subdata(in: Int($0)..<Int($0) + $1)
                }
            case .folder(let path):
                try archive.addEntry(with: path, type: .directory, uncompressedSize: Int64(0)) { _, _ in Data() }
            case .symlink(let path, let target):
                let data = Data(target.utf8)
                try archive.addEntry(with: path, type: .symlink, uncompressedSize: Int64(data.count)) { _, _ in data }
            }
        }
        return url
    }

    func makeGame(id: String = "demo", version: String = "1.0.0", engine: GameEngine = .html5, archive: URL? = nil) throws -> Game {
        Game(id: id, title: "Демо", summary: "Описание", author: "Автор", license: "MIT",
             sourceURL: URL(string: "https://example.com/src")!, engine: engine, version: version, size: 10,
             sha256: try archive.map(FileHash.sha256(of:)) ?? String(repeating: "0", count: 64),
             archiveURL: URL(string: "https://example.com/a.zip")!, coverURL: URL(string: "https://example.com/c.jpg")!,
             controls: "Одним пальцем", orientation: .any, needsInternet: false)
    }

    func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    func list(_ url: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: url.path).sorted()) ?? [] }
}
