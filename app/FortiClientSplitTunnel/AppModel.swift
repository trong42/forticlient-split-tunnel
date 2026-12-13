import AppKit
import Foundation

enum StatusPhase: String {
    case vpnDown
    case fullTunnel
    case healthy
    case needsReapply
    case checkFailed
}

enum HealthWhen {
    case now
    case ifDue
    case skip
}

@MainActor
final class AppModel: ObservableObject {
    @Published var config: AppConfig
    @Published var desiredEnabled: Bool
    @Published var snapshot = RouteSnapshot.empty
    @Published var health: HealthReport?
    @Published var phase: StatusPhase = .vpnDown
    @Published var headline = "尚未檢查"
    @Published var busy = false
    @Published var busyText = ""
    @Published var alert: String?
    @Published var lastAction: String?
    @Published var loginItemMessage = ""
    @Published var healthRunning = false
    @Published var draftCIDRs = ""
    @Published var draftTargets = ""
    @Published var draftPin = true
    @Published var draftLaunch = true
    @Published var formError: String?
    @Published var confirmUninstall = false

    var openSettings: () -> Void = {}

    let store: ConfigStore
    private var timer: Timer?
    private var routeInFlight = false
    private var healthPending = false
    private var lastHealth: Date?
    private var seenRoute = false
    private var autoPromptArmed = true
    private let iso: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return formatter
    }()

    init(store: ConfigStore = .live()) {
        self.store = store
        let loaded = store.loadConfig()
        config = loaded.0
        alert = loaded.1
        desiredEnabled = store.loadDesired()
    }

    func start() {
        if config.launchAtLogin, ProcessInfo.processInfo.environment["FORTI_SKIP_LOGIN_ITEM"] != "1" {
            loginItemMessage = LoginItem.setEnabled(true)
            AppLog.event("login item: \(loginItemMessage)")
        }
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollRoutes(health: .ifDue)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        pollRoutes(health: .now)
        writeStatus()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    var vpnLine: String {
        if snapshot.vpnUp {
            return "已連線 \(snapshot.vpnInterface ?? "")".trimmingCharacters(in: .whitespaces)
        }
        return "未連線"
    }

    func pollRoutes(health: HealthWhen) {
        guard !routeInFlight else { return }
        routeInFlight = true
        let config = self.config
        Task {
            let snap = await Task.detached(priority: .utility) {
                RouteMonitor.capture(config: config)
            }.value
            routeInFlight = false
            seenRoute = true
            snapshot = snap
            recompute()
            writeStatus()
            switch health {
            case .now:
                scheduleHealth(force: true)
            case .ifDue:
                scheduleHealth(force: false)
            case .skip:
                break
            }
        }
    }

    func enableSplit() {
        run(command: "on", desiredOnSuccess: true, reason: "啟用分流")
    }

    func disableSplit() {
        run(command: "off", desiredOnSuccess: false, reason: "停用分流")
    }

    func reapply() {
        run(command: "on", desiredOnSuccess: nil, reason: "重新套用")
    }

    func stopAutoReapply() {
        setDesired(false)
        lastAction = "已停止自動重套。目前路由沒有改動。"
        recompute()
        writeStatus()
    }

    func checkNow() {
        pollRoutes(health: .now)
    }

    func diagnose() {
        guard !busy else { return }
        guard let script = AppPaths.script("vpn-diagnose") else {
            alert = "找不到診斷腳本。請重新建置 App。"
            return
        }
        busy = true
        busyText = "正在產生診斷 log，可能需要一分鐘…"
        alert = nil
        let targets = config.targets.joined(separator: " ")
        let logRoot = AppLog.directory.appendingPathComponent("vpn-diag").path
        let configPath = store.configURL.path
        let user = NSUserName()
        let command = [
            "SUDO_USER=\(PrivilegeRunner.shQuote(user))",
            "TARGETS=\(PrivilegeRunner.shQuote(targets))",
            "CONFIG_PATH=\(PrivilegeRunner.shQuote(configPath))",
            "LOG_ROOT=\(PrivilegeRunner.shQuote(logRoot))",
            PrivilegeRunner.shQuote(script.path),
            "snapshot",
            "app",
        ].joined(separator: " ")
        AppLog.event("診斷")
        NSApp.activate()
        Task {
            let result = await Task.detached(priority: .utility) {
                PrivilegeRunner.run(command: command)
            }.value
            busy = false
            switch result {
            case .success(let output):
                AppLog.event("診斷完成\n\(output)")
                lastAction = "診斷完成。log 在 logs/vpn-diag/。"
            case .failure(let error):
                AppLog.event("診斷失敗\n\(error.logText)")
                alert = error.message
            }
            writeStatus()
        }
    }

    func saveSettings(_ newConfig: AppConfig) {
        do {
            try store.save(newConfig)
        } catch {
            alert = "無法儲存設定：\(error.localizedDescription)"
            return
        }
        config = newConfig
        loginItemMessage = LoginItem.setEnabled(newConfig.launchAtLogin)
        AppLog.event("設定已儲存。\(loginItemMessage)")
        if desiredEnabled || snapshot.splitApplied(config: newConfig) {
            lastAction = "設定已儲存。網段若有改動，請按「重新套用」。"
        } else {
            lastAction = "設定已儲存。"
        }
        recompute()
        pollRoutes(health: .now)
    }

    func beginEditing() {
        draftCIDRs = ConfigText.format(config.internalCidrs)
        draftTargets = ConfigText.format(config.targets)
        draftPin = config.pinVpnDns
        draftLaunch = config.launchAtLogin
        formError = nil
    }

    func saveDraft() {
        let cidrs: [String]
        switch ConfigText.parseCIDRs(draftCIDRs) {
        case .failure(let issue):
            formError = issue.message
            return
        case .success(let parsed):
            cidrs = parsed
        }
        let targets: [String]
        switch ConfigText.parseTargets(draftTargets) {
        case .failure(let issue):
            formError = issue.message
            return
        case .success(let parsed):
            targets = parsed
        }
        formError = nil
        draftCIDRs = ConfigText.format(cidrs)
        draftTargets = ConfigText.format(targets)
        saveSettings(AppConfig(
            internalCidrs: cidrs,
            pinVpnDns: draftPin,
            targets: targets,
            launchAtLogin: draftLaunch
        ))
    }

    func openLogFolder() {
        NSWorkspace.shared.open(AppLog.directory)
    }

    /// 還原路由、移出登入項目、刪除設定，再把這個 App 刪掉。專案裡的 logs/ 不動。
    func uninstall() {
        guard !busy else { return }
        guard let script = AppPaths.script("forticlient-split-tunnel") else {
            alert = "找不到分流腳本，已停止卸載，路由沒有改。"
            return
        }
        busy = true
        busyText = "正在還原路由並卸載…"
        alert = nil
        let user = NSUserName()
        let configPath = store.configURL.path
        var off = "SUDO_USER=\(PrivilegeRunner.shQuote(user)) \(PrivilegeRunner.shQuote(script.path)) off"
        if FileManager.default.fileExists(atPath: configPath) {
            off += " --config \(PrivilegeRunner.shQuote(configPath))"
        }
        let shell = [
            "export PATH=/usr/sbin:/usr/bin:/sbin:/bin",
            off,
            "pkgutil --forget com.tingrong.FortiClientSplitTunnel || true",
        ].joined(separator: " && ")
        let bundlePath = Bundle.main.bundleURL.path
        let supportPath = store.directory.path
        let libraryLogs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/FortiClientSplitTunnel").path
        AppLog.event("卸載")
        NSApp.activate()
        Task {
            let result = await Task.detached(priority: .utility) {
                PrivilegeRunner.run(command: shell)
            }.value
            switch result {
            case .failure(let error):
                busy = false
                AppLog.event("卸載失敗\n\(error.logText)")
                alert = error.message
            case .success(let output):
                AppLog.event("卸載路由已還原\n\(output)")
                _ = LoginItem.setEnabled(false)
                let files = FileManager.default
                try? files.removeItem(atPath: supportPath)
                if files.fileExists(atPath: libraryLogs) {
                    try? files.removeItem(atPath: libraryLogs)
                }
                let cleanup = "sleep 1; rm -rf \(PrivilegeRunner.shQuote(bundlePath))"
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/bin/bash")
                task.arguments = ["-c", cleanup]
                task.standardOutput = FileHandle.nullDevice
                task.standardError = FileHandle.nullDevice
                try? task.run()
                NSApp.terminate(nil)
            }
        }
    }

    private func run(command: String, desiredOnSuccess: Bool?, reason: String) {
        guard !busy else { return }
        if command == "on", !snapshot.vpnUp {
            alert = "請先連上 FortiClient，再啟用分流。"
            return
        }
        guard let script = AppPaths.script("forticlient-split-tunnel") else {
            alert = "找不到分流腳本。請重新建置 App。"
            return
        }
        busy = true
        busyText = "正在等待管理員密碼…"
        alert = nil
        let configPath = store.configURL.path
        let user = NSUserName()
        let shell = "SUDO_USER=\(PrivilegeRunner.shQuote(user)) \(PrivilegeRunner.shQuote(script.path)) \(command) --config \(PrivilegeRunner.shQuote(configPath))"
        AppLog.event("\(reason)")
        NSApp.activate()
        Task {
            let result = await Task.detached(priority: .utility) {
                PrivilegeRunner.run(command: shell)
            }.value
            finish(result, command: command, desiredOnSuccess: desiredOnSuccess, reason: reason)
        }
    }

    private func finish(_ result: Result<String, PrivilegeError>, command: String, desiredOnSuccess: Bool?, reason: String) {
        busy = false
        switch result {
        case .success(let output):
            AppLog.event("\(reason) 成功\n\(output)")
            if let desiredOnSuccess {
                setDesired(desiredOnSuccess)
            }
            lastAction = command == "on" ? "分流已套用。" : "分流已停用。"
            alert = nil
            pollRoutes(health: .now)
        case .failure(let error):
            AppLog.event("\(reason) 失敗\n\(error.logText)")
            alert = error.message
            writeStatus()
        }
    }

    private func setDesired(_ enabled: Bool) {
        desiredEnabled = enabled
        do {
            try store.saveDesired(enabled)
        } catch {
            alert = "無法記住開關狀態：\(error.localizedDescription)"
        }
    }

    private func scheduleHealth(force: Bool) {
        if healthRunning {
            if force { healthPending = true }
            return
        }
        if !force, let lastHealth, Date().timeIntervalSince(lastHealth) < 30 { return }
        if force, let lastHealth, Date().timeIntervalSince(lastHealth) < 5 { return }
        startHealth()
    }

    private func startHealth() {
        healthRunning = true
        lastHealth = Date()
        let targets = snapshot.vpnUp ? config.targets : []
        let dns = snapshot.vpnDNS.map(\.ip)
        Task {
            let report = await Task.detached(priority: .utility) {
                HealthCheck.run(targets: targets, vpnDNS: dns)
            }.value
            health = report
            healthRunning = false
            recompute()
            writeStatus()
            if healthPending {
                healthPending = false
                startHealth()
            }
        }
    }

    private func recompute() {
        let newPhase = derivePhase()
        let newHeadline = deriveHeadline(newPhase)
        if newPhase != phase || newHeadline != headline {
            AppLog.event("\(phase.rawValue) -> \(newPhase.rawValue) \(newHeadline)")
            phase = newPhase
            headline = newHeadline
        }
        if newPhase != .needsReapply {
            autoPromptArmed = true
        } else {
            maybeAutoPrompt()
        }
    }

    private func derivePhase() -> StatusPhase {
        if !snapshot.vpnUp { return .vpnDown }
        if !snapshot.splitApplied(config: config) {
            return desiredEnabled ? .needsReapply : .fullTunnel
        }
        if health?.blocksSuccess(pinVPNDns: config.pinVpnDns) == true { return .checkFailed }
        return .healthy
    }

    private func deriveHeadline(_ phase: StatusPhase) -> String {
        switch phase {
        case .vpnDown:
            return desiredEnabled ? "VPN 未連線。連上後會要求重新套用。" : "VPN 未連線"
        case .fullTunnel:
            return "VPN 已連線，一般上網正走公司隧道"
        case .needsReapply:
            return "路由被改掉了，需要重新套用"
        case .healthy:
            return health == nil ? "分流已套用，正在檢查…" : "分流運作中"
        case .checkFailed:
            return "分流已套用，但有檢查失敗"
        }
    }

    private func maybeAutoPrompt() {
        guard seenRoute, autoPromptArmed, !busy, desiredEnabled, snapshot.vpnUp else { return }
        autoPromptArmed = false
        run(command: "on", desiredOnSuccess: true, reason: "自動重新套用")
    }

    private func writeStatus() {
        var lines = [
            "time: \(iso.string(from: Date()))",
            "phase: \(phase.rawValue)",
            "headline: \(headline)",
            "desiredEnabled: \(desiredEnabled)",
            "vpnUp: \(snapshot.vpnUp)",
            "vpnInterface: \(snapshot.vpnInterface ?? "-")",
            "defaultInterface: \(snapshot.defaultInterface ?? "-")",
            "defaultGateway: \(snapshot.defaultGateway ?? "-")",
            "fullTunnelHalves: \(snapshot.fullTunnelHalves)",
            "splitApplied: \(snapshot.splitApplied(config: config))",
            "pinVpnDns: \(config.pinVpnDns)",
        ]
        for cidr in config.internalCidrs {
            lines.append("cidr \(cidr): \(snapshot.cidrInterfaces[cidr] ?? "-")")
        }
        for dns in snapshot.vpnDNS {
            lines.append("vpnDNS \(dns.ip) bound=\(dns.interface) route=\(snapshot.hostInterfaces[dns.ip] ?? "-")")
        }
        if let health {
            lines.append("external: \(health.externalOK ? "PASS" : "FAIL") \(health.externalDetail)")
            lines.append("publicIP: \(health.publicIP ?? "-")")
            for line in health.lines {
                lines.append("check \(line.ok ? "PASS" : "FAIL") \(line.title) \(line.detail)")
            }
        } else {
            lines.append("checks: pending")
        }
        if let alert, !alert.isEmpty { lines.append("alert: \(alert)") }
        if let lastAction, !lastAction.isEmpty { lines.append("lastAction: \(lastAction)") }
        lines.append("log: \(AppLog.eventsURL.path)")
        AppLog.writeStatus(lines.joined(separator: "\n") + "\n")
    }
}
