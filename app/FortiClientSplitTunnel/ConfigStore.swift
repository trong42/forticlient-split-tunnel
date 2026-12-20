import Foundation

enum AppAppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟隨系統"
        case .light: return "淺色"
        case .dark: return "深色"
        }
    }
}

enum UpdateFrequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case hourly
    case daily

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "關閉"
        case .hourly: return "每小時"
        case .daily: return "每天"
        }
    }

    var intervalSeconds: TimeInterval? {
        switch self {
        case .off: return nil
        case .hourly: return 3600
        case .daily: return 86400
        }
    }
}

enum StatsRetention: Int, Codable, CaseIterable, Identifiable, Sendable {
    case days30 = 30
    case days90 = 90
    case days365 = 365
    case forever = 0

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .days30: return "保留 30 天"
        case .days90: return "保留 90 天"
        case .days365: return "保留 1 年"
        case .forever: return "永久保存"
        }
    }
}

struct HotKeyBinding: Codable, Equatable, Sendable {
    var enabled: Bool
    var keyCode: UInt32
    var modifiers: UInt32

    // kVK_ANSI_S = 1, kVK_ANSI_V = 9; cmdKey(256) | optionKey(2048) | controlKey(4096) = 6400
    static let defaultToggleSplit = HotKeyBinding(enabled: false, keyCode: 1, modifiers: 6400)
    static let defaultTogglePopover = HotKeyBinding(enabled: false, keyCode: 9, modifiers: 6400)
}

struct AppConfig: Codable, Equatable, Sendable {
    var internalCidrs: [String]
    var pinVpnDns: Bool
    var targets: [String]
    var launchAtLogin: Bool
    var askOnVpnConnect: Bool = true
    var warnOnVpnDisconnect: Bool = true
    var appearance: AppAppearanceMode = .dark
    var updateFrequency: UpdateFrequency = .hourly
    var pollIntervalSeconds: Int = 5
    var healthIntervalSeconds: Int = 30
    var restoreOnQuit: Bool = true
    var toggleSplitHotKey: HotKeyBinding = .defaultToggleSplit
    var togglePopoverHotKey: HotKeyBinding = .defaultTogglePopover
    var statsEnabled: Bool = true
    var statsTrafficEnabled: Bool = true
    var statsRetention: StatsRetention = .forever

    static let `default` = AppConfig(
        internalCidrs: [],
        pinVpnDns: true,
        targets: [],
        launchAtLogin: true
    )

    var networkProfile: NetworkProfile {
        NetworkProfile(internalCidrs: internalCidrs, pinVpnDns: pinVpnDns, targets: targets)
    }
}

/// 只含內網網段、VPN DNS 固定、測試目標。給匯出與匯入使用。
struct NetworkProfile: Codable, Equatable, Sendable {
    var internalCidrs: [String]
    var pinVpnDns: Bool
    var targets: [String]

    static func decode(_ data: Data) -> Result<NetworkProfile, ConfigIssue> {
        let profile: NetworkProfile
        do {
            profile = try JSONDecoder().decode(NetworkProfile.self, from: data)
        } catch {
            return .failure(ConfigIssue(message: "設定檔讀不起來（\(error.localizedDescription)）。"))
        }
        switch ConfigText.parseCIDRs(profile.internalCidrs.joined(separator: "\n")) {
        case .failure(let issue):
            return .failure(issue)
        case .success(let cidrs):
            switch ConfigText.parseTargets(profile.targets.joined(separator: "\n")) {
            case .failure(let issue):
                return .failure(issue)
            case .success(let targets):
                return .success(NetworkProfile(internalCidrs: cidrs, pinVpnDns: profile.pinVpnDns, targets: targets))
            }
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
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
            switch Self.decodeConfig(data) {
            case .success(let config):
                return (config, nil)
            case .failure(let issue):
                return (.default, "\(issue.message)畫面先用預設值，按儲存才會覆寫。")
            }
        } catch {
            return (.default, "設定檔讀不起來（\(error.localizedDescription)）。畫面先用預設值，按儲存才會覆寫。")
        }
    }

    static func encoded(_ config: AppConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }

    static func decodeConfig(_ data: Data) -> Result<AppConfig, ConfigIssue> {
        let file: FileConfig
        do {
            file = try JSONDecoder().decode(FileConfig.self, from: data)
        } catch {
            return .failure(ConfigIssue(message: "設定檔讀不起來（\(error.localizedDescription)）。"))
        }
        let config = AppConfig(
            internalCidrs: file.internalCidrs,
            pinVpnDns: file.pinVpnDns ?? true,
            targets: file.targets ?? [],
            launchAtLogin: file.launchAtLogin ?? true,
            askOnVpnConnect: file.askOnVpnConnect ?? true,
            warnOnVpnDisconnect: file.warnOnVpnDisconnect ?? true,
            appearance: file.appearance ?? .dark,
            updateFrequency: file.updateFrequency ?? .hourly,
            pollIntervalSeconds: [3, 5, 10].contains(file.pollIntervalSeconds ?? 5) ? (file.pollIntervalSeconds ?? 5) : 5,
            healthIntervalSeconds: [15, 30, 60].contains(file.healthIntervalSeconds ?? 30) ? (file.healthIntervalSeconds ?? 30) : 30,
            restoreOnQuit: file.restoreOnQuit ?? true,
            toggleSplitHotKey: file.toggleSplitHotKey ?? .defaultToggleSplit,
            togglePopoverHotKey: file.togglePopoverHotKey ?? .defaultTogglePopover,
            statsEnabled: file.statsEnabled ?? true,
            statsTrafficEnabled: file.statsTrafficEnabled ?? true,
            statsRetention: file.statsRetention ?? .forever
        )
        switch ConfigText.parseCIDRs(config.internalCidrs.joined(separator: "\n")) {
        case .failure(let issue):
            return .failure(ConfigIssue(message: "設定檔的網段無效（\(issue.message)）。"))
        case .success(let cidrs):
            switch ConfigText.parseTargets(config.targets.joined(separator: "\n")) {
            case .failure(let issue):
                return .failure(ConfigIssue(message: "設定檔的測試目標無效（\(issue.message)）。"))
            case .success(let targets):
                var normalized = config
                normalized.internalCidrs = cidrs
                normalized.targets = targets
                return .success(normalized)
            }
        }
    }

    func save(_ config: AppConfig) throws {
        try Self.encoded(config).write(to: configURL, options: .atomic)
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
    var appearance: AppAppearanceMode?
    var updateFrequency: UpdateFrequency?
    var pollIntervalSeconds: Int?
    var healthIntervalSeconds: Int?
    var restoreOnQuit: Bool?
    var toggleSplitHotKey: HotKeyBinding?
    var togglePopoverHotKey: HotKeyBinding?
    var statsEnabled: Bool?
    var statsTrafficEnabled: Bool?
    var statsRetention: StatsRetention?
}

private struct DesiredFile: Codable {
    var enabled: Bool
}
