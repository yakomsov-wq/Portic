import PorticCore
import UIKit
import XCTest
@testable import Portic

/// Тестам нужен scripts/test_server.py: он отдаёт файлы медленно, обрывает их и считает запросы.
enum TestServer {
    static let url = URL(string: "http://localhost:8765/")!

    static func get(_ path: String) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: URL(string: path, relativeTo: url)!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, "Сервер не ответил на \(path). Запущен ли scripts/test_server.py?")
        return data
    }

    static func game(_ id: String) async throws -> Game {
        let base = URL(string: "catalog.json", relativeTo: url)!.absoluteURL
        let catalog = try Catalog.parse(try await get("catalog.json"), baseURL: base)
        return try XCTUnwrap(catalog.games.first { $0.id == id })
    }

    static func count(_ name: String) async throws -> Int { Int(String(decoding: try await get("count/\(name)"), as: UTF8.self)) ?? -1 }
}

@MainActor
class AppTestCase: XCTestCase {
    var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("portic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    func wait(_ what: String, seconds: Double = 15, file: StaticString = #filePath, line: UInt = #line, until condition: () async throws -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Не дождались: \(what)", file: file, line: line)
        throw CancellationError()
    }
}
