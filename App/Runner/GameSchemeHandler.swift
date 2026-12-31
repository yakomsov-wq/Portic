import PorticCore
import WebKit

/// Отдаёт файлы игры в WebKit. Решения принимает GameFiles, здесь только чтение и отправка кусками.
@MainActor
final class GameSchemeHandler: NSObject, WKURLSchemeHandler {
    private let files: GameFiles
    /// WebKit бросает исключение, если ответить задаче после её отмены. Поэтому помним живые.
    private var active: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(files: GameFiles) { self.files = files }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let request = task.request, key = ObjectIdentifier(task)
        guard let url = request.url else { return task.didFailWithError(URLError(.badURL)) }
        let files = files, method = request.httpMethod ?? "GET", range = request.value(forHTTPHeaderField: "Range")

        active[key] = Task {
            let answer = await Task.detached(priority: .userInitiated) { files.respond(to: url, method: method, range: range) }.value
            guard active[key] != nil else { return }
            guard let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers) else {
                active[key] = nil
                return task.didFailWithError(URLError(.badServerResponse))
            }
            task.didReceive(response)

            if let file = answer.file, !answer.range.isEmpty {
                let reader = ChunkReader(file: file, range: answer.range)
                do {
                    while let chunk = try await reader.next() {
                        guard active[key] != nil else { return }
                        task.didReceive(chunk)
                    }
                } catch {
                    guard active.removeValue(forKey: key) != nil else { return }
                    return task.didFailWithError(error)
                }
            }
            guard active.removeValue(forKey: key) != nil else { return }
            task.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        active.removeValue(forKey: ObjectIdentifier(task))?.cancel()
    }
}

/// Читает файл кусками вне главного потока: большие файлы не занимают память целиком.
private actor ChunkReader {
    private let file: URL
    private var left: Int64
    private let start: Int64
    private var handle: FileHandle?

    init(file: URL, range: Range<Int64>) {
        self.file = file
        start = range.lowerBound
        left = Int64(range.count)
    }

    func next() throws -> Data? {
        guard left > 0 else { return nil }
        if handle == nil {
            handle = try FileHandle(forReadingFrom: file)
            try handle?.seek(toOffset: UInt64(start))
        }
        guard let data = try handle?.read(upToCount: Int(min(left, 1 << 20))), !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        left -= Int64(data.count)
        return data
    }
}
