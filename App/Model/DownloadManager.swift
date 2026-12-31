import Foundation
import Observation
import PorticCore
import UIKit

/// Скачивание с паузой и продолжением, потом проверка и установка.
/// Незаконченные загрузки переживают перезапуск приложения и ждут на паузе.
@MainActor @Observable
final class DownloadManager {
    enum Phase: Equatable {
        case downloading, paused, installing, failed(String)
    }

    @MainActor @Observable
    final class Item: Identifiable {
        let game: Game
        fileprivate(set) var phase: Phase = .downloading
        fileprivate(set) var received: Int64 = 0
        @ObservationIgnored fileprivate var task: URLSessionDownloadTask?
        @ObservationIgnored fileprivate var resumeData: Data?
        /// Пока URLSession собирает данные для продолжения, запускать загрузку заново рано.
        @ObservationIgnored fileprivate var pausing: Task<Void, Never>?

        nonisolated var id: String { game.id }
        var fraction: Double { min(1, Double(received) / Double(max(game.size, 1))) }

        fileprivate init(game: Game) { self.game = game }

        var status: String {
            switch phase {
            case .downloading: Phrases.progress(received, of: game.size)
            case .paused: "Пауза, \(Phrases.progress(received, of: game.size))"
            case .installing: "Проверяем и ставим"
            case .failed(let reason): reason
            }
        }
    }

    private(set) var items: [Item] = []
    @ObservationIgnored var onInstalled: ((Game) async -> Void)?

    @ObservationIgnored private let library: GameLibrary
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let bridge = SessionBridge()
    @ObservationIgnored private let session: URLSession

    /// То, что лежит на диске между запусками.
    private struct Saved: Codable { var game: Game, received: Int64, resumeData: Data? }

    init(library: GameLibrary, folder: URL = Storage.downloads, configuration: URLSessionConfiguration = .default) {
        self.library = library
        self.folder = folder
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 60
        session = URLSession(configuration: configuration, delegate: bridge, delegateQueue: nil)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        bridge.inbox = folder
        bridge.owner = self
        restore()
    }

    func item(_ id: String) -> Item? { items.first { $0.id == id } }

    // MARK: Действия

    func start(_ game: Game) {
        if let old = item(game.id) {
            // Повтор после ошибки. Если в каталоге уже другая версия, старый кусок не годится.
            if old.game == game { return resume(game.id) }
            cancel(game.id)
        }
        let item = Item(game: game)
        items.append(item)
        // Нужно место и под архив, и под распакованную игру.
        guard Storage.freeSpace > game.size * 3 + 50_000_000 else {
            item.phase = .failed("Мало места на устройстве")
            return
        }
        begin(item)
    }

    func pause(_ id: String) {
        guard let item = item(id), item.phase == .downloading, let task = item.task else { return }
        item.phase = .paused
        item.task = nil
        item.pausing = Task {
            item.resumeData = await task.cancelByProducingResumeData()
            if item.resumeData == nil { item.received = 0 }
            item.pausing = nil
            save(item)
        }
    }

    func resume(_ id: String) {
        guard let item = item(id), item.task == nil, item.phase != .installing else { return }
        if let pausing = item.pausing {
            Task {
                await pausing.value
                resume(id)
            }
        } else {
            begin(item)
        }
    }

    func cancel(_ id: String) {
        guard let item = item(id) else { return }
        item.task?.cancel()
        item.task = nil
        items.removeAll { $0 === item }
        try? FileManager.default.removeItem(at: savedURL(id))
    }

    private func begin(_ item: Item) {
        let task: URLSessionDownloadTask
        if let data = item.resumeData {
            task = session.downloadTask(withResumeData: data)
        } else {
            item.received = 0
            task = session.downloadTask(with: item.game.archiveURL)
        }
        item.resumeData = nil
        task.taskDescription = item.id
        item.task = task
        item.phase = .downloading
        save(item)
        task.resume()
    }

    // MARK: События от URLSession

    fileprivate func progress(_ task: URLSessionTask, received: Int64) {
        guard let item = item(for: task) else { return }
        item.received = received
        // Сервер отдаёт заметно больше обещанного: дальше качать нет смысла.
        if received > item.game.size + 1_000_000 {
            item.task = nil
            task.cancel()
            fail(item, "Размер файла не совпал с каталогом")
        }
    }

    fileprivate func finished(_ task: URLSessionTask, file: URL?, status: Int) {
        guard let item = item(for: task) else {
            if let file { try? FileManager.default.removeItem(at: file) }
            return
        }
        item.task = nil
        guard let file, status == 200 || status == 206 else {
            if let file { try? FileManager.default.removeItem(at: file) }
            return fail(item, status == 404 ? "Файл игры не найден на сервере" : "Сервер ответил ошибкой \(status)")
        }
        install(item, from: file)
    }

    fileprivate func failed(_ task: URLSessionTask, error: Error) {
        guard let item = item(for: task) else { return }
        item.task = nil
        item.resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        fail(item, AppModel.explain(error))
    }

    private func install(_ item: Item, from file: URL) {
        item.phase = .installing
        let library = library, game = item.game
        let background = UIApplication.shared.beginBackgroundTask()
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try library.install(game, from: file) }
            }.value
            try? FileManager.default.removeItem(at: file)
            switch result {
            case .success:
                try? FileManager.default.removeItem(at: savedURL(game.id))
                await onInstalled?(game)
                items.removeAll { $0 === item }
            case .failure(let error):
                item.received = 0
                fail(item, error.localizedDescription)
            }
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    private func fail(_ item: Item, _ reason: String) {
        item.phase = .failed(reason)
        save(item)
    }

    private func item(for task: URLSessionTask) -> Item? { items.first { $0.task === task } }

    // MARK: Между запусками

    private func savedURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).download") }

    private func save(_ item: Item) {
        guard items.contains(where: { $0 === item }) else { return }
        Storage.write(Saved(game: item.game, received: item.received, resumeData: item.resumeData), to: savedURL(item.id))
    }

    /// Приложение сворачивают: превращаем активные загрузки в паузы, чтобы система не оборвала их без следа.
    func suspendAll() async {
        for item in items where item.phase == .downloading {
            pause(item.id)
            suspended.insert(item.id)
        }
        for item in items { await item.pausing?.value }
    }

    @ObservationIgnored private var suspended: Set<String> = []

    /// Продолжаем только то, что остановили сами. Паузу пользователя не трогаем.
    func resumeSuspended() {
        for id in suspended { resume(id) }
        suspended = []
    }

    private func restore() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            guard file.pathExtension == "download", let saved = Storage.read(Saved.self, from: file) else {
                try? FileManager.default.removeItem(at: file)
                continue
            }
            let item = Item(game: saved.game)
            item.phase = .paused
            item.resumeData = saved.resumeData
            item.received = saved.resumeData == nil ? 0 : saved.received
            items.append(item)
        }
        items.sort { $0.game.title < $1.game.title }
    }
}

/// URLSession зовёт делегата в своей очереди и удаляет временный файл сразу после вызова,
/// поэтому файл переносим здесь, а остальное передаём на главный поток.
private final class SessionBridge: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var inbox: URL!
    @MainActor weak var owner: DownloadManager?

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        Task { @MainActor in owner?.progress(downloadTask, received: totalBytesWritten) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didResumeAtOffset fileOffset: Int64, expectedTotalBytes: Int64) {
        Task { @MainActor in owner?.progress(downloadTask, received: fileOffset) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let place = inbox.appendingPathComponent(UUID().uuidString + ".zip")
        let moved = (try? FileManager.default.moveItem(at: location, to: place)) != nil
        Task { @MainActor in owner?.finished(downloadTask, file: moved ? place : nil, status: status) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        Task { @MainActor in owner?.failed(task, error: error) }
    }
}
