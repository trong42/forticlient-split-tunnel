import AppKit
import SwiftUI

struct StatusPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    Image(nsImage: StatusIcon.image(for: model.phase, side: 22))
                    Text(model.headline)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if model.busy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(model.busyText)
                            .font(.callout)
                    }
                }

                if let alert = model.alert, !alert.isEmpty {
                    Text(alert)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let lastAction = model.lastAction, !lastAction.isEmpty {
                    Text(lastAction)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    row("VPN", model.vpnLine)
                    row("預設路由", model.snapshot.defaultDescription)
                    if model.snapshot.fullTunnelHalves {
                        Text("有 0/1 + 128.0/1 全流量路由")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !model.config.internalCidrs.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("內網路由")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(model.config.internalCidrs, id: \.self) { cidr in
                            Text("\(cidr) → \(model.snapshot.cidrInterfaces[cidr] ?? "—")")
                                .font(.system(.caption, design: .monospaced))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("檢查")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if model.health == nil {
                        Text(model.healthRunning ? "檢查中…" : "尚未檢查")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else if let health = model.health {
                        checkRow(title: "外網", ok: health.externalOK, detail: health.externalDetail)
                        if let ip = health.publicIP {
                            Text("對外 IP \(ip)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(health.lines) { line in
                            checkRow(title: line.title, ok: line.ok, detail: line.detail)
                        }
                        if model.healthRunning {
                            Text("正在重新檢查…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !model.snapshot.vpnUp {
                            Text("內網目標會在 VPN 連上後檢查。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                actionButtons

                updateSection

                HStack {
                    Button("設定") { model.openSettings() }
                    Button("關於") { AppDelegate.shared?.showAbout(nil) }
                    Button("打開 log") { model.openLogFolder() }
                    Spacer()
                    Button("結束") { NSApp.terminate(nil) }
                }

                Text(AppLog.statusURL.path)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 360, height: 540)
    }

    @ViewBuilder
    private var updateSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let offer = model.updateOffer {
                Text("有新版本 \(offer.version)")
                    .font(.callout)
                Button("下載並安裝") { model.downloadUpdate() }
                    .disabled(model.busy)
                Text("安裝時會關閉這個 App，裝好後自動重新打開。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button(model.updateChecking ? "正在檢查更新…" : "檢查更新") {
                model.checkForUpdate(interactive: true)
            }
            .disabled(model.updateChecking || model.busy)
            .font(.callout)
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch model.phase {
            case .vpnDown:
                Button("啟用分流") { model.enableSplit() }
                    .disabled(true)
                if model.desiredEnabled {
                    Button("停止自動重套") { model.stopAutoReapply() }
                        .disabled(model.busy)
                }
            case .fullTunnel:
                Button("啟用分流") { model.enableSplit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy)
            case .needsReapply:
                Button("重新套用") { model.reapply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy)
                Button("停止自動重套") { model.stopAutoReapply() }
                    .disabled(model.busy)
            case .healthy:
                Button("停用分流") { model.disableSplit() }
                    .disabled(model.busy)
            case .checkFailed:
                Button("重新套用") { model.reapply() }
                    .disabled(model.busy)
                Button("停用分流") { model.disableSplit() }
                    .disabled(model.busy)
            }
            HStack {
                Button("立即檢查") { model.checkNow() }
                    .disabled(model.busy)
                Button("產生診斷 log") { model.diagnose() }
                    .disabled(model.busy)
            }
        }
        .buttonStyle(.bordered)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        }
        .font(.callout)
    }

    private func checkRow(title: String, ok: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Color.green : Color.red)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }
}
