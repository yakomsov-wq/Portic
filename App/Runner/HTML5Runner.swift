import PorticCore
import UIKit
import WebKit

/// Запускает HTML5-игру в WKWebView.
///
/// - Адрес игры portic://<id>/: у каждой игры свой origin и своё хранилище.
/// - Сеть закрыта тремя слоями: правила блокировки, CSP в ответах, запрет переходов.
/// - localStorage постоянно копируется в файл через SaveStore и восстанавливается из него при запуске.
@MainActor
final class HTML5Runner: NSObject, GameRunner {
    var onEvent: ((GameRunnerEvent) -> Void)?
    var view: UIView { container }
    private(set) var webView: WKWebView?

    private let session: GameSession
    private let files: GameFiles
    private let container = UIView()
    private let world = WKContentWorld.world(name: "portic")
    private var isPaused = false
    private var crashes = 0

    init(session: GameSession) {
        self.session = session
        files = GameFiles(id: session.game.id, root: session.contentURL, allowsInternet: session.game.needsInternet)
        super.init()
        container.backgroundColor = .black
    }

    // MARK: GameRunner

    func start() async {
        do {
            let webView = try await makeWebView()
            self.webView?.removeFromSuperview()
            self.webView = webView
            webView.frame = container.bounds
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(webView)
            webView.load(URLRequest(url: files.url(for: "index.html")))
        } catch {
            // Без правил блокировки игру без интернета не запускаем: лучше отказ, чем тихая утечка.
            onEvent?(.failed("Не получилось подготовить игру."))
        }
    }

    func pause() {
        guard !isPaused, let webView else { return }
        isPaused = true
        webView.evaluateJavaScript("window.__porticPause && __porticPause(true)", completionHandler: nil)
        webView.setAllMediaPlaybackSuspended(true)
        Task { await flushSaves() }
    }

    func resume() {
        guard isPaused, let webView else { return }
        isPaused = false
        webView.setAllMediaPlaybackSuspended(false)
        webView.evaluateJavaScript("window.__porticPause && __porticPause(false)", completionHandler: nil)
        webView.becomeFirstResponder()
    }

    func stop() async {
        webView?.evaluateJavaScript("window.__porticPause && __porticPause(true)", completionHandler: nil)
        // Зависшая игра не должна мешать выйти: ждём сохранения не дольше двух секунд.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var waiting = true
            let finish = {
                guard waiting else { return }
                waiting = false
                done.resume()
            }
            Task { @MainActor in
                await flushSaves()
                finish()
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                finish()
            }
        }
        guard let webView else { return }
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.configuration.userContentController.removeAllUserScripts()
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()
        self.webView = nil
    }

    /// Стирает всё, что WebKit хранит для игры. Без этого удалённое сохранение вернулось бы из localStorage.
    static func eraseStorage(of id: String) async {
        let store = FileHash.uuid(from: id)
        await WKWebsiteDataStore(forIdentifier: store).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        // Саму пустую папку WebKit отдаёт не сразу после закрытия игры. Если она останется, это не страшно.
        try? await WKWebsiteDataStore.remove(forIdentifier: store)
    }

    // MARK: Настройка

    private func makeWebView() async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: FileHash.uuid(from: session.game.id))
        configuration.setURLSchemeHandler(GameSchemeHandler(files: files), forURLScheme: GameFiles.scheme)
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.dataDetectorTypes = []
        configuration.suppressesIncrementalRendering = false
        configuration.preferences.isTextInteractionEnabled = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false

        let controller = configuration.userContentController
        if !session.game.needsInternet {
            controller.add(try await Self.offlineRules())
        }
        controller.addUserScript(WKUserScript(source: Self.pageScript(offline: !session.game.needsInternet),
                                              injectionTime: .atDocumentStart, forMainFrameOnly: false))
        controller.addUserScript(WKUserScript(source: Self.saveScript(saved: session.saves.load(session.game.id)),
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
        controller.add(SaveReceiver { [saves = session.saves, id = session.game.id] save in
            _ = try? saves.store(save, for: id)
        }, contentWorld: world, name: "saves")

        let webView = GameWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        webView.accessibilityIdentifier = "game"
        let scroll = webView.scrollView
        scroll.backgroundColor = .black
        scroll.isScrollEnabled = false
        scroll.bounces = false
        scroll.bouncesZoom = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.delegate = self
        scroll.pinchGestureRecognizer?.isEnabled = false
        #if DEBUG
        webView.isInspectable = true
        #endif
        return webView
    }

    private static func offlineRules() async throws -> WKContentRuleList {
        let store = WKContentRuleListStore.default()!
        let name = "portic-offline-1"
        if let ready = try? await store.contentRuleList(forIdentifier: name) { return ready }
        let schemes = ["https?", "wss?", "ftp"]
        let rules = schemes.map { #"{"trigger":{"url-filter":"^\#($0)://"},"action":{"type":"block"}}"# }.joined(separator: ",")
        guard let list = try await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: "[\(rules)]") else {
            throw URLError(.cannotOpenFile)
        }
        return list
    }

    // MARK: Сохранения

    /// Просит страницу отдать последнее состояние и пишет его в файл.
    private func flushSaves() async {
        guard let webView,
              let text = try? await webView.callAsyncJavaScript("return window.__porticFlush ? __porticFlush() : null", contentWorld: world) as? String,
              let save = SaveReceiver.decode(text) else { return }
        _ = try? session.saves.store(save, for: session.game.id)
    }

    /// Живёт в отдельном JS-мире: игра его не видит и не может подделать чужое сохранение.
    static func saveScript(saved: GameSave?) -> String {
        let seed: String
        if let saved, let data = try? JSONEncoder().encode(saved) { seed = String(decoding: data, as: UTF8.self) } else { seed = "null" }
        return """
        (() => {
          if (location.protocol !== 'portic:') return;
          const KEY = '__portic_revision__', store = window.localStorage, seed = \(seed);
          let revision = Number(store.getItem(KEY)) || 0;

          // Файл новее: WebKit потерял данные или игру поставили заново. Возвращаем всё из файла.
          if (seed && seed.revision > revision) {
            store.clear();
            const items = JSON.parse(seed.items);
            for (const key of Object.keys(items)) store.setItem(key, items[key]);
            revision = seed.revision;
            store.setItem(KEY, String(revision));
          }

          const snapshot = () => {
            const keys = [];
            for (let i = 0; i < store.length; i++) if (store.key(i) !== KEY) keys.push(store.key(i));
            const items = {};
            for (const key of keys.sort()) items[key] = store.getItem(key);
            return JSON.stringify(items);
          };

          let last = snapshot();
          const pack = () => JSON.stringify({ revision, items: last });
          const changed = force => {
            const now = snapshot();
            if (now === last && !force) return false;
            last = now;
            revision += 1;
            try { store.setItem(KEY, String(revision)); } catch (e) {}
            return true;
          };
          const sync = force => { if (changed(force)) window.webkit.messageHandlers.saves.postMessage(pack()); };

          // Данные есть, а файла нет или он старее: приложение закрыли раньше, чем он записался.
          if (last !== '{}' && (!seed || seed.revision < revision)) sync(true);

          setInterval(sync, 1000);
          addEventListener('pagehide', () => sync());
          document.addEventListener('visibilitychange', () => sync());
          window.__porticFlush = () => { changed(); return revision > 0 ? pack() : null; };
        })();
        """
    }

    /// Виден игре: пауза, запрет зума, выключенный WebRTC.
    static func pageScript(offline: Bool) -> String {
        """
        (() => {
          const offline = \(offline);
          if (offline) for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel', 'WebTransport']) {
            try { delete window[name]; } catch (e) {}
            try { Object.defineProperty(window, name, { value: undefined }); } catch (e) {}
          }

          // Пауза: новые кадры ждут, пока игра снова не на экране.
          const request = window.requestAnimationFrame.bind(window), cancel = window.cancelAnimationFrame.bind(window);
          let paused = false, waiting = new Map(), counter = 0;
          window.requestAnimationFrame = callback => {
            if (!paused) return request(callback);
            const id = -(++counter);
            waiting.set(id, callback);
            return id;
          };
          window.cancelAnimationFrame = id => { id < 0 ? waiting.delete(id) : cancel(id); };
          Object.defineProperty(window, '__porticPause', { value: value => {
            if (paused === value) return;
            paused = value;
            window.dispatchEvent(new Event(value ? 'blur' : 'focus'));
            if (!value) { const queue = waiting; waiting = new Map(); for (const callback of queue.values()) request(callback); }
          } });

          const stop = event => event.preventDefault();
          for (const type of ['gesturestart', 'gesturechange', 'dblclick', 'contextmenu'])
            document.addEventListener(type, stop, { passive: false });
          document.addEventListener('touchmove', event => { if (event.touches.length > 1 && event.scale !== undefined && event.scale !== 1) event.preventDefault(); }, { passive: false });

          if (window !== window.top) return;
          const ready = () => {
            const content = 'width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover';
            let meta = document.querySelector('meta[name=viewport]');
            if (!meta) { meta = document.createElement('meta'); meta.name = 'viewport'; document.head.appendChild(meta); meta.content = content; }
            else if (!/user-scalable\\s*=\\s*(no|0)/.test(meta.content)) meta.content += ', maximum-scale=1, user-scalable=no';
            const style = document.createElement('style');
            style.textContent = 'html{-webkit-touch-callout:none;-webkit-user-select:none;user-select:none;-webkit-tap-highlight-color:transparent;overscroll-behavior:none}input,textarea,[contenteditable]{-webkit-user-select:text;user-select:text}';
            document.head.prepend(style);
          };
          document.readyState === 'loading' ? document.addEventListener('DOMContentLoaded', ready) : ready();
        })();
        """
    }
}

// MARK: - Переходы и сбои

extension HTML5Runner: WKNavigationDelegate, UIScrollViewDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        switch url.scheme {
        case GameFiles.scheme: return url.host == session.game.id ? .allow : .cancel
        case "about", "blob", "data": return .allow
        case "https" where session.game.needsInternet: return action.targetFrame?.isMainFrame == false ? .allow : .cancel
        default: return .cancel
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.becomeFirstResponder()
        onEvent?(.ready)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { report(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { report(error) }

    private func report(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        onEvent?(.failed("Игра не открылась."))
    }

    /// Процесс WebKit упал, чаще всего из-за памяти. Один раз поднимаем сами, дальше честно говорим.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        crashes += 1
        if crashes > 1 {
            onEvent?(.failed("Игра остановилась: не хватило памяти."))
        } else {
            Task { await start() }
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { nil }

    /// Клавиатура и фокус могут сдвинуть страницу даже при выключенной прокрутке.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.contentOffset != .zero { scrollView.contentOffset = .zero }
    }
}

// MARK: - alert, confirm, prompt

extension HTML5Runner: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, cancel: nil, field: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, cancel: "Отмена", field: nil) != nil
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        await ask(prompt, cancel: "Отмена", field: defaultText ?? "")
    }

    private func ask(_ message: String, cancel: String?, field: String?) async -> String? {
        guard var presenter = container.window?.rootViewController else { return nil }
        while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
        return await withCheckedContinuation { done in
            let alert = UIAlertController(title: session.game.title, message: message, preferredStyle: .alert)
            if let field { alert.addTextField { $0.text = field } }
            if let cancel { alert.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in done.resume(returning: nil) }) }
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { [weak alert] _ in done.resume(returning: alert?.textFields?.first?.text ?? "") })
            presenter.present(alert, animated: true)
        }
    }
}

/// Без панели над клавиатурой и системного меню: игре они только мешают.
private final class GameWebView: WKWebView {
    override var inputAccessoryView: UIView? { nil }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
}

/// Приём сохранений со страницы. Отдельный объект, чтобы WebKit не удерживал сам движок.
final class SaveReceiver: NSObject, WKScriptMessageHandler {
    private let receive: @MainActor (GameSave) -> Void
    init(receive: @escaping @MainActor (GameSave) -> Void) { self.receive = receive }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String, let save = Self.decode(text) else { return }
        receive(save)
    }

    static func decode(_ text: String) -> GameSave? {
        guard text.utf8.count <= SaveStore.maxSize * 2 else { return nil }
        return try? JSONDecoder().decode(GameSave.self, from: Data(text.utf8))
    }
}
