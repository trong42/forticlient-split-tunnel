import AppKit
import SwiftUI

enum PanelSection: String, CaseIterable, Identifiable {
    case overview
    case routes
    case health
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "概覽"
        case .routes: return "路由"
        case .health: return "檢查"
        case .settings: return "設定"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .routes: return "arrow.triangle.branch"
        case .health: return "checkmark.circle"
        case .settings: return "gearshape"
        }
    }

    var accent: Color {
        switch self {
        case .overview: return Color(nsColor: StatusIcon.vpnColor)
        case .routes: return Color(nsColor: StatusIcon.homeColor)
        case .health: return Color(nsColor: StatusIcon.color(for: .healthy))
        case .settings: return Color(nsColor: StatusIcon.color(for: .fullTunnel))
        }
    }
}

struct StatusPanel: View {
    @ObservedObject var model: AppModel

    private let accent = Color(red: 0.0, green: 0.48, blue: 1)

    var body: some View {
        VStack(spacing: 0) {
            sectionTabs
            Divider().opacity(0.6)
            ScrollView {
                sectionContent
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().opacity(0.6)
            commandRows
            quitButton
        }
        .frame(width: 340, height: 560)
        .onAppear { model.beginEditing() }
        .onChange(of: model.panelSection) { _, newValue in
            guard newValue == .settings else { return }
            if !settingsDirty { model.beginEditing() }
        }
    }

    private var settingsDirty: Bool {
        model.draftCIDRs != ConfigText.format(model.config.internalCidrs)
            || model.draftTargets != ConfigText.format(model.config.targets)
            || model.draftPin != model.config.pinVpnDns
            || model.draftLaunch != model.config.launchAtLogin
            || model.formError != nil
    }

    private var sectionTabs: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 6) {
            ForEach(PanelSection.allCases) { item in
                sectionTab(item)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func sectionTab(_ item: PanelSection) -> some View {
        let selected = model.panelSection == item
        return Button {
            model.panelSection = item
        } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .frame(height: 20)
                Text(item.title)
                    .font(.system(size: 10))
                    .lineLimit(1)
                RoundedRectangle(cornerRadius: 1)
                    .fill(selected ? Color.clear : item.accent)
                    .frame(width: 26, height: 2)
            }
            .foregroundStyle(selected ? Color.white : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? accent : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch model.panelSection {
        case .overview:
            overview
        case .routes:
            routes
        case .health:
            health
        case .settings:
            SettingsView(model: model)
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("FortiClient 分流")
                    .font(.headline)
                Spacer(minLength: 8)
                Text(AppVersion.marketing)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(model.vpnLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            statusBar

            VStack(alignment: .leading, spacing: 4) {
                detailRow("預設路由", model.snapshot.defaultDescription)
                if model.snapshot.fullTunnelHalves {
                    Text("有 0/1 + 128.0/1 全流量路由")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            notices
            phaseActions
            updateSection
        }
    }

    private var statusBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.headline)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(nsColor: StatusIcon.color(for: model.phase)))
                .frame(height: 6)
        }
    }

    private var routes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("內網路由")
                .font(.headline)
            Text("這些網段走公司 VPN，其餘走這台 Mac 自己的網路。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if model.config.internalCidrs.isEmpty {
                Text("尚未設定內網網段。請到「設定」加入。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.config.internalCidrs, id: \.self) { cidr in
                    HStack {
                        Text(cidr)
                            .font(.system(.callout, design: .monospaced))
                        Spacer()
                        Text(model.snapshot.cidrInterfaces[cidr] ?? "—")
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Divider().opacity(0.4)
                }
            }
        }
    }

    private var health: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("連線檢查")
                .font(.headline)
            if model.health == nil {
                Text(model.healthRunning ? "檢查中…" : "尚未檢查。用下方的「立即檢查」。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if let report = model.health {
                checkRow(title: "外網", ok: report.externalOK, detail: report.externalDetail)
                if let ip = report.publicIP {
                    Text("對外 IP \(ip)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                ForEach(report.lines) { line in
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
    }

    @ViewBuilder
    private var notices: some View {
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
    }

    @ViewBuilder
    private var phaseActions: some View {
        VStack(spacing: 2) {
            switch model.phase {
            case .vpnDown:
                actionRow("啟用分流", enabled: false) { model.enableSplit() }
                if model.desiredEnabled {
                    actionRow("停止自動重套", enabled: !model.busy) { model.stopAutoReapply() }
                }
            case .fullTunnel:
                actionRow("啟用分流", enabled: !model.busy) { model.enableSplit() }
            case .needsReapply:
                actionRow("重新套用", enabled: !model.busy) { model.reapply() }
                actionRow("停止自動重套", enabled: !model.busy) { model.stopAutoReapply() }
            case .healthy:
                actionRow("停用分流", enabled: !model.busy) { model.disableSplit() }
            case .checkFailed:
                actionRow("重新套用", enabled: !model.busy) { model.reapply() }
                actionRow("停用分流", enabled: !model.busy) { model.disableSplit() }
            }
        }
    }

    @ViewBuilder
    private var updateSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let offer = model.updateOffer {
                Text("有新版本 \(offer.version)")
                    .font(.callout)
                actionRow("下載並安裝", enabled: !model.busy) { model.downloadUpdate() }
                Text("安裝時會關閉這個 App，裝好後自動重新打開。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            actionRow(model.updateChecking ? "正在檢查更新…" : "檢查更新", enabled: !model.updateChecking && !model.busy) {
                model.checkForUpdate(interactive: true)
            }
        }
    }

    private var commandRows: some View {
        VStack(spacing: 0) {
            commandRow("立即檢查", enabled: !model.busy) { model.checkNow() }
            commandRow("產生診斷 log", enabled: !model.busy) { model.diagnose() }
            commandRow("打開 log") { model.openLogFolder() }
            commandRow("關於 FortiClient 分流", trailing: AppVersion.marketing) {
                AppDelegate.shared?.showAbout(nil)
            }
        }
        .padding(.vertical, 4)
    }

    private var quitButton: some View {
        Button {
            NSApp.terminate(nil)
        } label: {
            HStack {
                Text("結束")
                Spacer()
                Text("⌘Q")
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("q", modifiers: .command)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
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

    private func actionRow(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        commandRow(title, enabled: enabled, action: action)
    }

    private func commandRow(
        _ title: String,
        trailing: String? = nil,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        MenuCommandRow(title: title, trailing: trailing, enabled: enabled, action: action)
    }
}

private struct MenuCommandRow: NSViewRepresentable {
    var title: String
    var trailing: String?
    var enabled: Bool
    var action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeNSView(context: Context) -> CommandRowView {
        let view = CommandRowView()
        view.onClick = { context.coordinator.action() }
        return view
    }

    func updateNSView(_ view: CommandRowView, context: Context) {
        context.coordinator.action = action
        view.title = title
        view.trailing = trailing
        view.isEnabled = enabled
        view.onClick = { context.coordinator.action() }
        view.needsDisplay = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CommandRowView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: 28)
    }

    final class Coordinator {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
    }
}

private final class CommandRowView: NSView {
    var title = ""
    var trailing: String?
    var isEnabled = true
    var onClick: () -> Void = {}
    private var hovered = false

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 28)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick()
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovered && isEnabled {
            NSColor.white.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        let color: NSColor = isEnabled ? .labelColor : .disabledControlTextColor
        let text = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: color]
        )
        let y = (bounds.height - text.size().height) / 2
        text.draw(at: NSPoint(x: 12, y: y))
        if let trailing {
            let extra = NSAttributedString(
                string: trailing,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 13),
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]
            )
            extra.draw(at: NSPoint(x: bounds.width - 12 - extra.size().width, y: y))
        }
    }
}
