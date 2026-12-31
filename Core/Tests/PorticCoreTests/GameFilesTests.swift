import XCTest
@testable import PorticCore

final class GameFilesTests: TemporaryFolderTestCase {
    private var game: GameFiles!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let root = folder.appendingPathComponent("game")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data("0123456789".utf8).write(to: root.appendingPathComponent("data.bin"))
        for name in ["index.html", "sub/index.html", "engine.wasm", "моя игра.js"] { try Data("x".utf8).write(to: root.appendingPathComponent(name)) }
        try Data("секрет".utf8).write(to: folder.appendingPathComponent("secret.txt"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("leak.txt"), withDestinationURL: folder.appendingPathComponent("secret.txt"))
        game = GameFiles(id: "demo", root: root, allowsInternet: false)
    }

    private func get(_ url: String, method: String = "GET", range: String? = nil) -> GameFiles.Response {
        game.respond(to: URL(string: url)!, method: method, range: range)
    }

    func testServesFilesWithMimeTypes() {
        XCTAssertEqual(get("portic://demo/engine.wasm").headers["Content-Type"], "application/wasm")
        XCTAssertEqual(get("portic://demo/").headers["Content-Type"], "text/html; charset=utf-8")
        XCTAssertEqual(get("portic://demo/sub/").status, 200)
        XCTAssertEqual(get("portic://demo/index.html?v=3#x").status, 200)
        XCTAssertEqual(get("portic://demo/%D0%BC%D0%BE%D1%8F%20%D0%B8%D0%B3%D1%80%D0%B0.js").headers["Content-Type"], "text/javascript; charset=utf-8")
        XCTAssertEqual(MimeType.of("MP3"), "audio/mpeg")
        XCTAssertEqual(MimeType.of("pck"), "application/octet-stream")
    }

    func testStaysInsideTheGameFolder() {
        for url in ["portic://demo/../secret.txt", "portic://demo/%2e%2e/secret.txt", "portic://demo/sub/..%2F..%2Fsecret.txt",
                    "portic://demo/leak.txt", "portic://demo/nope.js", "portic://demo/..%5Csecret.txt"] {
            XCTAssertEqual(get(url).status, 404, url)
            XCTAssertNil(get(url).file, url)
        }
        XCTAssertEqual(get("portic://other/index.html").status, 403, "чужая игра")
        XCTAssertEqual(get("https://demo/index.html").status, 403)
        XCTAssertEqual(get("portic://demo/index.html", method: "POST").status, 405)
    }

    func testRanges() {
        let part = get("portic://demo/data.bin", range: "bytes=2-5")
        XCTAssertEqual(part.status, 206)
        XCTAssertEqual(part.range, 2..<6)
        XCTAssertEqual(part.headers["Content-Range"], "bytes 2-5/10")
        XCTAssertEqual(part.headers["Content-Length"], "4")
        XCTAssertEqual(get("portic://demo/data.bin", range: "bytes=7-").range, 7..<10)
        XCTAssertEqual(get("portic://demo/data.bin", range: "bytes=-3").range, 7..<10)
        XCTAssertEqual(get("portic://demo/data.bin", range: "bytes=0-999").range, 0..<10)
        XCTAssertEqual(get("portic://demo/data.bin", range: "bytes=10-").status, 416)
        XCTAssertEqual(get("portic://demo/data.bin", range: "мусор").status, 200)
        XCTAssertNil(get("portic://demo/data.bin", method: "HEAD").file)
    }

    func testContentPolicyDependsOnInternetFlag() {
        XCTAssertNotNil(get("portic://demo/").headers["Content-Security-Policy"])
        let online = GameFiles(id: "demo", root: game.root, allowsInternet: true)
        XCTAssertNil(online.respond(to: URL(string: "portic://demo/")!).headers["Content-Security-Policy"])
    }
}
