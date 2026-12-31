import XCTest
import ZIPFoundation
@testable import PorticCore

final class FileHashTests: TemporaryFolderTestCase {
    func testKnownVectors() throws {
        let file = folder.appendingPathComponent("a")
        try Data("abc".utf8).write(to: file)
        XCTAssertEqual(try FileHash.sha256(of: file), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        try Data().write(to: file)
        XCTAssertEqual(try FileHash.sha256(of: file), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testLargeFileIsHashedInChunks() throws {
        let file = folder.appendingPathComponent("big")
        try Data(repeating: 0x61, count: 3_000_000).write(to: file)
        XCTAssertEqual(try FileHash.sha256(of: file), FileHash.sha256(of: String(repeating: "a", count: 3_000_000)))
    }

    func testStableUUID() {
        XCTAssertEqual(FileHash.uuid(from: "2048"), FileHash.uuid(from: "2048"))
        XCTAssertNotEqual(FileHash.uuid(from: "2048"), FileHash.uuid(from: "breaklock"))
    }
}

final class SafeUnzipTests: TemporaryFolderTestCase {
    private var out: URL { folder.appendingPathComponent("out/game", isDirectory: true) }

    func testUnpacksNestedFiles() throws {
        try SafeUnzip.unzip(makeZip([.folder("js/"), .file("index.html", "привет"), .file("js/lib/a.js", "1"), .file("пустой.txt", "")]), to: out)
        XCTAssertEqual(text(out.appendingPathComponent("index.html")), "привет")
        XCTAssertEqual(text(out.appendingPathComponent("js/lib/a.js")), "1")
        XCTAssertEqual(text(out.appendingPathComponent("пустой.txt")), "")
    }

    func testRefusesToLeaveTheFolder() throws {
        for path in ["../evil.txt", "a/../../evil.txt", "/etc/evil.txt", "..\\evil.txt", "C:\\evil.txt", "a/b/../../../evil.txt"] {
            let zip = try makeZip([.file("index.html", "ok"), .file(path, "зло")])
            XCTAssertThrowsError(try SafeUnzip.unzip(zip, to: out), path) { XCTAssertEqual($0 as? SafeUnzip.Failure, .unsafePath(path)) }
            XCTAssertEqual(list(out), [], "ничего не должно записаться: \(path)")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("evil.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("out/evil.txt").path))
    }

    func testRefusesSymlinks() throws {
        let zip = try makeZip([.symlink("link", "/etc"), .file("link/passwd", "x")])
        XCTAssertThrowsError(try SafeUnzip.unzip(zip, to: out)) { XCTAssertEqual($0 as? SafeUnzip.Failure, .symlink("link")) }
    }

    func testRefusesDuplicates() throws {
        let zip = try makeZip([.file("index.html", "1"), .file("INDEX.html", "2")])
        XCTAssertThrowsError(try SafeUnzip.unzip(zip, to: out)) { XCTAssertEqual($0 as? SafeUnzip.Failure, .duplicate("INDEX.html")) }
    }

    func testRefusesHugeArchives() throws {
        let zip = try makeZip([.file("a", String(repeating: "0", count: 5000)), .file("b", String(repeating: "0", count: 5000))])
        XCTAssertThrowsError(try SafeUnzip.unzip(zip, to: out, limits: .init(totalSize: 9000))) { XCTAssertEqual($0 as? SafeUnzip.Failure, .tooLarge) }
        XCTAssertThrowsError(try SafeUnzip.unzip(zip, to: out, limits: .init(entryCount: 1))) { XCTAssertEqual($0 as? SafeUnzip.Failure, .tooLarge) }
    }

    func testRefusesGarbageAndEmpty() throws {
        let garbage = folder.appendingPathComponent("garbage.zip")
        try Data("это не архив".utf8).write(to: garbage)
        XCTAssertThrowsError(try SafeUnzip.unzip(garbage, to: out)) { XCTAssertEqual($0 as? SafeUnzip.Failure, .unreadable) }
        XCTAssertThrowsError(try SafeUnzip.unzip(makeZip([]), to: out)) { XCTAssertEqual($0 as? SafeUnzip.Failure, .unreadable) }
    }
}

final class GameLibraryTests: TemporaryFolderTestCase {
    private var root: URL { folder.appendingPathComponent("library", isDirectory: true) }

    private func zip(_ body: String) throws -> URL { try makeZip([.file("index.html", body), .file("js/a.js", "1")]) }
    private func body(_ library: GameLibrary) -> String? { text(library.contentURL(for: "demo").appendingPathComponent("index.html")) }

    func testInstallListRemove() throws {
        let library = try GameLibrary(root: root), archive = try zip("v1")
        let installed = try library.install(makeGame(archive: archive), from: archive)
        XCTAssertEqual(installed.diskSize, 3)
        XCTAssertEqual(library.installed().map(\.id), ["demo"])
        XCTAssertEqual(body(library), "v1")
        XCTAssertEqual(try GameLibrary(root: root).installed().first?.game, installed.game, "игра видна после перезапуска")
        try library.remove("demo")
        XCTAssertEqual(library.installed(), [])
        XCTAssertEqual(list(root.appendingPathComponent("Staging")), [])
    }

    func testUpdateReplacesFilesCompletely() throws {
        let library = try GameLibrary(root: root), old = try zip("v1")
        try library.install(makeGame(archive: old), from: old)
        let new = try makeZip([.file("index.html", "v2")])
        try library.install(makeGame(version: "2.0.0", archive: new), from: new)
        XCTAssertEqual(body(library), "v2")
        XCTAssertEqual(library.installed().first?.game.version, "2.0.0")
        XCTAssertEqual(list(library.contentURL(for: "demo")), ["index.html"], "файлы старой версии не остаются")
        XCTAssertEqual(list(root.appendingPathComponent("Previous")), [])
    }

    func testFailedUpdateKeepsOldVersion() throws {
        let library = try GameLibrary(root: root), old = try zip("v1")
        try library.install(makeGame(archive: old), from: old)

        let good = try zip("v2")
        XCTAssertThrowsError(try library.install(makeGame(version: "2.0.0"), from: good)) {
            XCTAssertEqual($0 as? GameLibrary.Failure, .checksumMismatch)
        }
        for bad in [try makeZip([.file("readme.txt", "нет входа")]), try makeZip([.file("index.html", "x"), .file("../../evil", "x")])] {
            XCTAssertThrowsError(try library.install(makeGame(version: "2.0.0", archive: bad), from: bad))
        }
        XCTAssertThrowsError(try library.install(makeGame(version: "2.0.0", engine: .godot, archive: good), from: good)) {
            XCTAssertEqual($0 as? GameLibrary.Failure, .unsupportedEngine)
        }
        XCTAssertEqual(body(library), "v1")
        XCTAssertEqual(library.installed().first?.game.version, "1.0.0")
        XCTAssertEqual(list(root.appendingPathComponent("Staging")), [], "за собой прибрано")
    }

    func testInterruptedSwapIsRolledBackOnNextLaunch() throws {
        let archive = try zip("v1")
        try GameLibrary(root: root).install(makeGame(archive: archive), from: archive)
        // Приложение упало сразу после того, как убрало старую версию с места.
        try FileManager.default.moveItem(at: root.appendingPathComponent("Games/demo"), to: root.appendingPathComponent("Previous/demo"))
        let library = try GameLibrary(root: root)
        XCTAssertEqual(library.installed().map(\.id), ["demo"])
        XCTAssertEqual(body(library), "v1")
    }

    func testLeftoverStagingIsCleaned() throws {
        _ = try GameLibrary(root: root)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Staging/half/content"), withIntermediateDirectories: true)
        _ = try GameLibrary(root: root)
        XCTAssertEqual(list(root.appendingPathComponent("Staging")), [])
    }
}
