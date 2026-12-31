import Foundation
import ZIPFoundation

/// Распаковка архива, которому нельзя доверять.
public enum SafeUnzip {
    public struct Limits: Sendable {
        public var totalSize: UInt64
        public var entryCount: Int
        public init(totalSize: UInt64 = 4_000_000_000, entryCount: Int = 50_000) {
            self.totalSize = totalSize
            self.entryCount = entryCount
        }
    }

    public enum Failure: LocalizedError, Equatable {
        case unreadable
        case unsafePath(String)
        case symlink(String)
        case duplicate(String)
        case tooLarge

        public var errorDescription: String? {
            switch self {
            case .unreadable: "Архив игры повреждён."
            case .unsafePath, .symlink, .duplicate: "Архив игры устроен небезопасно, установка отменена."
            case .tooLarge: "Архив игры слишком большой."
            }
        }
    }

    /// Проверяет все имена до записи первого файла, потом распаковывает в `destination`.
    public static func unzip(_ archiveURL: URL, to destination: URL, limits: Limits = .init()) throws {
        let archive: Archive
        do { archive = try Archive(url: archiveURL, accessMode: .read) } catch { throw Failure.unreadable }

        var plan: [(entry: Entry, path: [String])] = [], seen = Set<String>(), declared: UInt64 = 0
        for entry in archive {
            guard entry.type != .symlink else { throw Failure.symlink(entry.path) }
            guard let path = safeComponents(entry.path) else { throw Failure.unsafePath(entry.path) }
            guard !path.isEmpty else { continue }
            // Регистр не различаем: файловая система айфона его различает, а проверка пусть будет строже.
            if entry.type == .file, !seen.insert(path.joined(separator: "/").lowercased()).inserted {
                throw Failure.duplicate(entry.path)
            }
            let (sum, overflow) = declared.addingReportingOverflow(entry.uncompressedSize)
            guard !overflow, sum <= limits.totalSize, plan.count < limits.entryCount else { throw Failure.tooLarge }
            declared = sum
            plan.append((entry, path))
        }
        guard !plan.isEmpty else { throw Failure.unreadable }

        let files = FileManager.default
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        let root = destination.standardizedFileURL.path

        var written: UInt64 = 0
        for (entry, path) in plan {
            let target = path.reduce(destination) { $0.appendingPathComponent($1) }
            // Вторая проверка, уже по готовому пути: он обязан остаться внутри папки игры.
            guard target.standardizedFileURL.path.hasPrefix(root + "/") else { throw Failure.unsafePath(entry.path) }

            if entry.type == .directory {
                try files.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard files.createFile(atPath: target.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            do {
                // Считаем настоящие байты: размер в заголовке архива может врать.
                let checksum = try archive.extract(entry, bufferSize: 1 << 16) { chunk in
                    written += UInt64(chunk.count)
                    guard written <= limits.totalSize else { throw Failure.tooLarge }
                    try handle.write(contentsOf: chunk)
                }
                guard checksum == entry.checksum else { throw Failure.unreadable }
            } catch let error as Failure {
                throw error
            } catch let error as CocoaError {
                throw error
            } catch {
                throw Failure.unreadable
            }
        }
    }

    /// Разбивает путь из архива на части или возвращает nil, если он пытается выйти наружу.
    static func safeComponents(_ path: String) -> [String]? {
        guard !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0"), !path.contains(":") else { return nil }
        let parts = path.split(separator: "/").map(String.init).filter { $0 != "." }
        return parts.contains("..") || parts.contains(where: { $0.utf8.count > 255 }) ? nil : parts
    }
}
