import Foundation

struct SemVer: Comparable {
    var major: Int
    var minor: Int
    var patch: Int

    var display: String { "\(major).\(minor).\(patch)" }

    static func parse(_ raw: String) -> SemVer? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        let core = text.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? text
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let major = Int(parts[0]),
              let minor = Int(parts[1]),
              let patch = Int(parts[2]) else {
            return nil
        }
        return SemVer(major: major, minor: minor, patch: patch)
    }

    static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

struct UpdateOffer: Equatable {
    var version: String
    var pageURL: URL?
    var packageURL: URL
}

enum ReleaseReading: Equatable {
    case offer(UpdateOffer)
    case notNewer
    case unreadable
}

enum UpdateCatalog {
    static let owner = "trong42"
    static let repo = "forticlient-split-tunnel"

    static var latestURL: URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
    }

    static func packageName(for version: SemVer) -> String {
        "FortiClientSplitTunnel-\(version.display).pkg"
    }

    /// Reads a GitHub release JSON body. A release without a `.pkg` is unreadable.
    static func read(json data: Data, current: String) -> ReleaseReading {
        guard let currentVersion = SemVer.parse(current),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = root["tag_name"] as? String,
              let remote = SemVer.parse(tag) else {
            return .unreadable
        }
        guard remote > currentVersion else { return .notNewer }
        guard let assets = root["assets"] as? [[String: Any]] else { return .unreadable }
        let packages: [(String, URL)] = assets.compactMap { asset in
            guard let name = asset["name"] as? String, name.hasSuffix(".pkg"),
                  let raw = asset["browser_download_url"] as? String,
                  let url = URL(string: raw) else {
                return nil
            }
            return (name, url)
        }
        let wanted = packageName(for: remote)
        guard let chosen = packages.first(where: { $0.0 == wanted }) ?? packages.first else {
            return .unreadable
        }
        let pageURL = (root["html_url"] as? String).flatMap(URL.init(string:))
        return .offer(UpdateOffer(version: remote.display, pageURL: pageURL, packageURL: chosen.1))
    }
}

enum UpdateLookup: Equatable {
    case offer(UpdateOffer)
    case upToDate
    case failed(String)
}

enum UpdateClient {
    static func lookup(current: String) async -> UpdateLookup {
        var request = URLRequest(url: UpdateCatalog.latestURL)
        request.setValue("FortiClientSplitTunnel", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            return .failed("無法連上 GitHub。若 VPN 仍是全流量，請先啟用分流。")
        }
        guard let http = response as? HTTPURLResponse else {
            return .failed("無法讀取 GitHub 的版本資訊。")
        }
        if http.statusCode == 404 { return .upToDate }
        guard (200...299).contains(http.statusCode) else {
            return .failed("GitHub 回應 \(http.statusCode)。")
        }
        switch UpdateCatalog.read(json: data, current: current) {
        case .offer(let offer):
            return .offer(offer)
        case .notNewer:
            return .upToDate
        case .unreadable:
            return .failed("GitHub 上的版本資訊沒有可用的安裝檔。")
        }
    }

    static func download(_ url: URL, onProgress: @escaping @Sendable (Double) -> Void = { _ in }) async -> DownloadResult {
        var request = URLRequest(url: url)
        request.setValue("FortiClientSplitTunnel", forHTTPHeaderField: "User-Agent")
        let temp: URL
        let response: URLResponse
        do {
            (temp, response) = try await DownloadDelegate.download(request: request, onProgress: onProgress)
        } catch {
            return .failed("下載安裝檔失敗：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return .failed("下載安裝檔失敗。")
        }
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FortiClientSplitTunnel", isDirectory: true)
        let destination = directory.appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: temp, to: destination)
        } catch {
            return .failed("無法儲存安裝檔：\(error.localizedDescription)")
        }
        return .saved(destination)
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var lastReported: Double = -1

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    static func download(
        request: URLRequest,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> (URL, URLResponse) {
        let delegate = DownloadDelegate(onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        return try await withCheckedThrowingContinuation { continuation in
            delegate.continuation = continuation
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        if fraction - lastReported >= 0.01 || fraction >= 1.0 {
            lastReported = fraction
            onProgress(fraction)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Move out of URLSession's ephemeral temp location before returning from delegate.
        let safeTemp = FileManager.default.temporaryDirectory.appendingPathComponent("fst-dl-\(UUID().uuidString).pkg")
        do {
            try FileManager.default.moveItem(at: location, to: safeTemp)
            guard let response = downloadTask.response else {
                continuation?.resume(throwing: URLError(.badServerResponse))
                continuation = nil
                session.finishTasksAndInvalidate()
                return
            }
            onProgress(1.0)
            continuation?.resume(returning: (safeTemp, response))
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, let cont = continuation {
            continuation = nil
            cont.resume(throwing: error)
        }
        session.finishTasksAndInvalidate()
    }
}

enum DownloadResult {
    case saved(URL)
    case failed(String)
}
