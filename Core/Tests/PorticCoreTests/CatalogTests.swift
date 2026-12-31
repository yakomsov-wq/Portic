import XCTest
@testable import PorticCore

final class CatalogTests: XCTestCase {
    private let base = URL(string: "https://example.com/portic/catalog.json")!

    private func entry(_ changes: [String: Any?] = [:]) -> [String: Any] {
        var game: [String: Any] = [
            "id": "2048", "title": "2048", "description": "Складывай плитки", "author": "Gabriele Cirulli",
            "license": "MIT", "source": "https://github.com/gabrielecirulli/2048", "engine": "html5",
            "version": "1.0.0", "size": 12345, "sha256": String(repeating: "Ab", count: 32),
            "url": "games/2048-1.0.0.zip", "cover": "covers/2048.jpg", "controls": "Одним пальцем",
            "orientation": "portrait", "needsInternet": false,
        ]
        for (key, value) in changes { game[key] = value }
        return game
    }

    private func parse(_ games: [[String: Any]], schema: Int = 1) throws -> Catalog {
        try Catalog.parse(JSONSerialization.data(withJSONObject: ["schema": schema, "games": games]), baseURL: base)
    }

    func testParsesAllFieldsAndResolvesRelativeLinks() throws {
        let catalog = try parse([entry(["coverTall": "covers/tall.jpg"])])
        let game = try XCTUnwrap(catalog.games.first)
        XCTAssertEqual(catalog.problems, [])
        XCTAssertEqual(game.id, "2048")
        XCTAssertEqual(game.summary, "Складывай плитки")
        XCTAssertEqual(game.engine, .html5)
        XCTAssertEqual(game.orientation, .portrait)
        XCTAssertEqual(game.size, 12345)
        XCTAssertFalse(game.needsInternet)
        XCTAssertEqual(game.sha256, String(repeating: "ab", count: 32))
        XCTAssertEqual(game.archiveURL.absoluteString, "https://example.com/portic/games/2048-1.0.0.zip")
        XCTAssertEqual(game.coverTallURL?.absoluteString, "https://example.com/portic/covers/tall.jpg")
        XCTAssertNil(game.coverWideURL)
    }

    func testAbsoluteLinksStayAsIs() throws {
        let game = try XCTUnwrap(try parse([entry(["url": "https://cdn.example.org/a.zip"])]).games.first)
        XCTAssertEqual(game.archiveURL.absoluteString, "https://cdn.example.org/a.zip")
    }

    func testBrokenEntriesAreSkippedAndTheRestSurvives() throws {
        let catalog = try parse([
            entry(["id": "../evil"]), entry(["id": "no-hash", "sha256": "123"]), entry(["id": "no-title", "title": nil]),
            entry(["id": "bad-size", "size": "много"]), entry(["id": "zero", "size": 0]),
            entry(["id": "bad-version", "version": "новая"]), entry(["id": "plain-http", "url": "http://example.com/a.zip"]),
            entry(["id": "file-link", "cover": "file:///etc/passwd"]), entry(["id": "good"]), entry(["id": "good"]),
        ])
        XCTAssertEqual(catalog.games.map(\.id), ["good"])
        XCTAssertEqual(catalog.problems.count, 9)
    }

    func testUnknownEngineIsKeptButHasNoEntryPoint() throws {
        let game = try XCTUnwrap(try parse([entry(["engine": "unity"])]).games.first)
        XCTAssertEqual(game.engine, .unknown)
        XCTAssertNil(game.engine.entryPoint)
    }

    func testRejectsForeignAndFutureFiles() {
        XCTAssertThrowsError(try Catalog.parse(Data("<html>".utf8), baseURL: base)) { XCTAssertEqual($0 as? Catalog.ParseError, .notACatalog) }
        XCTAssertThrowsError(try Catalog.parse(Data(#"{"foo":1}"#.utf8), baseURL: base))
        XCTAssertThrowsError(try parse([], schema: 2)) { XCTAssertEqual($0 as? Catalog.ParseError, .unsupportedSchema(2)) }
    }

    func testGameSurvivesEncoding() throws {
        let game = try XCTUnwrap(try parse([entry()]).games.first)
        XCTAssertEqual(try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(game)), game)
    }

    func testVersionsCompareAsNumbers() {
        XCTAssertLessThan(AppVersion("1.9")!, AppVersion("1.10")!)
        XCTAssertLessThan(AppVersion("1.0.0")!, AppVersion("1.0.1")!)
        XCTAssertEqual(AppVersion("1.0")!, AppVersion("1.0.0")!)
        XCTAssertNil(AppVersion("1.x"))
        XCTAssertNil(AppVersion(""))
        XCTAssertNil(AppVersion("1.-2"))
    }

    func testHTTPOnlyForLocalhost() {
        XCTAssertTrue(URL(string: "http://localhost:8765/c.json")!.isAllowedForDownload)
        XCTAssertFalse(URL(string: "http://localhost.evil.com/c.json")!.isAllowedForDownload)
        XCTAssertFalse(URL(string: "ftp://example.com/c.json")!.isAllowedForDownload)
    }
}
