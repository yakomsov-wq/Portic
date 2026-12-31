import Observation
import PorticCore
import SwiftUI
import WebKit

/// Состояние приложения: каталог, установленные игры, история и загрузки.
@MainActor @Observable
final class AppModel {
    static let defaultCatalogURL = URL(string: "https://raw.githubusercontent.com/\(Bundle.main.repository)/main/catalog.json")!
    static let catalogKey = "catalogURL"

    enum CatalogState: Equatable { case loading, ready, failed(String) }

    private(set) var catalog: [Game] = []
    private(set) var catalogState: CatalogState = .loading
    private(set) var installed: [InstalledGame] = []
    private(set) var history = PlayHistory()
    private(set) var freeSpace: Int64 = 0
    var playing: InstalledGame?
    var alert: String?

    let library: GameLibrary
    let saves: SaveStore
    let covers = CoverStore()
    let downloads: DownloadManager

    private let historyURL = Storage.root.appendingPathComponent("history.json")
    private let catalogCopyURL = Storage.root.appendingPathComponent("catalog-copy.json")

    private struct CatalogCopy: Codable { var source: URL, data: Data }

    init() {
        Storage.prepare()
        do {
            library = try GameLibrary(root: Storage.library)
            saves = try SaveStore(folder: Storage.saves)
        } catch {
            fatalError("Нет доступа к папке приложения: \(error)")
        }
        downloads = DownloadManager(library: library)
        history = Storage.read(PlayHistory.self, from: historyURL) ?? PlayHistory()
        // Прошлый каталог показываем сразу, чтобы без интернета экран не был пустым.
        if let copy = Storage.read(CatalogCopy.self, from: catalogCopyURL), copy.source == catalogURL,
           let old = try? Catalog.parse(copy.data, baseURL: copy.source) {
            catalog = old.games
            catalogState = .ready
        }
        refreshInstalled()
        downloads.onInstalled = { [weak self] game in
            self?.refreshInstalled()
            await self?.covers.keep(game)
        }
    }

    // MARK: Каталог

    var catalogURL: URL {
        UserDefaults.standard.string(forKey: Self.catalogKey).flatMap(URL.init(string:)) ?? Self.defaultCatalogURL
    }

    func reloadCatalog() async {
        if catalog.isEmpty { catalogState = .loading }
        do {
            try await loadCatalog(from: catalogURL)
        } catch is CancellationError {
        } catch {
            if catalog.isEmpty { catalogState = .failed(Self.explain(error)) }
        }
    }

    /// Меняет адрес, только если по нему действительно лежит каталог.
    func useCatalog(at url: URL) async throws {
        guard url.isAllowedForDownload else { throw URLError(.badURL) }
        try await loadCatalog(from: url)
        if url == Self.defaultCatalogURL {
            UserDefaults.standard.removeObject(forKey: Self.catalogKey)
        } else {
            UserDefaults.standard.set(url.absoluteString, forKey: Self.catalogKey)
        }
    }

    private func loadCatalog(from url: URL) async throws {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let fresh = try Catalog.parse(data, baseURL: url)
        for problem in fresh.problems { print("Каталог, запись пропущена:", problem) }
        catalog = fresh.games
        catalogState = .ready
        Storage.write(CatalogCopy(source: url, data: data), to: catalogCopyURL)
    }

    static func explain(_ error: Error) -> String {
        guard let error = error as? URLError else { return error.localizedDescription }
        return switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: "Нет интернета."
        case .timedOut: "Сервер не отвечает."
        case .badServerResponse: "Сервер ответил ошибкой."
        case .badURL, .unsupportedURL: "Адрес должен начинаться с https://"
        case .cannotFindHost, .cannotConnectToHost: "Сервер не найден."
        default: "Не получилось загрузить."
        }
    }

    // MARK: Игры

    func installed(_ id: String) -> InstalledGame? { installed.first { $0.id == id } }

    /// Описание игры: свежее из каталога, а если её там уже нет, то сохранённое при установке.
    func game(_ id: String) -> Game? { catalog.first { $0.id == id } ?? installed(id)?.game ?? downloads.item(id)?.game }

    func hasUpdate(_ id: String) -> Bool {
        guard let mine = installed(id)?.game, let fresh = catalog.first(where: { $0.id == id }),
              let old = AppVersion(mine.version), let new = AppVersion(fresh.version) else { return false }
        return old < new
    }

    var lastGame: InstalledGame? { history.latest(among: installed) }

    /// Недавние сначала.
    var recent: [InstalledGame] {
        installed.sorted { (history[$0.id]?.lastPlayed ?? $0.installedAt) > (history[$1.id]?.lastPlayed ?? $1.installedAt) }
    }

    func refreshInstalled() {
        installed = library.installed()
        freeSpace = Storage.freeSpace
    }

    func refreshFreeSpace() { freeSpace = Storage.freeSpace }

    func play(_ id: String) {
        guard let game = installed(id) else { return }
        guard GameRunnerFactory.canRun(game.game.engine) else {
            alert = GameLibrary.Failure.unsupportedEngine.localizedDescription
            return
        }
        history.started(id)
        Storage.write(history, to: historyURL)
        playing = game
    }

    func finishedPlaying(_ id: String, seconds: Double) {
        history.add(seconds: seconds, to: id)
        Storage.write(history, to: historyURL)
        playing = nil
    }

    func remove(_ id: String, withSaves: Bool) async {
        downloads.cancel(id)
        do { try library.remove(id) } catch {
            alert = "Не получилось удалить игру."
            return
        }
        covers.forget(id)
        if withSaves {
            saves.remove(id)
            history.forget(id)
            Storage.write(history, to: historyURL)
            try? await WKWebsiteDataStore.remove(forIdentifier: FileHash.uuid(from: id))
        }
        refreshInstalled()
    }

    // MARK: Кэш

    func cacheSize() -> Int64 { GameLibrary.size(of: Storage.cache) }

    func clearCache() {
        covers.clearCache()
        URLCache.shared.removeAllCachedResponses()
    }

    #if DEBUG
    /// Чистый старт для UI-тестов. В релизную сборку не попадает.
    static func resetIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("--reset") else { return }
        try? FileManager.default.removeItem(at: Storage.root)
        try? FileManager.default.removeItem(at: Storage.cache)
    }
    #endif
}

extension Bundle {
    /// Репозиторий вида «владелец/Portic». Подставляется при сборке.
    var repository: String { object(forInfoDictionaryKey: "PorticRepository") as? String ?? "" }
    var versionText: String {
        "\(object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))"
    }
}
