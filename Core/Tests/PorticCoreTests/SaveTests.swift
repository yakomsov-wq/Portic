import XCTest
@testable import PorticCore

final class SaveStoreTests: TemporaryFolderTestCase {
    private func store() throws -> SaveStore { try SaveStore(folder: folder.appendingPathComponent("Saves")) }
    private var file: URL { folder.appendingPathComponent("Saves/demo.json") }

    func testSaveSurvivesRestart() throws {
        let save = GameSave(revision: 1, items: #"{"bestScore":"2048","текст":"\ud83d\u2028"}"#)
        XCTAssertTrue(try store().store(save, for: "demo"))
        XCTAssertEqual(try store().load("demo"), save)
    }

    func testGamesDoNotShareSaves() throws {
        let saves = try store()
        try saves.store(.init(revision: 1, items: #"{"a":"1"}"#), for: "one")
        try saves.store(.init(revision: 1, items: #"{"a":"2"}"#), for: "two")
        saves.remove("one")
        XCTAssertNil(saves.load("one"))
        XCTAssertEqual(saves.load("two")?.items, #"{"a":"2"}"#)
    }

    func testOldRevisionNeverOverwritesNewer() throws {
        let saves = try store()
        try saves.store(.init(revision: 5, items: #"{"a":"5"}"#), for: "demo")
        XCTAssertFalse(try saves.store(.init(revision: 5, items: "{}"), for: "demo"))
        XCTAssertFalse(try saves.store(.init(revision: 4, items: "{}"), for: "demo"))
        XCTAssertEqual(saves.load("demo")?.items, #"{"a":"5"}"#)
    }

    func testDamagedFileFallsBackToPreviousCopy() throws {
        let saves = try store()
        try saves.store(.init(revision: 1, items: #"{"a":"1"}"#), for: "demo")
        try saves.store(.init(revision: 2, items: #"{"a":"2"}"#), for: "demo")
        try Data("{\"revision\":3,".utf8).write(to: file)
        XCTAssertEqual(saves.load("demo")?.revision, 1)
        XCTAssertTrue(try saves.store(.init(revision: 3, items: #"{"a":"3"}"#), for: "demo"))
        XCTAssertEqual(saves.load("demo")?.revision, 3)
    }

    func testRejectsBadInput() throws {
        let saves = try store()
        XCTAssertFalse(try saves.store(.init(revision: 1, items: "{}"), for: "../../evil"))
        XCTAssertFalse(try saves.store(.init(revision: 1, items: "не json"), for: "demo"))
        XCTAssertFalse(try saves.store(.init(revision: 0, items: "{}"), for: "demo"))
        XCTAssertNil(saves.load("demo"))
    }

    func testSavesSurviveUpdateAndRemovalOfTheGame() throws {
        let library = try GameLibrary(root: folder), saves = try store()
        let first = try makeZip([.file("index.html", "v1")]), second = try makeZip([.file("index.html", "v2")])
        try library.install(makeGame(archive: first), from: first)
        try saves.store(.init(revision: 1, items: #"{"level":"7"}"#), for: "demo")
        try library.install(makeGame(version: "2.0.0", archive: second), from: second)
        XCTAssertEqual(saves.load("demo")?.items, #"{"level":"7"}"#)
        try library.remove("demo")
        XCTAssertEqual(saves.load("demo")?.items, #"{"level":"7"}"#)
    }
}

final class HistoryAndPhrasesTests: TemporaryFolderTestCase {
    func testLatestGame() throws {
        let a = InstalledGame(game: try makeGame(id: "a"), installedAt: .init(timeIntervalSince1970: 1), diskSize: 1)
        let b = InstalledGame(game: try makeGame(id: "b"), installedAt: .init(timeIntervalSince1970: 2), diskSize: 1)
        var history = PlayHistory()
        XCTAssertNil(history.latest(among: []))
        XCTAssertEqual(history.latest(among: [a, b])?.id, "b", "никто не играл: последняя установленная")
        history.started("a", at: .init(timeIntervalSince1970: 10))
        XCTAssertEqual(history.latest(among: [a, b])?.id, "a")
        history.started("удалённая", at: .init(timeIntervalSince1970: 99))
        XCTAssertEqual(history.latest(among: [a, b])?.id, "a")
        history.add(seconds: 30, to: "a"); history.add(seconds: -5, to: "a"); history.add(seconds: 31, to: "a")
        XCTAssertEqual(history["a"]?.seconds, 61)
        XCTAssertEqual(try JSONDecoder().decode(PlayHistory.self, from: JSONEncoder().encode(history)), history)
    }

    func testSizes() {
        XCTAssertEqual(Phrases.size(48_000_000), "48 МБ")
        XCTAssertEqual(Phrases.size(41_300_000_000), "41 ГБ")
        XCTAssertEqual(Phrases.size(1_240_000_000), "1,2 ГБ")
        XCTAssertEqual(Phrases.size(2_000_000_000), "2 ГБ")
        XCTAssertEqual(Phrases.size(33_000), "33 КБ")
        XCTAssertEqual(Phrases.size(12), "1 КБ")
        XCTAssertEqual(Phrases.progress(31_000_000, of: 48_000_000), "31 из 48 МБ")
        XCTAssertEqual(Phrases.progress(999, of: 33_000), "0 из 33 КБ")
        XCTAssertEqual(Phrases.progress(99_000, of: 33_000), "33 из 33 КБ")
    }

    func testLastPlayed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func phrase(_ days: Double, _ seconds: Double) -> String {
            Phrases.lastPlayed(PlayRecord(lastPlayed: now.addingTimeInterval(-days * 86400), seconds: seconds), now: now, calendar: calendar)
        }
        XCTAssertEqual(phrase(0, 20), "Играли сегодня")
        XCTAssertEqual(phrase(1, 25 * 60), "Играли вчера, всего 25 мин")
        XCTAssertEqual(phrase(3, 0), "Играли 3 дня назад")
        XCTAssertEqual(phrase(21, 7300), "Играли 21 день назад, всего 2 ч")
        XCTAssertEqual(phrase(12, 0), "Играли 12 дней назад")
        XCTAssertEqual(phrase(200, 0), "Давно не играли")
        XCTAssertEqual(Phrases.lastPlayed(nil), "Ещё не запускали")
    }
}
