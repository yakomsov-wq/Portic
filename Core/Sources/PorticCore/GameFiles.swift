import Foundation

/// Отдаёт файлы игры по адресам вида portic://<id>/путь. Логика отделена от WebKit, чтобы её проверять тестами.
public struct GameFiles: Sendable {
    public static let scheme = "portic"

    public let id: String
    public let root: URL
    public let allowsInternet: Bool

    public init(id: String, root: URL, allowsInternet: Bool) {
        self.id = id
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
        self.allowsInternet = allowsInternet
    }

    public struct Response: Equatable, Sendable {
        public var status: Int
        public var headers: [String: String]
        /// Какой кусок какого файла отправить. nil, если отправлять нечего.
        public var file: URL?
        public var range: Range<Int64>
    }

    public func url(for path: String) -> URL { URL(string: "\(Self.scheme)://\(id)/\(path)")! }

    public func respond(to url: URL, method: String = "GET", range header: String? = nil) -> Response {
        guard url.scheme == Self.scheme, url.host == id else { return failure(403) }
        guard ["GET", "HEAD"].contains(method.uppercased()) else { return failure(405) }
        guard let file = locate(url), let size = Self.fileSize(file) else { return failure(404) }

        var headers = baseHeaders
        headers["Content-Type"] = MimeType.of(file.pathExtension)
        headers["Accept-Ranges"] = "bytes"

        var status = 200, range: Range<Int64> = 0..<size
        if let header {
            switch Self.parseRange(header, size: size) {
            case .whole: break
            case .part(let part):
                status = 206
                range = part
                headers["Content-Range"] = "bytes \(part.lowerBound)-\(part.upperBound - 1)/\(size)"
            case .unsatisfiable:
                var response = failure(416)
                response.headers["Content-Range"] = "bytes */\(size)"
                return response
            }
        }
        headers["Content-Length"] = String(range.count)
        return Response(status: status, headers: headers, file: method.uppercased() == "HEAD" ? nil : file, range: range)
    }

    /// Файл внутри папки игры или nil. Обходы через .. и ссылки наружу не проходят.
    func locate(_ url: URL) -> URL? {
        guard let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath.removingPercentEncoding,
              !path.contains("\0"), !path.contains("\\") else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.contains("..") else { return nil }
        var file = parts.reduce(root) { $0.appendingPathComponent($1) }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder) else { return nil }
        if isFolder.boolValue { file.appendPathComponent("index.html") }
        let real = file.standardizedFileURL.resolvingSymlinksInPath()
        return real.path.hasPrefix(root.path + "/") ? real : nil
    }

    private static func fileSize(_ file: URL) -> Int64? {
        guard let info = try? FileManager.default.attributesOfItem(atPath: file.path),
              info[.type] as? FileAttributeType == .typeRegular else { return nil }
        return (info[.size] as? NSNumber)?.int64Value
    }

    private func failure(_ status: Int) -> Response {
        var headers = baseHeaders
        headers["Content-Type"] = "text/plain; charset=utf-8"
        headers["Content-Length"] = "0"
        return Response(status: status, headers: headers, file: nil, range: 0..<0)
    }

    private var baseHeaders: [String: String] {
        var headers = [
            // После обновления игры WebKit не должен показать старые файлы из кэша.
            "Cache-Control": "no-store",
            "Access-Control-Allow-Origin": "\(Self.scheme)://\(id)",
            "X-Content-Type-Options": "nosniff",
        ]
        if !allowsInternet {
            let own = "\(Self.scheme): data: blob:"
            headers["Content-Security-Policy"] =
                "default-src \(own) 'unsafe-inline' 'unsafe-eval' 'wasm-unsafe-eval'; connect-src \(own); form-action 'none'; base-uri \(Self.scheme):"
        }
        return headers
    }

    enum RangeResult: Equatable { case whole, part(Range<Int64>), unsatisfiable }

    static func parseRange(_ header: String, size: Int64) -> RangeResult {
        guard header.hasPrefix("bytes=") else { return .whole }
        let spec = header.dropFirst(6)
        guard !spec.contains(",") else { return .whole }
        let ends = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard ends.count == 2 else { return .whole }
        if ends[0].isEmpty {
            guard let suffix = Int64(ends[1]), suffix >= 0 else { return .whole }
            return suffix == 0 || size == 0 ? .unsatisfiable : .part(max(0, size - suffix)..<size)
        }
        guard let start = Int64(ends[0]), start >= 0 else { return .whole }
        guard start < size else { return .unsatisfiable }
        if ends[1].isEmpty { return .part(start..<size) }
        guard let end = Int64(ends[1]), end >= start else { return .whole }
        return .part(start..<min(end, size - 1) + 1)
    }
}

public enum MimeType {
    public static func of(_ pathExtension: String) -> String {
        table[pathExtension.lowercased()] ?? "application/octet-stream"
    }

    private static let table: [String: String] = [
        "html": "text/html; charset=utf-8", "htm": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8", "mjs": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8", "txt": "text/plain; charset=utf-8", "md": "text/plain; charset=utf-8",
        "json": "application/json", "map": "application/json", "webmanifest": "application/manifest+json",
        "xml": "application/xml", "csv": "text/csv; charset=utf-8", "tmx": "application/xml", "atlas": "text/plain; charset=utf-8",
        "wasm": "application/wasm", "pdf": "application/pdf",
        "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp",
        "avif": "image/avif", "svg": "image/svg+xml", "ico": "image/x-icon", "bmp": "image/bmp", "ktx2": "image/ktx2",
        "mp3": "audio/mpeg", "m4a": "audio/mp4", "aac": "audio/aac", "wav": "audio/wav", "ogg": "audio/ogg",
        "oga": "audio/ogg", "opus": "audio/ogg", "flac": "audio/flac", "weba": "audio/webm",
        "mp4": "video/mp4", "m4v": "video/mp4", "webm": "video/webm", "mov": "video/quicktime",
        "woff": "font/woff", "woff2": "font/woff2", "ttf": "font/ttf", "otf": "font/otf",
        "glb": "model/gltf-binary", "gltf": "model/gltf+json",
    ]
}
