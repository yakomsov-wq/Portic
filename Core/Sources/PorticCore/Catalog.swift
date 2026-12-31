import Foundation

public enum GameEngine: String, Codable, Sendable {
    case html5, godot, doom, unknown

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = GameEngine(rawValue: raw) ?? .unknown
    }
}

public enum GameOrientation: String, Codable, Sendable {
    case any, portrait, landscape
}

/// Одна игра из catalog.json. Этот же объект лежит рядом с установленной игрой.
public struct Game: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var summary: String
    public var author: String
    public var license: String
    public var sourceURL: URL
    public var engine: GameEngine
    public var version: String
    /// Размер архива в байтах.
    public var size: Int64
    public var sha256: String
    public var archiveURL: URL
    public var coverURL: URL
    /// Вытянутая обложка для экрана айфона и широкая для айпада. Если их нет, берётся обычная.
    public var coverTallURL: URL?
    public var coverWideURL: URL?
    public var controls: String
    public var orientation: GameOrientation
    public var needsInternet: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, author, license, engine, version, size, sha256, controls, orientation, needsInternet
        case summary = "description"
        case sourceURL = "source"
        case archiveURL = "url"
        case coverURL = "cover"
        case coverTallURL = "coverTall"
        case coverWideURL = "coverWide"
    }
}

public struct Catalog: Sendable, Equatable {
    public static let supportedSchema = 1

    public var games: [Game]
    /// Записи, которые не прошли проверку. Одна кривая запись не должна ломать весь каталог.
    public var problems: [String]

    public init(games: [Game], problems: [String] = []) {
        self.games = games
        self.problems = problems
    }

    public enum ParseError: LocalizedError, Equatable {
        case notACatalog
        case unsupportedSchema(Int)

        public var errorDescription: String? {
            switch self {
            case .notACatalog: "По этому адресу нет каталога Portic."
            case .unsupportedSchema: "Каталог сделан для более новой версии Portic. Обновите приложение."
            }
        }
    }

    private struct Envelope: Decodable {
        var schema: Int
        var games: [Entry]
    }

    private enum Entry: Decodable {
        case game(Game)
        case broken(String)

        init(from decoder: Decoder) throws {
            do {
                self = .game(try Game(from: decoder))
            } catch {
                struct Stub: Decodable { var id: String? }
                let id = (try? Stub(from: decoder))?.id
                self = .broken("\(id ?? "без id"): \(Entry.explain(error))")
            }
        }

        static func explain(_ error: Error) -> String {
            guard let error = error as? DecodingError else { return "не читается" }
            switch error {
            case .keyNotFound(let key, _): return "нет поля \(key.stringValue)"
            case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
                return "неверное поле \(context.codingPath.last?.stringValue ?? "?")"
            @unknown default: return "не читается"
            }
        }
    }

    /// Разбирает catalog.json. Относительные ссылки считаются от адреса самого каталога.
    public static func parse(_ data: Data, baseURL: URL) throws -> Catalog {
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw ParseError.notACatalog
        }
        guard envelope.schema <= supportedSchema else { throw ParseError.unsupportedSchema(envelope.schema) }

        var games: [Game] = [], problems: [String] = [], seen = Set<String>()
        for entry in envelope.games {
            switch entry {
            case .broken(let reason):
                problems.append(reason)
            case .game(let raw):
                let game = raw.resolved(against: baseURL)
                if let reason = game.validationProblem {
                    problems.append("\(raw.id): \(reason)")
                } else if !seen.insert(game.id).inserted {
                    problems.append("\(raw.id): id повторяется")
                } else {
                    games.append(game)
                }
            }
        }
        return Catalog(games: games, problems: problems)
    }
}

extension Game {
    func resolved(against base: URL) -> Game {
        func absolute(_ url: URL) -> URL { URL(string: url.relativeString, relativeTo: base)?.absoluteURL ?? url }
        var game = self
        game.archiveURL = absolute(archiveURL)
        game.coverURL = absolute(coverURL)
        game.coverTallURL = coverTallURL.map(absolute)
        game.coverWideURL = coverWideURL.map(absolute)
        game.sha256 = sha256.lowercased()
        return game
    }

    var validationProblem: String? {
        if !Game.isValidID(id) { return "недопустимый id" }
        if title.trimmingCharacters(in: .whitespaces).isEmpty { return "пустое название" }
        if AppVersion(version) == nil { return "неверная версия" }
        if size <= 0 { return "неверный размер" }
        if sha256.count != 64 || !sha256.allSatisfy(\.isHexDigit) { return "неверный sha256" }
        for url in [archiveURL, coverURL, coverTallURL, coverWideURL].compactMap({ $0 }) where !url.isAllowedForDownload {
            return "ссылка должна быть https"
        }
        if !["https", "http"].contains(sourceURL.scheme?.lowercased() ?? "") { return "неверная ссылка на исходники" }
        return nil
    }

    /// id становится именем папки и хостом в адресе игры, поэтому только a-z, 0-9 и дефис.
    public static func isValidID(_ id: String) -> Bool {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        return (1...63).contains(id.count) && id.allSatisfy(allowed.contains) && id.first != "-" && id.last != "-"
    }
}

extension URL {
    /// https всегда, http только для своего компьютера (разработка и тесты).
    public var isAllowedForDownload: Bool {
        switch scheme?.lowercased() {
        case "https": host?.isEmpty == false
        case "http": ["localhost", "127.0.0.1"].contains(host ?? "")
        default: false
        }
    }
}

/// Версия вида 1.2.3. Сравнивается по числам: 1.10 новее, чем 1.9.
public struct AppVersion: Comparable, Sendable {
    private let parts: [Int]

    public init?(_ string: String) {
        let pieces = string.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...4).contains(pieces.count), pieces.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        parts = pieces.map { $0! }
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}
