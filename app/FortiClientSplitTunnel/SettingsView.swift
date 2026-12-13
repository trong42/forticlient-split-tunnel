import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "設定"
        window.minSize = NSSize(width: 460, height: 520)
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

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    networkSection
                    targetsSection
                    behaviorSection
                    permissionSection
                    diagnosticsSection
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().opacity(0.6)

            footerBar
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
        }
        .frame(minWidth: 460, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var networkSection: some View {
        sectionCard("分流網路") {
            Text("這些網段走 VPN，其餘流量走家裡的網路。一行一個，例如 192.168.10.0/24。")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextEditor(text: $model.draftCIDRs)
                .font(.system(.body, design: .monospaced))
                .frame(height: 100)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

            ForEach(homeWarnings, id: \.self) { warning in
                Text(warning)
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            Text("10.0.0.0/8 與 172.16.0.0/12 範圍很大。Docker、Tailscale 或其他 VPN 若用到這些網段，流量會走公司 VPN。")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("把 VPN DNS 固定走 VPN", isOn: $model.draftPin)
            Text("公司 DNS 192.168.0.249 / .250 和家裡的 192.168.0.0/24 重疊。打開後，這兩個位址會走 VPN，家裡同號的設備在分流期間連不到。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var targetsSection: some View {
        sectionCard("連線測試目標") {
            Text("一行一個 IP 或 IP:port。有 port 時只測 TCP，不 ping。")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextEditor(text: $model.draftTargets)
                .font(.system(.body, design: .monospaced))
                .frame(height: 68)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
        }
    }

    private var behaviorSection: some View {
        sectionCard("提醒與啟動") {
            Toggle("VPN 連線時打開面板詢問是否啟用分流", isOn: $model.draftAsk)
            Toggle("VPN 斷線時跳出警告視窗", isOn: $model.draftWarnDisconnect)
            Toggle("登入時啟動", isOn: $model.draftLaunch)
            if !model.loginItemMessage.isEmpty {
                Text(model.loginItemMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var permissionSection: some View {
        sectionCard("權限設定") {
            Toggle("啟用與停用分流時免輸入管理員密碼", isOn: Binding(
                get: { model.passwordlessEnabled },
                set: { model.togglePasswordless($0) }
            ))
            .disabled(model.busy)
            Text("開啟時會問最後一次密碼，只授權分流腳本免密碼執行，不會儲存您的密碼。產生診斷 Log 與卸載仍會要求密碼。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.passwordlessMessage.isEmpty {
                Text(model.passwordlessMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var diagnosticsSection: some View {
        sectionCard("診斷與 Log") {
            HStack(spacing: 10) {
                Button {
                    model.diagnose()
                } label: {
                    Label(
                        model.busy && model.busyText.hasPrefix("正在產生") ? "正在產生 Log…" : "產生診斷 Log",
                        systemImage: "stethoscope"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .disabled(model.busy)

                Button {
                    model.openLogFolder()
                } label: {
                    Label("打開 Log 資料夾", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
            }
            if let lastAction = model.lastAction, !lastAction.isEmpty, lastAction.contains("Log") || lastAction.contains("設定") {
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

    private var footerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let formError = model.formError {
                Text(formError)
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            HStack {
                Button("卸載") { model.uninstall() }
                    .foregroundStyle(.red)
                    .disabled(model.busy)

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("版本 \(AppVersion.display)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    if let offer = model.updateOffer {
                        Text("有新版本 \(offer.version)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Button("儲存設定") { model.saveDraft() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
    }

    private func sectionCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        )
    }

    private var homeWarnings: [String] {
        guard case .success(let cidrs) = ConfigText.parseCIDRs(model.draftCIDRs) else { return [] }
        return cidrs.filter { NetParse.cidrContains($0, ip: "192.168.0.1") }.map {
            "\($0) 包含家裡的 192.168.0.0/24，分流後家裡設備會走 VPN。"
        }
    }
}
