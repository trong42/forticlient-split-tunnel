import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
                Text("內網網段")
                    .font(.headline)
                Text("這些網段走 VPN，其餘流量走家裡的網路。一行一個，例如 192.168.10.0/24。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextEditor(text: $model.draftCIDRs)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 110)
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

                Text("測試目標")
                    .font(.headline)
                Text("一行一個 IP 或 IP:port。有 port 時只測 TCP，不 ping。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextEditor(text: $model.draftTargets)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 70)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

                Toggle("VPN 連線時打開面板詢問是否啟用分流", isOn: $model.draftAsk)
                Toggle("VPN 斷線時跳出警告視窗", isOn: $model.draftWarnDisconnect)
                Toggle("登入時啟動", isOn: $model.draftLaunch)
                if !model.loginItemMessage.isEmpty {
                    Text(model.loginItemMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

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

                if let formError = model.formError {
                    Text(formError)
                        .foregroundStyle(.red)
                        .font(.callout)
                }

                HStack {
                    Button("儲存") { model.saveDraft() }
                        .keyboardShortcut(.defaultAction)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("版本 \(AppVersion.display)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        if let offer = model.updateOffer {
                            Text("有新版本 \(offer.version)，請按下方的更新按鈕。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button("卸載") { model.uninstall() }
                    .foregroundStyle(.red)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var homeWarnings: [String] {
        guard case .success(let cidrs) = ConfigText.parseCIDRs(model.draftCIDRs) else { return [] }
        return cidrs.filter { NetParse.cidrContains($0, ip: "192.168.0.1") }.map {
            "\($0) 包含家裡的 192.168.0.0/24，分流後家裡設備會走 VPN。"
        }
    }
}
