import PorticCore
import XCTest
@testable import Portic

final class DownloadTests: AppTestCase {
    private var library: GameLibrary!
    private var downloads: DownloadManager!
    private var game: Game!
    private var inbox: URL { folder.appendingPathComponent("Downloads") }

    override func setUp() async throws {
        try await super.setUp()
        library = try GameLibrary(root: folder.appendingPathComponent("Library"))
        downloads = DownloadManager(library: library, folder: inbox)
        game = try await TestServer.game("radius-raid")
    }

    private func slow(_ kilobytes: Int) -> Game {
        var copy: Game = game
        copy.archiveURL = URL(string: "slow/\(kilobytes)/games/dist/radius-raid-\(copy.version).zip", relativeTo: TestServer.url)!.absoluteURL
        return copy
    }

    private func isFailed(_ item: DownloadManager.Item?) -> Bool {
        if case .failed = item?.phase { true } else { false }
    }

    func testDownloadsChecksAndInstalls() async throws {
        var told: [String] = []
        downloads.onInstalled = { told.append($0.id) }
        downloads.start(game)
        try await wait("установка") { downloads.items.isEmpty }
        XCTAssertEqual(library.installed().map(\.game), [game])
        XCTAssertEqual(told, ["radius-raid"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.contentURL(for: game.id).appendingPathComponent("index.html").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [], "временные файлы должны исчезнуть")
    }

    func testPauseAndResume() async throws {
        downloads.start(slow(10))
        let item = try XCTUnwrap(downloads.item(game.id))
        try await wait("первые байты") { item.received > 3_000 }
        downloads.pause(game.id)
        XCTAssertEqual(item.phase, .paused)
        try await Task.sleep(for: .milliseconds(400))
        let stopped = item.received
        XCTAssertGreaterThan(stopped, 0, "после паузы скачанное не теряется")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(item.received, stopped, "на паузе ничего не качается")
        downloads.resume(game.id)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertGreaterThanOrEqual(item.received, stopped, "продолжаем с того же места, а не сначала")
        try await wait("установка") { downloads.items.isEmpty }
        XCTAssertEqual(library.installed().count, 1)
    }

    func testPausedDownloadSurvivesRestart() async throws {
        downloads.start(slow(10))
        try await wait("первые байты") { (downloads.item(game.id)?.received ?? 0) > 3_000 }
        await downloads.suspendAll()

        let next = DownloadManager(library: library, folder: inbox)
        let item = try XCTUnwrap(next.item(game.id))
        XCTAssertEqual(item.phase, .paused)
        XCTAssertGreaterThan(item.received, 0)
        next.resume(game.id)
        try await wait("установка") { next.items.isEmpty }
        XCTAssertEqual(library.installed().count, 1)
    }

    func testQuickPauseResumeDoesNotBreakDownload() async throws {
        downloads.start(slow(20))
        for _ in 0..<4 {
            downloads.pause(game.id)
            downloads.resume(game.id)
            try await Task.sleep(for: .milliseconds(120))
        }
        try await wait("установка", seconds: 30) { downloads.items.isEmpty }
        XCTAssertEqual(library.installed().count, 1)
    }

    func testCancelLeavesNothing() async throws {
        downloads.start(slow(10))
        try await wait("первые байты") { (downloads.item(game.id)?.received ?? 0) > 0 }
        downloads.cancel(game.id)
        XCTAssertTrue(downloads.items.isEmpty)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [])
        XCTAssertTrue(library.installed().isEmpty)
    }

    func testBadUpdateKeepsOldVersion() async throws {
        downloads.start(game)
        try await wait("первая версия") { downloads.items.isEmpty }
        var broken: Game = game
        broken.version = "2.0.0"
        broken.sha256 = String(repeating: "a", count: 64)
        downloads.start(broken)
        try await wait("ошибка") { isFailed(downloads.item(game.id)) }
        XCTAssertEqual(library.installed().first?.game.version, game.version)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.contentURL(for: game.id).appendingPathComponent("index.html").path))

        // В каталоге исправили запись: повтор качает уже её.
        var fixed: Game = game
        fixed.version = "2.0.1"
        downloads.start(fixed)
        try await wait("исправленная версия") { downloads.items.isEmpty }
        XCTAssertEqual(library.installed().first?.game.version, "2.0.1")
    }

    func testServerErrorIsShown() async throws {
        var missing: Game = game
        missing.archiveURL = URL(string: "status/404", relativeTo: TestServer.url)!.absoluteURL
        downloads.start(missing)
        try await wait("ошибка") { isFailed(downloads.item(game.id)) }
        XCTAssertEqual(downloads.item(game.id)?.status, "Файл игры не найден на сервере")
    }
}
