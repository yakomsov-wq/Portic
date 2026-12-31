@testable import PorticCore
import WebKit
import XCTest
@testable import Portic

final class RunnerTests: AppTestCase {
    private var window: UIWindow!
    private var saves: SaveStore!
    private var opened: [HTML5Runner] = []
    private var ids: Set<String> = []

    override func setUp() async throws {
        try await super.setUp()
        saves = try SaveStore(folder: folder.appendingPathComponent("Saves"))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
    }

    override func tearDown() async throws {
        for runner in opened { await runner.stop() }
        window.isHidden = true
        for id in ids { try? await WKWebsiteDataStore.remove(forIdentifier: FileHash.uuid(from: id)) }
        try await super.tearDown()
    }

    /// Минимальный модуль WebAssembly: заголовок и номер версии.
    private static let wasm = Data([0, 0x61, 0x73, 0x6d, 1, 0, 0, 0])

    private func open(id: String, internet: Bool = false, html: String = "<!doctype html><title>t</title><body>игра") async throws -> (HTML5Runner, WKWebView) {
        let content = folder.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
        try Data(html.utf8).write(to: content.appendingPathComponent("index.html"))
        try Self.wasm.write(to: content.appendingPathComponent("module.wasm"))
        try Data("{\"ok\":1}".utf8).write(to: content.appendingPathComponent("data.json"))
        let game = Game(id: id, title: id, summary: "", author: "", license: "MIT", sourceURL: URL(string: "https://example.com")!,
                        engine: .html5, version: "1.0.0", size: 1, sha256: String(repeating: "0", count: 64),
                        archiveURL: URL(string: "https://example.com/a.zip")!, coverURL: URL(string: "https://example.com/a.jpg")!,
                        controls: "", orientation: .any, needsInternet: internet)
        let installed = InstalledGame(game: game, installedAt: .now, diskSize: 1)
        let runner = HTML5Runner(session: GameSession(installed: installed, contentURL: content, saves: saves))
        ids.insert(id)
        opened.append(runner)
        var ready = false, failure: String?
        runner.onEvent = { event in
            switch event {
            case .ready: ready = true
            case .failed(let reason): failure = reason
            }
        }
        runner.view.frame = window.bounds
        window.rootViewController?.view.addSubview(runner.view)
        await runner.start()
        try await wait("запуск игры", seconds: 40) { ready || failure != nil }
        XCTAssertNil(failure)
        return (runner, try XCTUnwrap(runner.webView))
    }

    private func js(_ web: WKWebView, _ code: String) async throws -> String {
        "\(try await web.callAsyncJavaScript(code, contentWorld: .page) ?? "nil")"
    }

    func testFilesAndWebAssembly() async throws {
        let (_, web) = try await open(id: "files")
        let origin = try await js(web, "return location.origin")
        XCTAssertEqual(origin, "portic://files")
        let json = try await js(web, "return (await (await fetch('data.json')).json()).ok")
        XCTAssertEqual(json, "1")
        let type = try await js(web, "return (await fetch('module.wasm')).headers.get('content-type')")
        XCTAssertEqual(type, "application/wasm")
        let wasm = try await js(web, "return String((await WebAssembly.instantiateStreaming(fetch('module.wasm'))).instance)")
        XCTAssertEqual(wasm, "[object WebAssembly.Instance]")
        let missing = try await js(web, "return (await fetch('../../etc/passwd')).status")
        XCTAssertEqual(missing, "404")
    }

    func testGamepadIsVisibleToGame() async throws {
        let (_, web) = try await open(id: "gamepad")
        let kind = try await js(web, "return typeof navigator.getGamepads")
        XCTAssertEqual(kind, "function")
    }

    func testOfflineGameCannotReachNetwork() async throws {
        let name = "offline\(UUID().uuidString.prefix(8))"
        let (_, web) = try await open(id: "offline")
        let result = try await js(web, """
        const url = 'http://localhost:8765/hit/\(name)', out = [];
        try { await fetch(url, { mode: 'no-cors' }); out.push('fetch') } catch (e) {}
        out.push(await new Promise(r => { const i = new Image(); i.onload = () => r('img'); i.onerror = () => r(''); i.src = url; }));
        try { navigator.sendBeacon(url) } catch (e) {}
        const f = document.createElement('iframe'); f.src = url; document.body.append(f);
        const s = document.createElement('script'); s.src = url; document.body.append(s);
        try { new WebSocket('ws://localhost:8765/hit/\(name)') } catch (e) {}
        out.push(typeof RTCPeerConnection === 'undefined' ? '' : 'rtc');
        await new Promise(r => setTimeout(r, 1500));
        return out.join('');
        """)
        XCTAssertEqual(result, "")
        _ = try? await web.evaluateJavaScript("location.href = 'http://localhost:8765/hit/\(name)'; 1")
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(web.url?.absoluteString, "portic://offline/index.html")
        let count = try await TestServer.count(name)
        XCTAssertEqual(count, 0, "до сервера не должно дойти ни одного запроса")
    }

    func testOnlineGameReachesNetwork() async throws {
        let name = "online\(UUID().uuidString.prefix(8))"
        let (_, web) = try await open(id: "online", internet: true)
        _ = try await js(web, "try { await fetch('http://localhost:8765/hit/\(name)', { mode: 'no-cors' }) } catch (e) {} return 1")
        let count = try await TestServer.count(name)
        XCTAssertEqual(count, 1, "запрет не должен мешать играм, которым интернет нужен")
    }

    func testSaveSurvivesLossOfBrowserStorage() async throws {
        let (first, web) = try await open(id: "level")
        _ = try await js(web, "localStorage.setItem('level', '7'); return 1")
        await first.stop()
        XCTAssertEqual(saves.load("level")?.items, #"{"level":"7"}"#)

        // WebKit потерял хранилище целиком: возвращаем всё из файла.
        opened = []
        await HTML5Runner.eraseStorage(of: "level")
        let (_, again) = try await open(id: "level", html: "<!doctype html><script>window.seen = localStorage.getItem('level')</script>")
        let level = try await js(again, "return window.seen")
        XCTAssertEqual(level, "7", "игра видит сохранение с первой строчки своего кода")
    }

    func testRemovedSavesDoNotComeBack() async throws {
        let (first, web) = try await open(id: "erased")
        _ = try await js(web, "localStorage.setItem('level', '7'); return 1")
        await first.stop()
        opened = []
        saves.remove("erased")
        await HTML5Runner.eraseStorage(of: "erased")
        let (_, again) = try await open(id: "erased")
        let level = try await js(again, "return String(localStorage.getItem('level'))")
        XCTAssertEqual(level, "null")
    }

    func testSaveIsWrittenWhilePlaying() async throws {
        let (_, web) = try await open(id: "live")
        _ = try await js(web, "localStorage.setItem('coins', '5'); return 1")
        try await wait("автосохранение", seconds: 5) { saves.load("live")?.items == #"{"coins":"5"}"# }
        _ = try await js(web, "localStorage.removeItem('coins'); return 1")
        try await wait("удаление ключа тоже сохраняется", seconds: 5) { saves.load("live")?.items == "{}" }
    }

    func testGamesDoNotSeeEachOther() async throws {
        let (_, one) = try await open(id: "one")
        _ = try await js(one, "localStorage.setItem('secret', '1'); return 1")
        let (_, two) = try await open(id: "two")
        let secret = try await js(two, "return String(localStorage.getItem('secret'))")
        XCTAssertEqual(secret, "null")
        let foreign = try await js(two, "try { return String((await fetch('portic://one/data.json')).status) } catch (e) { return 'blocked' }")
        XCTAssertTrue(["blocked", "404", "403"].contains(foreign), foreign)
    }

    func testPauseStopsFrames() async throws {
        let (runner, web) = try await open(id: "pause", html: """
        <!doctype html><body><script>window.frames_ = 0; window.log = [];
        addEventListener('blur', () => log.push('blur')); addEventListener('focus', () => log.push('focus'));
        const tick = () => { frames_++; requestAnimationFrame(tick) }; requestAnimationFrame(tick)</script>
        """)
        try await wait("первые кадры") { Int(try await js(web, "return frames_")) ?? 0 > 3 }
        runner.pause()
        let before = try await js(web, "return frames_")
        try await Task.sleep(for: .milliseconds(600))
        let after = try await js(web, "return frames_")
        XCTAssertLessThanOrEqual((Int(after) ?? 0) - (Int(before) ?? 0), 1)
        runner.resume()
        try await wait("игра ожила") { (Int(try await js(web, "return frames_")) ?? 0) > (Int(after) ?? 0) + 3 }
        let log = try await js(web, "return log.slice(-2).join()")
        XCTAssertEqual(log, "blur,focus")
    }

    func testPageDoesNotScrollOrZoom() async throws {
        let (_, web) = try await open(id: "scroll", html: "<!doctype html><head><meta name=viewport content='width=device-width'></head><body style='height:5000px'>")
        XCTAssertFalse(web.scrollView.isScrollEnabled)
        _ = try await js(web, "scrollTo(0, 900); return 1")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(web.scrollView.contentOffset, .zero)
        let viewport = try await js(web, "return document.querySelector('meta[name=viewport]').content")
        XCTAssertTrue(viewport.contains("user-scalable=no"))
        XCTAssertEqual(web.scrollView.zoomScale, 1)
    }

    func testStoppingHungGameDoesNotBlockExit() async throws {
        let (runner, web) = try await open(id: "hung")
        web.evaluateJavaScript("setTimeout(() => { while (true) {} }, 0)", completionHandler: nil)
        try await Task.sleep(for: .milliseconds(300))
        let started = Date.now
        await runner.stop()
        XCTAssertLessThan(Date.now.timeIntervalSince(started), 4)
    }
}
