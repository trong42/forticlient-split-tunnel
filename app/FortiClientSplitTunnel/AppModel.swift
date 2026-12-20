import AppKit
import Foundation
import UniformTypeIdentifiers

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
    let cidrListDraft = LineListDraft()
    let targetListDraft = LineListDraft()
    let routeMapSelection = RouteMapSelection()

    var routePicture: RoutePicture {
        if !snapshot.vpnUp { return .vpnDown }
        if snapshot.splitApplied(config: config) { return .split }
        return .fullTunnel
    }
    @Published var draftPin = true
    @Published var draftLaunch = true
    @Published var draftAsk = true
    @Published var draftWarnDisconnect = true
    @Published var draftAppearance: AppAppearanceMode = .dark
    @Published var draftUpdateFrequency: UpdateFrequency = .hourly
    @Published var draftPollInterval = 5
    @Published var draftHealthInterval = 30
    @Published var draftRestoreOnQuit = true
    @Published var draftToggleSplitHotKey = HotKeyBinding.defaultToggleSplit
    @Published var draftTogglePopoverHotKey = HotKeyBinding.defaultTogglePopover
    @Published var draftStatsEnabled = true
    @Published var draftStatsTraffic = true
    @Published var draftStatsRetention: StatsRetention = .forever
    @Published var passwordlessEnabled = false
    @Published var passwordlessMessage = ""
    @Published var statsSummary = StatsSummary.empty
    @Published var vpnConnectedAt: Date?
    @Published var splitStartedAt: Date?
    /// VPN 剛連上、仍是全流量時呼叫，用來打開選單列面板。
    var onVpnConnected: (() -> Void)?
    var onAppearanceChanged: ((AppAppearanceMode) -> Void)?
    var onTogglePopoverHotKey: (() -> Void)?
    var onNeedsSetup: (() -> Void)?
    var onSetupCompleted: (() -> Void)?
    @Published var formError: String?
    @Published var updateOffer: UpdateOffer?
    @Published var updateChecking = false
    @Published var updateNote: String?
    @Published var lastUpdateCheck: Date?
    @Published var updateProgress: Double?

    let store: ConfigStore
    let statsStore: StatsStore
    private let statsTracker: StatsTracker
    private var timer: Timer?
    private var updateTimer: Timer?
    private var routeInFlight = false
    private var healthPending = false
    private var lastHealth: Date?
    private var seenRoute = false
    private var adoptedLaunchState = false
    private var showingDisconnectAlert = false
    /// 卸載會自己還原路由，結束時不必再跑一次 off。
    var skipRestoreOnQuit = false
    private let iso: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return formatter
    }()

    init(store: ConfigStore = .live(), statsStore: StatsStore = .live()) {
        self.store = store
        self.statsStore = statsStore
        self.statsTracker = StatsTracker(store: statsStore)
        let loaded = store.loadConfig()
        config = loaded.0
        alert = loaded.1
        // 不沿用上次的開關：每次啟動都從「未啟用」開始，要按「啟用分流」才會改路由。
        desiredEnabled = false
    }

    func start() {
        if config.launchAtLogin, ProcessInfo.processInfo.environment["FORTI_SKIP_LOGIN_ITEM"] != "1" {
            loginItemMessage = LoginItem.setEnabled(true)
            AppLog.event("login item: \(loginItemMessage)")
        }
        reschedulePollTimer()
        pollRoutes(health: .now)
        writeStatus()
        refreshPasswordlessStatus()
        pruneStatsIfNeeded()
        refreshStats()
        setupHotKeys()
        onAppearanceChanged?(config.appearance)
        if ProcessInfo.processInfo.environment["FORTI_SKIP_UPDATE"] != "1" {
            if config.updateFrequency != .off {
                checkForUpdate(interactive: false)
            }
            rescheduleUpdateTimer()
        }
    }

    /// 對 GitHub Releases 的最新版。啟動時失敗只寫 log；手動檢查才顯示錯誤。
    func checkForUpdate(interactive: Bool) {
        guard !updateChecking else { return }
        updateChecking = true
        if interactive { updateNote = nil }
        let current = AppVersion.marketing
        Task {
            let result = await UpdateClient.lookup(current: current)
            updateChecking = false
            lastUpdateCheck = Date()
            switch result {
            case .offer(let offer):
                updateOffer = offer
                updateNote = nil
                AppLog.event("有新版本 \(offer.version)")
                if interactive { lastAction = "有新版本 \(offer.version)。" }
            case .upToDate:
                updateOffer = nil
                AppLog.event("沒有較新的版本")
                if interactive {
                    updateNote = "已是最新版"
                    lastAction = "目前已是最新版本。"
                }
            case .failed(let message):
                AppLog.event("檢查更新失敗\n\(message)")
                if interactive {
                    updateNote = "檢查失敗"
                    alert = message
                }
            }
        }
    }

    func downloadUpdate() {
        guard let offer = updateOffer, !busy else { return }
        busy = true
        busyText = "正在下載 \(offer.version)…"
        updateProgress = 0
        alert = nil
        let packageURL = offer.packageURL
        Task {
            let result = await UpdateClient.download(packageURL) { [weak self] fraction in
                Task { @MainActor in
                    self?.updateProgress = fraction
                }
            }
            busy = false
            updateProgress = nil
            switch result {
            case .saved(let file):
                AppLog.event("已下載 \(file.path)")
                NSWorkspace.shared.open(file)
                lastAction = "已打開 \(offer.version) 的安裝程式。安裝時會關閉這個 App，裝好後自動重新打開。"
            case .failed(let message):
                AppLog.event("下載更新失敗\n\(message)")
                alert = message
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        updateTimer?.invalidate()
        updateTimer = nil
        statsTracker.finishSession()
    }

    var vpnLine: String {
        if snapshot.vpnUp {
            return "已連線 \(snapshot.vpnInterface ?? "")".trimmingCharacters(in: .whitespaces)
        }
        return "未連線"
    }

    func pollRoutes(health: HealthWhen, noteVPN: Bool = false) {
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
            if !snap.vpnUp, desiredEnabled {
                // VPN 已經斷開，這輪分流結束；下次重連會當成新連線，從未啟用開始。
                desiredEnabled = false
            }
            if !adoptedLaunchState {
                adoptedLaunchState = true
                // 啟動時若分流已經在（例如上次被強制結束），沿用為「已啟用」，才能停用或在被改回時提醒。
                if snap.splitApplied(config: config) {
                    desiredEnabled = true
                    lastAction = "啟動時偵測到分流已在運作。"
                    AppLog.event("啟動時偵測到分流已套用")
                }
            }
            if noteVPN {
                lastAction = snap.vpnUp ? "VPN 已連線。" : "VPN 未連線。"
            }
            recompute()
            recordStats(for: snap)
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

    var needsSetup: Bool { config.internalCidrs.isEmpty }

    func enableSplit() {
        guard !needsSetup else {
            alert = "請先設定內網網段。"
            onNeedsSetup?()
            return
        }
        run(command: "on", desiredOnSuccess: true, reason: "啟用分流")
    }

    func disableSplit() {
        run(command: "off", desiredOnSuccess: false, reason: "停用分流")
    }

    func reapply() {
        guard !needsSetup else {
            alert = "請先設定內網網段。"
            onNeedsSetup?()
            return
        }
        run(command: "on", desiredOnSuccess: nil, reason: "重新套用")
    }

    func stopAutoReapply() {
        setDesired(false)
        lastAction = "已不再提醒。目前路由沒有改動。"
        recompute()
        writeStatus()
    }

    /// 只看 VPN 介面是否還在，不重跑外網、DNS 和內網目標。
    func checkVPN() {
        pollRoutes(health: .skip, noteVPN: true)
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
        busyText = "正在產生 Log…"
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
                lastAction = "Log 已更新並打開。"
                openLogFolder()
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
        reschedulePollTimer()
        if ProcessInfo.processInfo.environment["FORTI_SKIP_UPDATE"] != "1" {
            rescheduleUpdateTimer()
        }
        GlobalHotKeyManager.shared.apply(
            toggleSplit: newConfig.toggleSplitHotKey,
            togglePopover: newConfig.togglePopoverHotKey
        )
        onAppearanceChanged?(newConfig.appearance)
        pruneStatsIfNeeded()
        pollRoutes(health: .now)
        if newConfig.internalCidrs.isEmpty {
            onNeedsSetup?()
        } else {
            onSetupCompleted?()
        }
    }

    var hasUnsavedChanges: Bool {
        let normCIDRs = draftCIDRs
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let normTargets = draftTargets
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return normCIDRs != config.internalCidrs
            || normTargets != config.targets
            || draftPin != config.pinVpnDns
            || draftLaunch != config.launchAtLogin
            || draftAsk != config.askOnVpnConnect
            || draftWarnDisconnect != config.warnOnVpnDisconnect
            || draftAppearance != config.appearance
            || draftUpdateFrequency != config.updateFrequency
            || draftPollInterval != config.pollIntervalSeconds
            || draftHealthInterval != config.healthIntervalSeconds
            || draftRestoreOnQuit != config.restoreOnQuit
            || draftToggleSplitHotKey != config.toggleSplitHotKey
            || draftTogglePopoverHotKey != config.togglePopoverHotKey
            || draftStatsEnabled != config.statsEnabled
            || draftStatsTraffic != config.statsTrafficEnabled
            || draftStatsRetention != config.statsRetention
    }

    func discardDraft() {
        beginEditing()
        onAppearanceChanged?(config.appearance)
    }

    func beginEditing() {
        draftCIDRs = ConfigText.format(config.internalCidrs)
        draftTargets = ConfigText.format(config.targets)
        draftPin = config.pinVpnDns
        draftLaunch = config.launchAtLogin
        draftAsk = config.askOnVpnConnect
        draftWarnDisconnect = config.warnOnVpnDisconnect
        draftAppearance = config.appearance
        draftUpdateFrequency = config.updateFrequency
        draftPollInterval = config.pollIntervalSeconds
        draftHealthInterval = config.healthIntervalSeconds
        draftRestoreOnQuit = config.restoreOnQuit
        draftToggleSplitHotKey = config.toggleSplitHotKey
        draftTogglePopoverHotKey = config.togglePopoverHotKey
        draftStatsEnabled = config.statsEnabled
        draftStatsTraffic = config.statsTrafficEnabled
        draftStatsRetention = config.statsRetention
        refreshPasswordlessStatus()
        formError = nil
    }

    func restoreAllDefaults() {
        NSApp.activate()
        let dialog = NSAlert()
        dialog.alertStyle = .warning
        dialog.messageText = "還原預設值"
        dialog.informativeText = "會把全部設定寫回預設值。內網網段和測試目標會清空。目前的路由不會立刻改掉；若分流還開著，請再停用或重新套用。"
        dialog.addButton(withTitle: "還原")
        dialog.addButton(withTitle: "取消")
        guard dialog.runModal() == .alertFirstButtonReturn else { return }
        saveSettings(.default)
        beginEditing()
        if formError == nil && alert == nil {
            lastAction = "已還原預設值。內網網段和測試目標已清空。"
        }
        if config.internalCidrs.isEmpty {
            onNeedsSetup?()
        }
    }

    func exportSettings() {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "forticlient-split-tunnel-settings.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ConfigStore.encoded(config).write(to: url, options: .atomic)
            lastAction = "已匯出全部設定。"
            formError = nil
        } catch {
            formError = "無法匯出設定：\(error.localizedDescription)"
        }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            formError = "無法讀取設定檔：\(error.localizedDescription)"
            return
        }
        if Self.isFullSettings(data) {
            switch ConfigStore.decodeConfig(data) {
            case .failure(let issue):
                formError = issue.message
            case .success(let imported):
                saveSettings(imported)
                beginEditing()
                if alert == nil {
                    lastAction = imported.internalCidrs.isEmpty ? "已匯入全部設定。請填入內網網段。" : "已匯入全部設定。"
                }
            }
            return
        }
        switch NetworkProfile.decode(data) {
        case .failure(let issue):
            formError = issue.message
        case .success(let profile):
            beginEditing()
            draftCIDRs = ConfigText.format(profile.internalCidrs)
            draftTargets = ConfigText.format(profile.targets)
            draftPin = profile.pinVpnDns
            saveDraft()
            if formError == nil {
                lastAction = profile.internalCidrs.isEmpty ? "已匯入網路設定。請填入內網網段。" : "已匯入網路設定。"
            }
        }
    }

    private static func isFullSettings(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object["appearance"] != nil || object["launchAtLogin"] != nil || object["updateFrequency"] != nil
    }

    /// 導引完成：至少要有一個內網網段。測試目標可以空白。
    func saveSetup(cidrs text: String, targets targetText: String, pinVPNDns: Bool) -> String? {
        let cidrs: [String]
        switch ConfigText.parseCIDRs(text) {
        case .failure(let issue):
            return issue.message
        case .success(let parsed):
            cidrs = parsed
        }
        guard !cidrs.isEmpty else { return "至少要有一個內網網段。" }
        let targets: [String]
        switch ConfigText.parseTargets(targetText) {
        case .failure(let issue):
            return issue.message
        case .success(let parsed):
            targets = parsed
        }
        beginEditing()
        draftCIDRs = ConfigText.format(cidrs)
        draftTargets = ConfigText.format(targets)
        draftPin = pinVPNDns
        saveDraft()
        return formError
    }

    func hasDraftCIDR(_ cidr: String) -> Bool {
        draftCIDRs
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .contains(cidr)
    }

    func setDraftCIDR(_ cidr: String, enabled: Bool) {
        var lines = draftCIDRs
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if enabled {
            if !lines.contains(cidr) {
                lines.insert(cidr, at: 0)
            }
        } else {
            lines.removeAll { $0 == cidr }
        }
        draftCIDRs = lines.joined(separator: "\n")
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
            launchAtLogin: draftLaunch,
            askOnVpnConnect: draftAsk,
            warnOnVpnDisconnect: draftWarnDisconnect,
            appearance: draftAppearance,
            updateFrequency: draftUpdateFrequency,
            pollIntervalSeconds: draftPollInterval,
            healthIntervalSeconds: draftHealthInterval,
            restoreOnQuit: draftRestoreOnQuit,
            toggleSplitHotKey: draftToggleSplitHotKey,
            togglePopoverHotKey: draftTogglePopoverHotKey,
            statsEnabled: draftStatsEnabled,
            statsTrafficEnabled: draftStatsTraffic,
            statsRetention: draftStatsRetention
        ))
    }

    private func reschedulePollTimer() {
        timer?.invalidate()
        let interval = TimeInterval(max(3, config.pollIntervalSeconds))
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollRoutes(health: .ifDue)
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func rescheduleUpdateTimer() {
        updateTimer?.invalidate()
        updateTimer = nil
        guard let interval = config.updateFrequency.intervalSeconds else { return }
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdate(interactive: false)
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        updateTimer = newTimer
    }

    private func setupHotKeys() {
        let manager = GlobalHotKeyManager.shared
        manager.onToggleSplit = { [weak self] in
            self?.toggleSplitFromHotKey()
        }
        manager.onTogglePopover = { [weak self] in
            self?.onTogglePopoverHotKey?()
        }
        manager.apply(
            toggleSplit: config.toggleSplitHotKey,
            togglePopover: config.togglePopoverHotKey
        )
    }

    private func toggleSplitFromHotKey() {
        guard !busy else { return }
        if !snapshot.vpnUp {
            alert = "請先連上 FortiClient，再切換分流。"
            onTogglePopoverHotKey?()
            return
        }
        if snapshot.splitApplied(config: config) {
            disableSplit()
        } else {
            enableSplit()
        }
    }

    func openLogFolder() {
        NSWorkspace.shared.open(AppLog.directory)
    }

    /// 還原路由、移出登入項目，結束後再由 root 刪掉 App 與設定。專案裡的 logs/ 不動。
    func uninstall() {
        guard !busy else { return }
        guard let script = AppPaths.script("forticlient-split-tunnel") else {
            alert = "找不到分流腳本，已停止卸載，路由沒有改。"
            return
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let supportPath = store.directory.path
        let libraryLogs = home.appendingPathComponent("Library/Logs/FortiClientSplitTunnel").path
        let bundlePath = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        let configPath = store.configURL.path
        guard let shell = UninstallPlan.shell(
            splitScript: script.path,
            configPath: FileManager.default.fileExists(atPath: configPath) ? configPath : nil,
            sudoUser: NSUserName(),
            bundlePath: bundlePath,
            supportPath: supportPath,
            libraryLogsPath: libraryLogs
        ) else {
            alert = "卸載路徑不正確，已停止，沒有刪除任何檔案。"
            return
        }

        NSApp.activate()
        let prompt = NSAlert()
        prompt.messageText = "要卸載 FortiClient 分流嗎？"
        prompt.informativeText = "會還原路由，移出登入項目，並刪掉個人「應用程式」資料夾裡的 FortiClient 分流。需要再輸入一次管理員密碼。專案資料夾裡的 logs 不會刪。"
        prompt.addButton(withTitle: "卸載")
        prompt.addButton(withTitle: "取消")
        prompt.buttons.first?.hasDestructiveAction = true
        guard prompt.runModal() == .alertFirstButtonReturn else { return }

        let restoreLoginItem = config.launchAtLogin
        let loginNote = LoginItem.disableForUninstall()
        busy = true
        busyText = "正在還原路由並卸載…"
        alert = nil
        AppLog.event("卸載\n登入項目：\(loginNote)")
        Task {
            let result = await Task.detached(priority: .utility) {
                PrivilegeRunner.run(command: shell)
            }.value
            switch result {
            case .failure(let error):
                busy = false
                if restoreLoginItem {
                    _ = LoginItem.setEnabled(true)
                }
                AppLog.event("卸載失敗\n\(error.logText)")
                alert = error.message
            case .success(let output):
                AppLog.event("卸載完成\n\(output)")
                skipRestoreOnQuit = true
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
        busyText = passwordlessEnabled ? "正在執行分流作業…" : "正在等待管理員密碼…"
        alert = nil
        let configPath = store.configURL.path
        let user = NSUserName()
        AppLog.event("\(reason)")
        NSApp.activate()
        Task {
            let result = await executeSplitScript(script: script, command: command, configPath: configPath, user: user)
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
        // 只記在記憶體，不寫檔，避免下次啟動自動套用。
        desiredEnabled = enabled
    }

    private func scheduleHealth(force: Bool) {
        if healthRunning {
            if force { healthPending = true }
            return
        }
        if !force, let lastHealth, Date().timeIntervalSince(lastHealth) < TimeInterval(config.healthIntervalSeconds) { return }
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
        let previousPhase = phase
        let newPhase = derivePhase()
        let newHeadline = deriveHeadline(newPhase)
        if previousPhase == .vpnDown, (newPhase == .fullTunnel || newPhase == .needsReapply), config.askOnVpnConnect {
            lastAction = "VPN 已連線，目前一般上網走公司隧道。要用本機網路上網，請按「啟用分流」。"
            AppLog.event("VPN 連線，打開面板詢問是否啟用分流")
            onVpnConnected?()
        }
        if newPhase != phase || newHeadline != headline {
            AppLog.event("\(phase.rawValue) -> \(newPhase.rawValue) \(newHeadline)")
            phase = newPhase
            headline = newHeadline
        }
        if previousPhase != .vpnDown, newPhase == .vpnDown, config.warnOnVpnDisconnect {
            showDisconnectWarning(wasSplit: previousPhase == .healthy || previousPhase == .needsReapply || previousPhase == .checkFailed)
        }
    }

    /// 結束前是否需要先停用分流。會重新讀一次路由，不用 5 秒前的快照。
    func needsRestoreBeforeQuit() -> Bool {
        if skipRestoreOnQuit || !config.restoreOnQuit { return false }
        let snap = RouteMonitor.capture(config: config)
        snapshot = snap
        guard snap.vpnUp else { return false }
        return desiredEnabled || snap.splitApplied(config: config)
    }

    /// 結束前停用分流。成功才回傳 true；取消或失敗則留在 App 裡。
    func restoreBeforeQuit(_ done: @escaping @MainActor (Bool) -> Void) {
        guard let script = AppPaths.script("forticlient-split-tunnel") else {
            alert = "找不到分流腳本，無法停用分流，App 沒有結束。"
            done(false)
            return
        }
        busy = true
        busyText = passwordlessEnabled ? "正在停用分流…" : "結束前停用分流，正在等待管理員密碼…"
        alert = nil
        let configPath = store.configURL.path
        let user = NSUserName()
        AppLog.event("結束前停用分流")
        NSApp.activate()
        Task {
            let result = await executeSplitScript(script: script, command: "off", configPath: configPath, user: user)
            busy = false
            switch result {
            case .success(let output):
                AppLog.event("結束前停用分流 成功\n\(output)")
                setDesired(false)
                writeStatus()
                done(true)
            case .failure(let error):
                AppLog.event("結束前停用分流 失敗\n\(error.logText)")
                alert = "分流沒有停用，App 沒有結束。\(error.message)"
                writeStatus()
                done(false)
            }
        }
    }

    func refreshStats() {
        let store = self.statsStore
        Task {
            let summary = await Task.detached(priority: .utility) {
                store.loadSummary()
            }.value
            statsSummary = summary
        }
    }

    func clearStats() {
        let store = self.statsStore
        Task {
            await Task.detached(priority: .utility) {
                store.clearAll()
            }.value
            statsSummary = store.loadSummary()
        }
    }

    private func pruneStatsIfNeeded() {
        let days = config.statsRetention.rawValue
        guard days > 0 else { return }
        let store = self.statsStore
        Task {
            await Task.detached(priority: .utility) {
                store.pruneOlderThan(days: days)
            }.value
            refreshStats()
        }
    }

    private func recordStats(for snap: RouteSnapshot) {
        let now = Date()
        let isSplit = snap.splitApplied(config: config)
        if snap.vpnUp {
            if vpnConnectedAt == nil { vpnConnectedAt = now }
            if isSplit {
                if splitStartedAt == nil { splitStartedAt = now }
            } else {
                splitStartedAt = nil
            }
        } else {
            vpnConnectedAt = nil
            splitStartedAt = nil
        }
        guard config.statsEnabled else {
            if statsTracker.finishSession(at: now) {
                refreshStats()
            }
            return
        }
        let localIface = snap.defaultInterface.flatMap { NetParse.isPhysical($0) ? $0 : nil }
        let changed = statsTracker.record(
            vpnUp: snap.vpnUp,
            vpnInterface: snap.vpnInterface,
            localInterface: localIface,
            isSplit: isSplit,
            trackTraffic: config.statsTrafficEnabled,
            now: now
        )
        if changed {
            refreshStats()
        }
    }

    func refreshPasswordlessStatus() {
        Task {
            let authorized = await Task.detached(priority: .utility) {
                PasswordlessHelper.isAuthorized()
            }.value
            passwordlessEnabled = authorized
        }
    }

    func togglePasswordless(_ enable: Bool) {
        guard !busy else { return }
        let user = NSUserName()
        let shell: String
        if enable {
            guard let script = AppPaths.script("forticlient-split-tunnel"),
                  let generated = PasswordlessHelper.enableShell(sourceScript: script.path, username: user) else {
                alert = "找不到分流腳本或使用者名稱無效，無法開啟免密碼授權。"
                return
            }
            shell = generated
        } else {
            shell = PasswordlessHelper.disableShell()
        }
        busy = true
        busyText = enable ? "正在設定免密碼授權…" : "正在移除免密碼授權…"
        alert = nil
        passwordlessMessage = ""
        AppLog.event(enable ? "開啟免密碼授權" : "關閉免密碼授權")
        NSApp.activate()
        Task {
            let result = await Task.detached(priority: .utility) {
                PrivilegeRunner.run(command: shell)
            }.value
            busy = false
            switch result {
            case .success:
                let authorized = await Task.detached(priority: .utility) {
                    PasswordlessHelper.isAuthorized()
                }.value
                passwordlessEnabled = authorized
                if enable && !authorized {
                    passwordlessMessage = "授權規則已寫入，但 sudo 仍要求密碼，請檢查系統設定。"
                } else {
                    passwordlessMessage = enable
                        ? "已開啟：之後啟用、停用與結束前還原分流不再詢問密碼。"
                        : "已關閉：之後每次改路由會詢問管理員密碼。"
                }
                AppLog.event("免密碼授權變更完成 enabled=\(authorized)")
            case .failure(let error):
                AppLog.event("免密碼授權變更失敗\n\(error.logText)")
                alert = error.message
            }
        }
    }

    private func executeSplitScript(script: URL, command: String, configPath: String, user: String) async -> Result<String, PrivilegeError> {
        await Task.detached(priority: .utility) {
            if PasswordlessHelper.scriptMatchesBundle(script),
               let result = PasswordlessHelper.runIfAuthorized(command: command, configPath: configPath) {
                return result
            }
            let shell = "SUDO_USER=\(PrivilegeRunner.shQuote(user)) \(PrivilegeRunner.shQuote(script.path)) \(command) --config \(PrivilegeRunner.shQuote(configPath))"
            return PrivilegeRunner.run(command: shell)
        }.value
    }

    private func showDisconnectWarning(wasSplit: Bool) {
        guard !showingDisconnectAlert else { return }
        showingDisconnectAlert = true
        AppLog.event("VPN 已斷線，顯示警告視窗")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSApp.activate()
            let dialog = NSAlert()
            dialog.alertStyle = .warning
            dialog.messageText = "FortiClient VPN 已斷線"
            dialog.informativeText = wasSplit
                ? "VPN 連線已中斷，分流路由已失效。若需要存取公司內網，請重新連上 FortiClient VPN。"
                : "VPN 連線已中斷。若需要存取公司內網，請重新連上 FortiClient VPN。"
            dialog.addButton(withTitle: "確定")
            dialog.runModal()
            self.showingDisconnectAlert = false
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
            return desiredEnabled ? "VPN 未連線。連上後請按「重新套用」。" : "VPN 未連線"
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
