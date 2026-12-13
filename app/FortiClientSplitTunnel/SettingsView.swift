import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private let nav = SettingsNavState()
    private weak var currentModel: AppModel?
    private var bypassUnsavedGuard = false

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "設定"
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 660, height: 500)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        if !window.setFrameUsingName("FortiClientSplitTunnelSettingsWindow") {
            window.center()
        }
        window.setFrameAutosaveName("FortiClientSplitTunnelSettingsWindow")
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyAppearance(_ appearance: NSAppearance?) {
        window?.appearance = appearance
    }

    func show(model: AppModel, category: SettingsCategory = .general) {
        currentModel = model
        if window?.isVisible != true {
            model.beginEditing()
        }
        nav.navigate(to: category)
        let savedSize = window?.frame.size
        let view = SettingsView(model: model, nav: nav)
        window?.contentViewController = NSHostingController(rootView: view)
        if let savedSize, let window {
            var frame = window.frame
            frame.size = savedSize
            window.setFrame(frame, display: false)
        }
        // 開啟設定視窗時暫時在 Dock 顯示 App 圖示，方便切換視窗。
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // 關閉設定視窗後切回純狀態列模式，保持 Dock 乾淨。
        DispatchQueue.main.async {
            if self.window?.isVisible != true {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func requestClose() {
        guard let window else { return }
        if windowShouldClose(window) {
            bypassUnsavedGuard = true
            window.close()
            bypassUnsavedGuard = false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if bypassUnsavedGuard { return true }
        guard let model = currentModel, model.hasUnsavedChanges else { return true }

        NSApp.activate()
        let dialog = NSAlert()
        dialog.alertStyle = .warning
        dialog.messageText = "尚有未儲存的設定變更"
        dialog.informativeText = "關閉前要先儲存變更嗎？"
        dialog.addButton(withTitle: "儲存並關閉")
        dialog.addButton(withTitle: "放棄變更")
        dialog.addButton(withTitle: "繼續編輯")
        dialog.buttons[1].hasDestructiveAction = true

        switch dialog.runModal() {
        case .alertFirstButtonReturn:
            model.saveDraft()
            return model.formError == nil
        case .alertSecondButtonReturn:
            model.discardDraft()
            return true
        default:
            return false
        }
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general
    case notifications
    case splitNetwork
    case testTargets
    case permissions
    case shortcuts
    case stats
    case diagnostics
    case about

    var id: String { rawValue }

    var group: String {
        switch self {
        case .general, .notifications:
            return "基本功能"
        case .splitNetwork, .testTargets, .permissions:
            return "網路與權限"
        case .shortcuts, .stats, .diagnostics, .about:
            return "App"
        }
    }

    var title: String {
        switch self {
        case .general: return "通用"
        case .notifications: return "提醒與保護"
        case .splitNetwork: return "分流網路"
        case .testTargets: return "連線測試"
        case .permissions: return "管理員權限"
        case .shortcuts: return "鍵盤快速鍵"
        case .stats: return "統計"
        case .diagnostics: return "診斷與 Log"
        case .about: return "關於"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .notifications: return "bell.badge"
        case .splitNetwork: return "arrow.triangle.branch"
        case .testTargets: return "checkmark.shield"
        case .permissions: return "lock.shield"
        case .shortcuts: return "command"
        case .stats: return "chart.bar"
        case .diagnostics: return "stethoscope"
        case .about: return "info.circle"
        }
    }

    var iconColor: Color {
        switch self {
        case .general: return Color(red: 0.22, green: 0.54, blue: 1.0)
        case .notifications: return Color(red: 1.0, green: 0.56, blue: 0.12)
        case .splitNetwork: return Color(red: 0.0, green: 0.76, blue: 0.68)
        case .testTargets: return Color(red: 0.22, green: 0.78, blue: 0.36)
        case .permissions: return Color(red: 0.56, green: 0.44, blue: 1.0)
        case .shortcuts: return Color(red: 0.96, green: 0.38, blue: 0.62)
        case .stats: return Color(red: 0.18, green: 0.76, blue: 0.48)
        case .diagnostics: return Color(red: 0.32, green: 0.68, blue: 1.0)
        case .about: return Color(red: 0.58, green: 0.62, blue: 0.70)
        }
    }

    var keywords: String {
        switch self {
        case .general: return "通用 登入 啟動 開機 更新 外觀 深色 淺色 系統 頻率"
        case .notifications: return "提醒 警告 連線 斷線 彈窗 詢問 結束 保護 關閉"
        case .splitNetwork: return "分流 網路 網段 CIDR DNS 內網 預設 重設"
        case .testTargets: return "測試 目標 IP port TCP ping 頻率 間隔 檢查"
        case .permissions: return "權限 密碼 root sudo 免密碼"
        case .shortcuts: return "快速鍵 快捷鍵 熱鍵 鍵盤 hotkey"
        case .stats: return "統計 流量 SQLite 保留 天數 資料庫 清除"
        case .diagnostics: return "診斷 Log 紀錄 資料夾 除錯"
        case .about: return "關於 版本 卸載 移除 GitHub 作者"
        }
    }
}

final class SettingsNavState: ObservableObject {
    @Published var selected: SettingsCategory = .general
    @Published var query = ""
    @Published var showSidebar = true
    @Published var showLicense = false
    @Published private(set) var history: [SettingsCategory] = [.general]
    @Published private(set) var historyIndex = 0

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }

    func navigate(to category: SettingsCategory) {
        guard category != selected else { return }
        if historyIndex < history.count - 1 {
            history.removeSubrange((historyIndex + 1)...)
        }
        history.append(category)
        historyIndex = history.count - 1
        selected = category
    }

    func goBack() {
        guard canGoBack else { return }
        historyIndex -= 1
        selected = history[historyIndex]
    }

    func goForward() {
        guard canGoForward else { return }
        historyIndex += 1
        selected = history[historyIndex]
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var nav: SettingsNavState

    private let groups = ["基本功能", "網路與權限", "App"]

    private var filteredCategories: [SettingsCategory] {
        let q = nav.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return SettingsCategory.allCases }
        return SettingsCategory.allCases.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.keywords.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if nav.showSidebar {
                sidebar
                    .transition(.move(edge: .leading))
                Divider().opacity(0.45)
            }
            detailArea
        }
        .frame(minWidth: 660, minHeight: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.easeInOut(duration: 0.18), value: nav.showSidebar)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 2) {
                    Button {
                        nav.showSidebar.toggle()
                    } label: {
                        Image(systemName: "sidebar.leading")
                    }
                    .help(nav.showSidebar ? "隱藏側邊欄" : "顯示側邊欄")

                    Button {
                        nav.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!nav.canGoBack)
                    .help("上一頁")

                    Button {
                        nav.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!nav.canGoForward)
                    .help("下一頁")
                }
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                TextField("搜尋設定", text: $nav.query)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !nav.query.isEmpty {
                    Button {
                        nav.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groups, id: \.self) { group in
                        let items = filteredCategories.filter { $0.group == group }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 3)

                                ForEach(items) { item in
                                    sidebarRow(item)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
        }
        .frame(width: 210)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    private func sidebarRow(_ item: SettingsCategory) -> some View {
        let active = nav.selected == item
        return Button {
            nav.navigate(to: item)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(active ? .white : item.iconColor)
                    .frame(width: 20, height: 20)
                Text(item.title)
                    .font(.callout)
                    .foregroundStyle(active ? .white : .primary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(active ? Color(red: 0.04, green: 0.48, blue: 1.0) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var detailArea: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(nav.selected.title)
                        .font(.title2.weight(.bold))
                        .padding(.bottom, 2)

                    switch nav.selected {
                    case .general:
                        generalPane
                    case .notifications:
                        notificationsPane
                    case .splitNetwork:
                        splitNetworkPane
                    case .testTargets:
                        testTargetsPane
                    case .permissions:
                        permissionsPane
                    case .shortcuts:
                        shortcutsPane
                    case .stats:
                        statsPane
                    case .diagnostics:
                        diagnosticsPane
                    case .about:
                        aboutPane
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().opacity(0.45)
            bottomBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Panes

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                toggleRow(
                    symbol: "power",
                    color: .blue,
                    title: "登入時啟動",
                    subtitle: "每次開機登入 macOS 時自動在選單列執行。",
                    isOn: $model.draftLaunch
                )
                if !model.loginItemMessage.isEmpty {
                    Divider().opacity(0.35).padding(.leading, 38)
                    Text(model.loginItemMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            }

            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("外觀")
                        .font(.body.weight(.medium))
                    HStack(spacing: 12) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            appearancePreviewCard(mode)
                        }
                    }
                    Text("僅影響 FortiClient 分流自己的視窗與面板，不影響整台 Mac。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
            }

            settingsCard {
                pickerRow(
                    symbol: "clock.arrow.circlepath",
                    color: .cyan,
                    title: "自動檢查更新頻率",
                    subtitle: "在背景檢查 GitHub Releases；發現新版時會在選單列提示。",
                    selection: $model.draftUpdateFrequency
                ) {
                    ForEach(UpdateFrequency.allCases) { freq in
                        Text(freq.title).tag(freq)
                    }
                }
                Divider().opacity(0.35).padding(.leading, 38)
                actionRow(
                    symbol: "arrow.triangle.2.circlepath",
                    color: .cyan,
                    title: "手動檢查更新",
                    subtitle: model.updateNote ?? "目前版本：\(AppVersion.marketing)",
                    buttonTitle: model.updateChecking ? "檢查中…" : "立即檢查",
                    disabled: model.updateChecking || model.busy
                ) {
                    model.checkForUpdate(interactive: true)
                }
                if let offer = model.updateOffer {
                    Divider().opacity(0.35).padding(.leading, 38)
                    actionRow(
                        symbol: "arrow.down.circle.fill",
                        color: .orange,
                        title: "有新版本 \(offer.version)",
                        subtitle: "點右側按鈕立即下載並打開安裝程式。",
                        buttonTitle: "下載並安裝",
                        disabled: model.busy
                    ) {
                        model.downloadUpdate()
                    }
                }
            }
        }
    }

    private func appearancePreviewCard(_ mode: AppAppearanceMode) -> some View {
        let selected = model.draftAppearance == mode
        return Button {
            model.draftAppearance = mode
            model.onAppearanceChanged?(mode)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if mode == .system {
                        HStack(spacing: 0) {
                            Color(red: 0.92, green: 0.93, blue: 0.96)
                            Color(red: 0.14, green: 0.15, blue: 0.18)
                        }
                    } else if mode == .light {
                        Color(red: 0.92, green: 0.93, blue: 0.96)
                    } else {
                        Color(red: 0.14, green: 0.15, blue: 0.18)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 3) {
                            Circle().fill(Color.red.opacity(0.85)).frame(width: 5, height: 5)
                            Circle().fill(Color.orange.opacity(0.85)).frame(width: 5, height: 5)
                            Circle().fill(Color.green.opacity(0.85)).frame(width: 5, height: 5)
                            Spacer()
                        }
                        RoundedRectangle(cornerRadius: 2).fill(Color.gray.opacity(0.35)).frame(width: 44, height: 5)
                        RoundedRectangle(cornerRadius: 2).fill(Color.gray.opacity(0.25)).frame(width: 62, height: 5)
                    }
                    .padding(7)
                }
                .frame(width: 96, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(selected ? Color(red: 0.04, green: 0.48, blue: 1.0) : Color.primary.opacity(0.15), lineWidth: selected ? 2.5 : 1)
                )

                Text(mode.title)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color(red: 0.25, green: 0.62, blue: 1.0) : .secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private var notificationsPane: some View {
        settingsCard {
            toggleRow(
                symbol: "rectangle.and.hand.point.up.left",
                color: .orange,
                title: "VPN 連線時打開面板詢問是否啟用分流",
                subtitle: "偵測到 FortiClient 連上且尚未分流時，自動展開選單列面板提示。",
                isOn: $model.draftAsk
            )
            Divider().opacity(0.35).padding(.leading, 38)
            toggleRow(
                symbol: "exclamationmark.triangle",
                color: .red,
                title: "VPN 斷線時跳出警告視窗",
                subtitle: "當原本已連線的 VPN 突然中斷時跳出系統警告，避免未察覺斷線。",
                isOn: $model.draftWarnDisconnect
            )
            Divider().opacity(0.35).padding(.leading, 38)
            toggleRow(
                symbol: "shield.lefthalf.filled",
                color: .blue,
                title: "結束 App 前自動停用分流",
                subtitle: "離開 App 時若分流仍在運作，會先將一般上網還原為全流量再結束。",
                isOn: $model.draftRestoreOnQuit
            )
        }
    }

    private var splitNetworkPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                toggleRow(
                    symbol: "square.stack.3d.up",
                    color: .teal,
                    title: "包含 10.0.0.0/8 私有網段",
                    subtitle: "快速加入或移除整個 10.x 內網區段（注意 Docker/Tailscale 可能使用）。",
                    isOn: Binding(
                        get: { model.hasDraftCIDR("10.0.0.0/8") },
                        set: { model.setDraftCIDR("10.0.0.0/8", enabled: $0) }
                    )
                )
                Divider().opacity(0.35).padding(.leading, 38)
                toggleRow(
                    symbol: "square.stack.3d.up",
                    color: .teal,
                    title: "包含 172.16.0.0/12 私有網段",
                    subtitle: "快速加入或移除 172.16–172.31 內網區段。",
                    isOn: Binding(
                        get: { model.hasDraftCIDR("172.16.0.0/12") },
                        set: { model.setDraftCIDR("172.16.0.0/12", enabled: $0) }
                    )
                )
            }

            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        rowHeader(
                            symbol: "network",
                            color: .teal,
                            title: "內網網段（CIDR）",
                            subtitle: "這些網段走公司 VPN，其餘流量走家裡網路。一行一個。"
                        )
                        Spacer()
                        Button("恢復預設網段") {
                            model.resetDefaultCIDRs()
                        }
                        .buttonStyle(.bordered)
                    }
                    TextEditor(text: $model.draftCIDRs)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: 110)
                        .padding(6)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.14), lineWidth: 1))

                    ForEach(homeWarnings, id: \.self) { warning in
                        Text(warning)
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(14)

                Divider().opacity(0.35).padding(.leading, 38)

                toggleRow(
                    symbol: "server.rack",
                    color: .blue,
                    title: "把 VPN DNS 固定走 VPN",
                    subtitle: "公司 DNS 192.168.0.249 / .250 和家裡的 192.168.0.0/24 重疊。打開後這兩個位址會走 VPN，分流期間家裡同號設備連不到。",
                    isOn: $model.draftPin
                )
            }
        }
    }

    private var testTargetsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    rowHeader(
                        symbol: "dot.radiowaves.left.and.right",
                        color: .green,
                        title: "內網測試目標",
                        subtitle: "一行一個 IP 或 IP:port（例如 192.168.10.69:5938）。有指定 port 時只測 TCP，不發送 ping。"
                    )
                    TextEditor(text: $model.draftTargets)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: 90)
                        .padding(6)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.14), lineWidth: 1))
                }
                .padding(14)
            }

            settingsCard {
                pickerRow(
                    symbol: "timer",
                    color: .blue,
                    title: "路由狀態偵測頻率",
                    subtitle: "每隔幾秒掃描一次路由表與 VPN 連線狀態。",
                    selection: $model.draftPollInterval
                ) {
                    Text("每 3 秒").tag(3)
                    Text("每 5 秒（預設）").tag(5)
                    Text("每 10 秒（省電）").tag(10)
                }
                Divider().opacity(0.35).padding(.leading, 38)
                pickerRow(
                    symbol: "heart.text.square",
                    color: .green,
                    title: "連線健康檢查間隔",
                    subtitle: "背景測試外網、DNS 與內網目標的間隔時間。",
                    selection: $model.draftHealthInterval
                ) {
                    Text("每 15 秒").tag(15)
                    Text("每 30 秒（預設）").tag(30)
                    Text("每 60 秒").tag(60)
                }
            }
        }
    }

    private var permissionsPane: some View {
        settingsCard {
            toggleRow(
                symbol: "key.fill",
                color: .purple,
                title: "啟用與停用分流時免輸入管理員密碼",
                subtitle: "開啟時會要求最後一次密碼，將分流腳本安裝到受系統保護的位置並寫入 sudoers 規則，不會儲存您的密碼。",
                isOn: Binding(
                    get: { model.passwordlessEnabled },
                    set: { model.togglePasswordless($0) }
                )
            )
            .disabled(model.busy)

            if !model.passwordlessMessage.isEmpty {
                Divider().opacity(0.35).padding(.leading, 38)
                Text(model.passwordlessMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }
        }
    }

    private var shortcutsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                toggleRow(
                    symbol: "arrow.triangle.swap",
                    color: .pink,
                    title: "啟用「切換分流」全域快速鍵",
                    subtitle: "在任何 App 中按快速鍵就能啟用或停用分流（無需額外輔助使用權限）。",
                    isOn: $model.draftToggleSplitHotKey.enabled
                )
                Divider().opacity(0.35).padding(.leading, 38)
                hotKeyRow(
                    title: "切換分流快速鍵",
                    binding: $model.draftToggleSplitHotKey,
                    defaultBinding: .defaultToggleSplit
                )
            }

            settingsCard {
                toggleRow(
                    symbol: "menubar.rectangle",
                    color: .blue,
                    title: "啟用「打開／收合面板」全域快速鍵",
                    subtitle: "在任何畫面一鍵叫出或關閉選單列面板。",
                    isOn: $model.draftTogglePopoverHotKey.enabled
                )
                Divider().opacity(0.35).padding(.leading, 38)
                hotKeyRow(
                    title: "打開面板快速鍵",
                    binding: $model.draftTogglePopoverHotKey,
                    defaultBinding: .defaultTogglePopover
                )
            }

            Text("點擊快速鍵按鈕後直接按下包含 ⌘、⌥ 或 ⌃ 的組合鍵即可錄製，按 Esc 取消。記得按右下角「儲存設定」生效。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func hotKeyRow(
        title: String,
        binding: Binding<HotKeyBinding>,
        defaultBinding: HotKeyBinding
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .padding(.leading, 38)
            Spacer()
            HotKeyRecorderButton(binding: binding)
            Button("重設") {
                var next = defaultBinding
                next.enabled = binding.wrappedValue.enabled
                binding.wrappedValue = next
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(14)
    }

    private var statsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                toggleRow(
                    symbol: "chart.bar.fill",
                    color: .green,
                    title: "記錄 VPN 連線統計",
                    subtitle: "自動記錄每次 VPN 上線時間、下線時間與分流運作比例。",
                    isOn: $model.draftStatsEnabled
                )
                Divider().opacity(0.35).padding(.leading, 38)
                toggleRow(
                    symbol: "arrow.up.arrow.down.circle",
                    color: .blue,
                    title: "記錄介面流量（VPN / 本機）",
                    subtitle: "連線期間統計 utun 與實體網卡的上下行位元組數。",
                    isOn: $model.draftStatsTraffic
                )
                .disabled(!model.draftStatsEnabled)
                Divider().opacity(0.35).padding(.leading, 38)
                pickerRow(
                    symbol: "calendar.badge.clock",
                    color: .teal,
                    title: "資料保留期間",
                    subtitle: "自動清理超過期限的歷史紀錄，避免資料庫累積過大。",
                    selection: $model.draftStatsRetention
                ) {
                    ForEach(StatsRetention.allCases) { retention in
                        Text(retention.title).tag(retention)
                    }
                }
            }

            settingsCard {
                actionRow(
                    symbol: "cylinder.split.1x2",
                    color: .cyan,
                    title: "打開統計資料庫位置",
                    subtitle: model.statsStore.dbURL.path,
                    buttonTitle: "在 Finder 顯示",
                    disabled: false
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([model.statsStore.dbURL])
                }
                Divider().opacity(0.35).padding(.leading, 38)
                actionRow(
                    symbol: "trash",
                    color: .red,
                    title: "清除所有統計紀錄",
                    subtitle: "刪除目前儲存的所有歷史 VPN 連線時長與流量統計。",
                    buttonTitle: "清除紀錄…",
                    destructive: true,
                    disabled: false
                ) {
                    confirmClearStats()
                }
            }
        }
    }

    private func confirmClearStats() {
        NSApp.activate()
        let dialog = NSAlert()
        dialog.alertStyle = .warning
        dialog.messageText = "要清除所有統計紀錄嗎？"
        dialog.informativeText = "這會刪除歷史的 VPN 連線時長與流量統計，無法復原。"
        dialog.addButton(withTitle: "清除")
        dialog.addButton(withTitle: "取消")
        dialog.buttons.first?.hasDestructiveAction = true
        if dialog.runModal() == .alertFirstButtonReturn {
            model.clearStats()
        }
    }

    private var diagnosticsPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                actionRow(
                    symbol: "stethoscope",
                    color: .blue,
                    title: "產生診斷 Log",
                    subtitle: "離線收集路由表、DNS 與連線檢查結果（需要管理員密碼）。",
                    buttonTitle: model.busy && model.busyText.hasPrefix("正在產生") ? "產生中…" : "立即產生",
                    disabled: model.busy
                ) {
                    model.diagnose()
                }
                Divider().opacity(0.35).padding(.leading, 38)
                actionRow(
                    symbol: "folder",
                    color: .cyan,
                    title: "打開 Log 資料夾",
                    subtitle: "在 Finder 開啟事件紀錄與診斷報告資料夾。",
                    buttonTitle: "在 Finder 打開",
                    disabled: false
                ) {
                    model.openLogFolder()
                }
            }

            if let lastAction = model.lastAction, !lastAction.isEmpty {
                Text(lastAction)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let alert = model.alert, !alert.isEmpty {
                Text(alert)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var aboutPane: some View {
        let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "FortiClient 分流"
        let repoURL = URL(string: "https://github.com/trong42/forticlient-split-tunnel")!
        let releasesURL = URL(string: "https://github.com/trong42/forticlient-split-tunnel/releases")!
        let mailURL = URL(string: "mailto:trong42@gmail.com")!

        return VStack(alignment: .leading, spacing: 16) {
            settingsCard {
                VStack(spacing: 10) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 72, height: 72)
                    }
                    Text(displayName)
                        .font(.title2.weight(.bold))
                    Text("版本 \(AppVersion.marketing)（Build \(AppVersion.build)）")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("讓公司內網流量走 FortiClient VPN，\n一般上網走這台 Mac 自己的網路。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        Button("打開設定檔") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.store.configURL])
                        }
                        .buttonStyle(.bordered)

                        Button("打開 Log 資料夾") {
                            model.openLogFolder()
                        }
                        .buttonStyle(.bordered)

                        Button("在 GitHub 上查看") {
                            NSWorkspace.shared.open(repoURL)
                        }
                        .buttonStyle(.bordered)

                        Button("版本更新紀錄") {
                            NSWorkspace.shared.open(releasesURL)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 4)

                    HStack(spacing: 6) {
                        Text("© 2026 Ting Rong · MIT License")
                        Text("·")
                        Link("trong42@gmail.com", destination: mailURL)
                    }
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .padding(.horizontal, 16)
            }

            Text("更新")
                .font(.headline)

            settingsCard {
                VStack(alignment: .leading, spacing: 0) {
                    pickerRow(
                        symbol: "clock.arrow.circlepath",
                        color: .cyan,
                        title: "自動檢查更新",
                        subtitle: "在背景定期檢查 GitHub Releases；發現新版時會在選單列提示。",
                        selection: $model.draftUpdateFrequency
                    ) {
                        ForEach(UpdateFrequency.allCases) { freq in
                            Text(freq.title).tag(freq)
                        }
                    }

                    Divider().opacity(0.35).padding(.leading, 14)

                    VStack(alignment: .leading, spacing: 10) {
                        if let offer = model.updateOffer {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundStyle(.orange)
                                Text("發現新版本 \(offer.version)（目前為 \(AppVersion.marketing)）")
                                    .font(.callout)
                            }
                            HStack(spacing: 10) {
                                Button("下載並安裝 \(offer.version)") {
                                    model.downloadUpdate()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(model.busy)
                                Button(model.updateChecking ? "檢查中…" : "重新檢查") {
                                    model.checkForUpdate(interactive: true)
                                }
                                .buttonStyle(.bordered)
                                .disabled(model.updateChecking || model.busy)
                            }
                            if let progress = model.updateProgress {
                                VStack(alignment: .leading, spacing: 4) {
                                    ProgressView(value: progress)
                                        .progressViewStyle(.linear)
                                    Text("正在下載安裝檔… \(Int((progress * 100).rounded()))%")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                .padding(.top, 2)
                            }
                        } else {
                            HStack(spacing: 6) {
                                Image(systemName: model.updateNote == "檢查失敗" ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                    .foregroundStyle(model.updateNote == "檢查失敗" ? .orange : .green)
                                Text(model.updateNote == "檢查失敗" ? "檢查更新失敗，請稍後再試。" : "你已是最新版本。")
                                    .font(.callout)
                            }
                            Button(model.updateChecking ? "檢查中…" : "立即檢查") {
                                model.checkForUpdate(interactive: true)
                            }
                            .buttonStyle(.bordered)
                            .disabled(model.updateChecking || model.busy)
                        }

                        if let lastCheck = model.lastUpdateCheck {
                            Text("上次檢查：\(Self.checkTimeFormatter.string(from: lastCheck))")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(14)
                }
            }

            Text("選單列狀態圖例")
                .font(.headline)

            settingsCard {
                VStack(alignment: .leading, spacing: 8) {
                    legendRow(StatusIcon.color(for: .vpnDown), "灰點", "VPN 未連線")
                    legendRow(StatusIcon.color(for: .fullTunnel), "橘點", "VPN 已連，一般上網仍走公司隧道")
                    legendRow(StatusIcon.color(for: .healthy), "綠點", "分流運作中")
                    legendRow(StatusIcon.color(for: .needsReapply), "紅點", "路由被改回或檢查失敗")
                }
                .padding(14)
            }

            Text("授權條款與開源聲明（Licenses）")
                .font(.headline)

            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        rowHeader(
                            symbol: "doc.plaintext",
                            color: .gray,
                            title: "本應用程式授權：MIT License",
                            subtitle: "Copyright (c) 2026 Ting Rong"
                        )
                        Spacer()
                        Button(nav.showLicense ? "收起全文" : "檢視全文") {
                            nav.showLicense.toggle()
                        }
                        .buttonStyle(.bordered)
                    }

                    if nav.showLicense {
                        Divider().opacity(0.35)
                        Text(Self.licenseNoticeText)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(14)

                Divider().opacity(0.35).padding(.leading, 38)

                VStack(alignment: .leading, spacing: 8) {
                    rowHeader(
                        symbol: "shippingbox",
                        color: .teal,
                        title: "第三方開源軟體揭露（Open Source Notices）",
                        subtitle: "本 App 未嵌入任何第三方開源套件，僅連結 macOS 系統內建元件。"
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        openSourceRow(
                            name: "SQLite (libsqlite3)",
                            license: "Public Domain（公有領域）",
                            note: "macOS 系統內建函式庫，用於本機統計資料庫儲存。"
                        )
                        openSourceRow(
                            name: "Apple macOS System Frameworks",
                            license: "Apple SDK / macOS 內建元件",
                            note: "AppKit、SwiftUI、Foundation、ServiceManagement、Carbon。"
                        )
                    }
                    .padding(.leading, 38)
                }
                .padding(14)
            }

            settingsCard {
                actionRow(
                    symbol: "trash",
                    color: .red,
                    title: "卸載 FortiClient 分流",
                    subtitle: "還原路由、移除登入項目與免密碼規則，並刪除個人應用程式資料夾裡的 App。",
                    buttonTitle: "卸載…",
                    destructive: true,
                    disabled: model.busy
                ) {
                    model.uninstall()
                }
            }
        }
    }

    private func openSourceRow(name: String, license: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name)
                    .font(.callout.weight(.medium))
                Spacer()
                Text(license)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(note)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
    }

    private func legendRow(_ nsColor: NSColor, _ name: String, _ desc: String) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(nsColor: nsColor))
                .frame(width: 9, height: 9)
                .overlay(Circle().stroke(Color.primary.opacity(0.35), lineWidth: 1))
            Text(name)
                .font(.callout.weight(.medium))
                .frame(width: 36, alignment: .leading)
            Text(desc)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private static let checkTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private static let licenseNoticeText = """
    MIT License

    Copyright (c) 2026 Ting Rong

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if let formError = model.formError {
                Text(formError)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if model.hasUnsavedChanges {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                    Text("尚有未儲存的變更")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } else {
                Text("版本 \(AppVersion.display)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button("關閉") {
                SettingsWindowController.shared.requestClose()
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)

            Button("儲存設定") {
                model.saveDraft()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("s", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Card Building Blocks

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private func rowHeader(symbol: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func toggleRow(
        symbol: String,
        color: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            rowHeader(symbol: symbol, color: color, title: title, subtitle: subtitle)
            Spacer(minLength: 12)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .padding(14)
    }

    private func pickerRow<SelectionValue: Hashable, Content: View>(
        symbol: String,
        color: Color,
        title: String,
        subtitle: String,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            rowHeader(symbol: symbol, color: color, title: title, subtitle: subtitle)
            Spacer(minLength: 12)
            Picker("", selection: selection) {
                content()
            }
            .labelsHidden()
            .frame(width: 150)
        }
        .padding(14)
    }

    private func actionRow(
        symbol: String,
        color: Color,
        title: String,
        subtitle: String,
        buttonTitle: String,
        destructive: Bool = false,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            rowHeader(symbol: symbol, color: color, title: title, subtitle: subtitle)
            Spacer(minLength: 12)
            Button(buttonTitle, action: action)
                .buttonStyle(.bordered)
                .foregroundStyle(destructive ? .red : .primary)
                .disabled(disabled)
        }
        .padding(14)
    }

    private var homeWarnings: [String] {
        guard case .success(let cidrs) = ConfigText.parseCIDRs(model.draftCIDRs) else { return [] }
        return cidrs.filter { NetParse.cidrContains($0, ip: "192.168.0.1") }.map {
            "\($0) 包含家裡的 192.168.0.0/24，分流後家裡設備會走 VPN。"
        }
    }
}
