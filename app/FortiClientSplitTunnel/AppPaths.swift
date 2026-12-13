import Foundation

enum AppPaths {
    static var repoRoot: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "FortiSplitRepoRoot") as? String,
              !raw.isEmpty,
              !raw.contains("__REPO") else {
            return nil
        }
        let url = URL(fileURLWithPath: raw, isDirectory: true)
        var isDirectory: ObjCBool = false
        let scripts = url.appendingPathComponent("scripts", isDirectory: true)
        guard FileManager.default.fileExists(atPath: scripts.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }
        // 從「應用程式」安裝的副本不要沿用開發機上的路徑。
        guard bundleIsInside(url) else { return nil }
        return url
    }

    private static func bundleIsInside(_ root: URL) -> Bool {
        let bundlePath = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        var rootPath = root.resolvingSymlinksInPath().path
        if !rootPath.hasSuffix("/") { rootPath += "/" }
        return bundlePath.hasPrefix(rootPath)
    }

    static func script(_ name: String) -> URL? {
        if let root = repoRoot {
            let url = root.appendingPathComponent("scripts").appendingPathComponent("\(name).sh")
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        if let bundled = Bundle.main.url(forResource: name, withExtension: "sh"),
           FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        return nil
    }
}

enum AppLog {
    static let directory: URL = resolve()
    static let eventsURL: URL = directory.appendingPathComponent("app/events.log")
    static let statusURL: URL = directory.appendingPathComponent("app/status.txt")

    private static let queue = DispatchQueue(label: "fortisplit.log")

    static func event(_ message: String) {
        let stamp = timestamp()
        let line = "[\(stamp)] \(message)\n"
        queue.sync {
            append(Data(line.utf8), to: eventsURL)
        }
    }

    static func writeStatus(_ text: String) {
        queue.sync {
            write(Data(text.utf8), to: statusURL)
        }
    }

    private static func resolve() -> URL {
        if let root = AppPaths.repoRoot {
            let logs = root.appendingPathComponent("logs", isDirectory: true)
            if prepare(logs) { return logs }
        }
        let fallback = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/FortiClientSplitTunnel", isDirectory: true)
        _ = prepare(fallback)
        return fallback
    }

    private static func prepare(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            let test = url.appendingPathComponent(".write-test")
            try Data("ok".utf8).write(to: test)
            try fileManager.removeItem(at: test)
            return true
        } catch {
            return false
        }
    }

    private static func append(_ data: Data, to url: URL) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fileManager.fileExists(atPath: url.path) {
            fileManager.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: url.path) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    private static func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return formatter.string(from: Date())
    }
}
