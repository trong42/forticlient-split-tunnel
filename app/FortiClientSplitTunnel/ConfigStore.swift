import Foundation

struct AppConfig: Codable, Equatable, Sendable {
    var internalCidrs: [String]
    var pinVpnDns: Bool
    var targets: [String]
    var launchAtLogin: Bool
    var askOnVpnConnect: Bool = true
    var warnOnVpnDisconnect: Bool = true

    static let `default` = AppConfig(
        internalCidrs: ["10.0.0.0/8", "172.16.0.0/12", "192.168.10.0/24", "192.168.17.0/24"],
        pinVpnDns: true,
        targets: ["192.168.10.69:5938"],
        launchAtLogin: true
    )
}

struct ConfigStore {
    let directory: URL
    var configURL: URL { directory.appendingPathComponent("config.json") }
    var desiredURL: URL { directory.appendingPathComponent("desired.json") }

    static func live() -> ConfigStore {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/FortiClientSplitTunnel", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return ConfigStore(directory: directory)
    }

    func loadConfig() -> (AppConfig, String?) {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: configURL.path) else {
            try? save(AppConfig.default)
            return (.default, nil)
        }
        do {
            let data = try Data(contentsOf: configURL)
            let file = try JSONDecoder().decode(FileConfig.self, from: data)
            let config = AppConfig(
                internalCidrs: file.internalCidrs,
                pinVpnDns: file.pinVpnDns ?? true,
                targets: file.targets ?? [],
                launchAtLogin: file.launchAtLogin ?? true,
                askOnVpnConnect: file.askOnVpnConnect ?? true,
                warnOnVpnDisconnect: file.warnOnVpnDisconnect ?? true
            )
            switch ConfigText.parseCIDRs(config.internalCidrs.joined(separator: "\n")) {
            case .failure(let issue):
                return (.default, "設定檔的網段無效（\(issue.message)）。畫面先用預設值，按儲存才會覆寫。")
            case .success:
                break
            }
            if case .failure(let issue) = ConfigText.parseTargets(config.targets.joined(separator: "\n")) {
                return (.default, "設定檔的測試目標無效（\(issue.message)）。畫面先用預設值，按儲存才會覆寫。")
            }
            return (config, nil)
        } catch {
            return (.default, "設定檔讀不起來（\(error.localizedDescription)）。畫面先用預設值，按儲存才會覆寫。")
        }
    }

    func save(_ config: AppConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: .atomic)
    }

    func loadDesired() -> Bool {
        guard let data = try? Data(contentsOf: desiredURL),
              let file = try? JSONDecoder().decode(DesiredFile.self, from: data) else {
            return false
        }
        return file.enabled
    }

    func saveDesired(_ enabled: Bool) throws {
        let data = try JSONEncoder().encode(DesiredFile(enabled: enabled))
        try data.write(to: desiredURL, options: .atomic)
    }
}

private struct FileConfig: Codable {
    var internalCidrs: [String]
    var pinVpnDns: Bool?
    var targets: [String]?
    var launchAtLogin: Bool?
    var askOnVpnConnect: Bool?
    var warnOnVpnDisconnect: Bool?
}

private struct DesiredFile: Codable {
    var enabled: Bool
}
