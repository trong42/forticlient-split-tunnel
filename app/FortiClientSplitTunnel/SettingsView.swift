import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 560),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "設定"
        window.minSize = NSSize(width: 640, height: 480)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(model: AppModel) {
        model.beginEditing()
        let view = SettingsView(model: model)
            .preferredColorScheme(.dark)
        window?.contentViewController = NSHostingController(rootView: view)
        window?.center()
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case general
    case notifications
    case splitNetwork
    case testTargets
    case permissions
    case diagnostics
    case about

    var id: String { rawValue }

    var group: String {
        switch self {
        case .general, .notifications:
            return "基本功能"
        case .splitNetwork, .testTargets, .permissions:
            return "網路與權限"
        case .diagnostics, .about:
            return "App"
        }
    }

    var title: String {
        switch self {
        case .general: return "通用"
        case .notifications: return "提醒與警告"
        case .splitNetwork: return "分流網路"
        case .testTargets: return "連線測試"
        case .permissions: return "管理員權限"
        case .diagnostics: return "診斷與 Log"
        case .about: return "關於與卸載"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .notifications: return "bell.badge"
        case .splitNetwork: return "arrow.triangle.branch"
        case .testTargets: return "checkmark.shield"
        case .permissions: return "lock.shield"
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
        case .diagnostics: return Color(red: 0.32, green: 0.68, blue: 1.0)
        case .about: return Color(red: 0.58, green: 0.62, blue: 0.70)
        }
    }

    var keywords: String {
        switch self {
        case .general: return "通用 登入 啟動 開機 更新 版本"
        case .notifications: return "提醒 警告 連線 斷線 彈窗 詢問"
        case .splitNetwork: return "分流 網路 網段 CIDR DNS 內網"
        case .testTargets: return "測試 目標 IP port TCP ping"
        case .permissions: return "權限 密碼 root sudo 免密碼"
        case .diagnostics: return "診斷 Log 紀錄 資料夾 除錯"
        case .about: return "關於 版本 卸載 移除 GitHub 作者"
        }
    }
}

private final class SettingsNavState: ObservableObject {
    @Published var selected: SettingsCategory = .general
    @Published var query = ""
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var nav = SettingsNavState()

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
            sidebar
            Divider().opacity(0.45)
            detailArea
        }
        .frame(minWidth: 640, minHeight: 480)
        .background(Color(red: 0.11, green: 0.12, blue: 0.14))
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
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        .background(Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.92))
    }

    private func sidebarRow(_ item: SettingsCategory) -> some View {
        let active = nav.selected == item
        return Button {
            nav.selected = item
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
                actionRow(
                    symbol: "arrow.triangle.2.circlepath",
                    color: .cyan,
                    title: "自動檢查更新",
                    subtitle: "啟動時與每小時會在背景檢查 GitHub Releases；發現新版時才提示。",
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
                        subtitle: "目前版本為 \(AppVersion.marketing)。",
                        buttonTitle: "下載並安裝",
                        disabled: model.busy
                    ) {
                        model.downloadUpdate()
                    }
                } else if let note = model.updateNote {
                    Divider().opacity(0.35).padding(.leading, 38)
                    Text("更新狀態：\(note)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
            }
        }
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
        }
    }

    private var splitNetworkPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    rowHeader(
                        symbol: "network",
                        color: .teal,
                        title: "內網網段（CIDR）",
                        subtitle: "這些網段走公司 VPN，其餘流量走家裡網路。一行一個，例如 192.168.10.0/24。"
                    )
                    TextEditor(text: $model.draftCIDRs)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: 110)
                        .padding(6)
                        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 1))

                    ForEach(homeWarnings, id: \.self) { warning in
                        Text(warning)
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }

                    Text("10.0.0.0/8 與 172.16.0.0/12 範圍很大。Docker、Tailscale 或其他 VPN 若用到這些網段，流量會走公司 VPN。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                    .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12), lineWidth: 1))
            }
            .padding(14)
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
        VStack(alignment: .leading, spacing: 14) {
            settingsCard {
                actionRow(
                    symbol: "info.circle.fill",
                    color: .gray,
                    title: "關於 FortiClient 分流",
                    subtitle: "版本 \(AppVersion.display) · © 2026 Ting Rong（MIT License）",
                    buttonTitle: "打開關於視窗",
                    disabled: false
                ) {
                    AppDelegate.shared?.showAbout(nil)
                }
                Divider().opacity(0.35).padding(.leading, 38)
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

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            if let formError = model.formError {
                Text(formError)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else {
                Text("版本 \(AppVersion.display)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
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
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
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
