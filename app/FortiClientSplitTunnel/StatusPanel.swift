import AppKit
import SwiftUI

enum PanelSection: String, CaseIterable, Identifiable {
    case overview
    case routes
    case health
    case stats

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "概覽"
        case .routes: return "路由"
        case .health: return "檢查"
        case .stats: return "統計"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .routes: return "arrow.triangle.branch"
        case .health: return "checkmark.circle"
        case .stats: return "chart.bar"
        }
    }

    var underline: NSColor {
        switch self {
        case .overview: return StatusIcon.vpnColor
        case .routes: return StatusIcon.homeColor
        case .health: return StatusIcon.color(for: .healthy)
        case .stats: return NSColor.systemPurple
        }
    }
}

/// 分頁不放在 AppModel 上。切換時只重畫中間內容，不連選單列圖示和底部列一起更新。
@MainActor
final class PanelNavigation: ObservableObject {
    @Published var section: PanelSection = .overview
    @Published var contentHeight: CGFloat = 300
    @Published var maxScrollHeight: CGFloat = 520
    var footerHeight: CGFloat = 170
    var maxTotalHeight: CGFloat = 760
    var onDesiredHeight: ((CGFloat) -> Void)?

    func updateMaxScreenHeight(_ visibleHeight: CGFloat) {
        let cap = max(420, floor(visibleHeight - 48))
        maxTotalHeight = cap
        let newMaxScroll = max(200, cap - 66 - footerHeight)
        if abs(newMaxScroll - maxScrollHeight) > 2 {
            maxScrollHeight = newMaxScroll
        }
        notifyDesiredHeight()
    }

    func updateContentHeight(_ height: CGFloat) {
        guard height > 10, abs(height - contentHeight) > 2 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, abs(height - self.contentHeight) > 2 else { return }
            self.contentHeight = height
            self.notifyDesiredHeight()
        }
    }

    func updateFooterHeight(_ height: CGFloat) {
        guard height > 40, abs(height - footerHeight) > 2 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, abs(height - self.footerHeight) > 2 else { return }
            self.footerHeight = height
            self.maxScrollHeight = max(200, self.maxTotalHeight - 66 - height)
            self.notifyDesiredHeight()
        }
    }

    private func notifyDesiredHeight() {
        let total = min(maxTotalHeight, ceil(66 + contentHeight + footerHeight))
        onDesiredHeight?(total)
    }
}

struct StatusPanel: View {
    var model: AppModel
    var navigation: PanelNavigation

    var body: some View {
        VStack(spacing: 0) {
            SectionTabBar(model: model, navigation: navigation)
            Divider().opacity(0.6)
            SectionPages(model: model, navigation: navigation)
            Divider().opacity(0.6)
            VStack(spacing: 0) {
                CommandFooter(model: model)
                quitButton
            }
            .background(HeightProbe { h in navigation.updateFooterHeight(h) })
        }
        .frame(width: 340)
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
            .background(Color(red: 0.0, green: 0.48, blue: 1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("q", modifiers: .command)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

private struct SectionPages: View {
    @ObservedObject var model: AppModel
    @ObservedObject var navigation: PanelNavigation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch navigation.section {
                case .overview:
                    overview
                case .routes:
                    routes
                case .health:
                    health
                case .stats:
                    StatsView(model: model)
                }
            }
            .id(navigation.section)
            .transition(.opacity)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(HeightProbe { h in navigation.updateContentHeight(h) })
        }
        .frame(height: min(navigation.contentHeight, navigation.maxScrollHeight), alignment: .top)
        .clipped()
        .animation(.easeInOut(duration: 0.22), value: navigation.contentHeight)
        .animation(.easeInOut(duration: 0.16), value: navigation.section)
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
                if let vpnAt = model.vpnConnectedAt {
                    detailRow("VPN 連線", sessionTimeText(since: vpnAt))
                }
                if let splitAt = model.splitStartedAt {
                    detailRow("分流啟動", sessionTimeText(since: splitAt))
                }
                if model.snapshot.fullTunnelHalves {
                    Text("有 0/1 + 128.0/1 全流量路由")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            notices
            phaseActions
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
            actionRow(model.healthRunning ? "正在檢查連線…" : "檢查連線", enabled: !model.busy && !model.healthRunning) {
                model.checkNow()
            }
            if model.health == nil {
                Text(model.healthRunning ? "檢查中…" : "尚未檢查外網、DNS 和內網目標。")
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
                if model.needsSetup {
                    actionRow("設定內網網段", enabled: !model.busy, tint: .systemBlue) { model.onNeedsSetup?() }
                }
                actionRow("啟用分流", enabled: false, tint: .systemGreen) { model.enableSplit() }
                if model.desiredEnabled {
                    actionRow("不再提醒", enabled: !model.busy) { model.stopAutoReapply() }
                }
            case .fullTunnel:
                if model.needsSetup {
                    actionRow("設定內網網段", enabled: !model.busy, tint: .systemBlue) { model.onNeedsSetup?() }
                }
                actionRow("啟用分流", enabled: !model.busy && !model.needsSetup, tint: .systemGreen) { model.enableSplit() }
            case .needsReapply:
                actionRow("重新套用", enabled: !model.busy, tint: .systemOrange) { model.reapply() }
                actionRow("停用分流", enabled: !model.busy, tint: .systemRed) { model.disableSplit() }
                actionRow("不再提醒", enabled: !model.busy) { model.stopAutoReapply() }
            case .healthy:
                actionRow("停用分流", enabled: !model.busy, tint: .systemRed) { model.disableSplit() }
            case .checkFailed:
                actionRow("重新套用", enabled: !model.busy, tint: .systemOrange) { model.reapply() }
                actionRow("停用分流", enabled: !model.busy, tint: .systemRed) { model.disableSplit() }
            }
        }
    }

    private func sessionTimeText(since start: Date) -> String {
        let time = StatsFormat.clockTime(start)
        let elapsed = StatsFormat.duration(Date().timeIntervalSince(start))
        return "\(time)（已用 \(elapsed)）"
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

    @ViewBuilder
    private func actionRow(_ title: String, enabled: Bool, tint: NSColor? = nil, action: @escaping () -> Void) -> some View {
        if let tint {
            MenuCommandRow(title: title, trailing: nil, enabled: enabled, tint: tint, action: action)
                .padding(.vertical, 3)
        } else {
            commandRow(title, enabled: enabled, action: action)
        }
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

private struct HeightProbe: View {
    let onChange: (CGFloat) -> Void

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            Color.clear
                .onAppear { onChange(height) }
                .onChange(of: height) { _, newValue in onChange(newValue) }
        }
    }
}

private struct CommandFooter: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            row("檢查 VPN 連線", enabled: !model.busy) { model.checkVPN() }
            updateRow
            row("設定…", trailing: "⌘,") {
                SettingsWindowController.shared.show(model: model)
            }
            row("關於 FortiClient 分流", trailing: AppVersion.marketing) {
                AppDelegate.shared?.showAbout(nil)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var updateRow: some View {
        if let offer = model.updateOffer {
            let downloading = model.busy && model.busyText.hasPrefix("正在下載")
            let pctText: String = {
                if downloading, let p = model.updateProgress {
                    return "下載中 \(Int((p * 100).rounded()))%"
                }
                return downloading ? "正在下載…" : "有新版本"
            }()
            VStack(spacing: 4) {
                row(
                    "下載並安裝 \(offer.version)",
                    trailing: pctText,
                    warning: true,
                    enabled: !model.busy
                ) {
                    model.downloadUpdate()
                }
                if downloading, let progress = model.updateProgress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                }
            }
        } else {
            row(
                "檢查更新",
                trailing: model.updateChecking ? "正在檢查…" : model.updateNote,
                enabled: !model.updateChecking && !model.busy
            ) {
                model.checkForUpdate(interactive: true)
            }
        }
    }

    private func row(
        _ title: String,
        trailing: String? = nil,
        warning: Bool = false,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        MenuCommandRow(title: title, trailing: trailing, warning: warning, enabled: enabled, action: action)
    }
}

private struct SectionTabBar: NSViewRepresentable {
    var model: AppModel
    var navigation: PanelNavigation

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, navigation: navigation)
    }

    func makeNSView(context: Context) -> TabStripView {
        let view = TabStripView()
        let coordinator = context.coordinator
        view.section = navigation.section
        view.onSelect = { [weak view] section in
            coordinator.select(section, window: view?.window)
        }
        return view
    }

    func updateNSView(_ view: TabStripView, context: Context) {
        context.coordinator.model = model
        context.coordinator.navigation = navigation
        let coordinator = context.coordinator
        view.onSelect = { [weak view] section in
            coordinator.select(section, window: view?.window)
        }
        if view.section != navigation.section {
            view.section = navigation.section
            view.needsDisplay = true
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TabStripView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 340, height: 64)
    }

    final class Coordinator {
        var model: AppModel
        var navigation: PanelNavigation

        init(model: AppModel, navigation: PanelNavigation) {
            self.model = model
            self.navigation = navigation
        }

        @MainActor
        func select(_ section: PanelSection, window: NSWindow?) {
            if section == .stats {
                model.refreshStats()
            }
            if navigation.section != section {
                navigation.section = section
            }
        }
    }
}

private final class TabStripView: NSView {
    var section: PanelSection = .overview
    var onSelect: (PanelSection) -> Void = { _ in }
    private var pressed: PanelSection?
    private let sections = Array(PanelSection.allCases)

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 64)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseDown(with event: NSEvent) {
        guard let next = section(at: event) else { return }
        pressed = section
        section = next
        needsDisplay = true
        displayIfNeeded()
    }

    override func mouseUp(with event: NSEvent) {
        let previous = pressed
        pressed = nil
        guard let previous else { return }
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else {
            section = previous
            needsDisplay = true
            return
        }
        onSelect(section)
    }

    override func draw(_ dirtyRect: NSRect) {
        let width = bounds.width / CGFloat(sections.count)
        for (index, item) in sections.enumerated() {
            let cell = NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
            let content = cell.insetBy(dx: 3, dy: 4)
            let selected = item == section
            if selected {
                NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1).setFill()
                NSBezierPath(roundedRect: content, xRadius: 10, yRadius: 10).fill()
            }
            let symbolRect = NSRect(x: content.midX - 9, y: content.maxY - 24, width: 18, height: 18)
            symbol(for: item, selected: selected).draw(in: symbolRect)
            let titleRect = NSRect(x: content.minX, y: content.minY + 8, width: content.width, height: 14)
            title(item.title, selected: selected).draw(in: titleRect)
            if !selected {
                item.underline.setFill()
                NSBezierPath(roundedRect: NSRect(x: content.midX - 13, y: content.minY + 3, width: 26, height: 2), xRadius: 1, yRadius: 1).fill()
            }
        }
    }

    private func section(at event: NSEvent) -> PanelSection? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), !sections.isEmpty else { return nil }
        let width = bounds.width / CGFloat(sections.count)
        let index = min(sections.count - 1, max(0, Int(point.x / width)))
        return sections[index]
    }

    private func symbol(for item: PanelSection, selected: Bool) -> NSImage {
        let color: NSColor = selected ? .white : .secondaryLabelColor
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title)?
            .withSymbolConfiguration(config) ?? NSImage()
    }

    private func title(_ text: String, selected: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 10),
            .foregroundColor: selected ? NSColor.white : NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ])
    }
}

private struct MenuCommandRow: NSViewRepresentable {
    var title: String
    var trailing: String?
    var warning: Bool = false
    var enabled: Bool
    var tint: NSColor? = nil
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
        view.warns = warning
        view.tint = tint
        view.isEnabled = enabled
        view.onClick = { context.coordinator.action() }
        view.needsDisplay = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CommandRowView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: tint == nil ? 28 : 38)
    }

    final class Coordinator {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
    }
}

private final class CommandRowView: NSView {
    var title = ""
    var trailing: String?
    var warns = false
    var tint: NSColor?
    var isEnabled = true
    var onClick: () -> Void = {}
    private var hovered = false
    private var pressed = false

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

    // 面板還不是作用中視窗時，第一下點擊也要算數，不必按兩下。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard tint != nil else { return }
        pressed = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        pressed = false
        needsDisplay = true
        guard isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick()
    }

    override func draw(_ dirtyRect: NSRect) {
        if let tint {
            drawProminent(tint)
            return
        }
        if warns && isEnabled {
            NSColor.systemOrange.withAlphaComponent(0.22).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
        } else if hovered && isEnabled {
            NSColor.white.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
        }
        let color: NSColor = !isEnabled ? .disabledControlTextColor : (warns ? .systemOrange : .labelColor)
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

    private func drawProminent(_ tint: NSColor) {
        let rect = bounds.insetBy(dx: 8, dy: 2)
        let alpha: CGFloat = !isEnabled ? 0.25 : (pressed ? 0.7 : (hovered ? 1.0 : 0.88))
        tint.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        let color: NSColor = isEnabled ? .white : NSColor.white.withAlphaComponent(0.5)
        let text = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: color]
        )
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}
