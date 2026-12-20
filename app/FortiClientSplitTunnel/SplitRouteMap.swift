import SwiftUI

final class RouteMapSelection: ObservableObject {
    @Published var selected: RouteNode?
    @Published var hovered: RouteNode?
    @Published var working = RouteDraft(.default)
    @Published var list = NetworkList.cidrs
    @Published var networkInput = ""
    @Published var targetInput = ""
    @Published var error: String?

    func open(_ node: RouteNode, draft: RouteDraft) {
        working = draft
        list = .cidrs
        networkInput = ""
        targetInput = ""
        error = nil
        selected = node
    }
}

struct SplitRouteMap: View {
    @ObservedObject var model: AppModel
    @Binding var draft: RouteDraft
    @ObservedObject var selection: RouteMapSelection
    var setup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("IPv4 路徑").font(.headline)
                Spacer()
                if model.healthRunning {
                    ProgressView().controlSize(.small)
                } else if let date = model.checkedAt {
                    Text(date, style: .time).font(.caption).foregroundStyle(.secondary)
                }
                Button(model.healthRunning ? "測試中…" : "測試連線", action: model.checkNow)
                    .disabled(model.healthRunning)
                    .help("使用已儲存的設定測試外網、DNS 和內網目標，不變更路由")
            }
            RouteDiagram(snapshot: model.snapshot, config: model.config, report: model.health,
                         testing: model.healthRunning, editor: .init(selection: selection, draft: draft) { node in
                RoutePopover(model: model, selection: selection, draft: $draft, node: node, setup: setup)
            })
            Text(setup ? "點「公司內網」加入網段，再按「開始使用」。" : "點選節點查看資訊或設定。動畫表示方向，測試使用已儲存的設定。")
                .font(.caption).foregroundStyle(.secondary)
            if draft != RouteDraft(model.config) {
                Label("尚未儲存 · \(draft.cidrs.count) 個網段、\(draft.targets.count) 個測試目標", systemImage: "circle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let health = model.health {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 5) {
                        result("外網 IP", health.externalOK, health.externalDetail)
                        ForEach(health.lines) { line in
                            result(line.title, line.ok, line.detail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.top, 5)
                } label: {
                    let dnsOK = health.lines.first { $0.kind == "dns-system" }?.ok
                    Text("測試明細 · 系統 DNS " + (dnsOK == true ? "正常" : "失敗"))
                        .foregroundStyle(dnsOK == true ? Color.secondary : .red)
                }
                .font(.callout)
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.09)))
        .onDisappear { selection.selected = nil }
    }

    private func result(_ title: String, _ ok: Bool, _ detail: String) -> some View {
        Label {
            Text(title + " · " + detail).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Color.green : .red)
        }
    }
}

/// 連線代表 IPv4 路由，端點標記只反映最近一次完成的探測。
struct RouteDiagram: View {
    /// 選單列只呈現即時狀態，設定頁與導引才提供節點編輯。
    struct Editor {
        let selection: RouteMapSelection
        let draft: RouteDraft
        let popup: (RouteNode) -> RoutePopover
    }

    let snapshot: RouteSnapshot
    let config: AppConfig
    let report: HealthReport?
    let testing: Bool
    var editor: Editor? = nil
    private var compact: Bool { editor == nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var picture: RoutePicture { snapshot.picture(config: config) }
    private var vpn: Color { Color(nsColor: StatusIcon.vpnColor) }
    private var home: Color { Color(nsColor: StatusIcon.homeColor) }
    private var local: Bool {
        picture != .fullTunnel && snapshot.defaultInterface.map(NetParse.isPhysical) == true
    }
    private var targetChecks: [CheckLine] { report?.lines.filter { $0.kind == "target" } ?? [] }
    private var internalOK: Bool? { targetChecks.isEmpty ? nil : targetChecks.allSatisfy(\.ok) }
    private var externalOK: Bool? { report?.externalOK }

    private var summary: String {
        switch picture {
        case .vpnDown: return local ? "VPN 未連線 · 一般流量走本機" : "VPN 未連線 · 未確認本機出口"
        case .fullTunnel: return "未分流 · 一般流量也走 VPN"
        case .split: return "分流中 · 內網走 VPN，其餘走本機"
        case .incomplete:
            if config.internalCidrs.isEmpty { return "VPN 已連線 · 尚未設定內網網段" }
            return "分流不完整 · 請檢查網段和 VPN DNS"
        }
    }

    private var targetStatus: String {
        if !snapshot.vpnUp { return "未連 VPN" }
        if config.targets.isEmpty { return "未設測試目標" }
        if targetChecks.isEmpty { return "尚未測試" }
        return "目標 \(targetChecks.filter(\.ok).count)/\(targetChecks.count) 通過"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(summary).font(.callout.weight(.semibold))
            GeometryReader { geometry in
                let width = geometry.size.width
                let mac = CGPoint(x: width * 0.14, y: compact ? 66 : 87)
                let tunnel = CGPoint(x: width * 0.47, y: compact ? 22 : 32)
                let router = CGPoint(x: tunnel.x, y: compact ? 113 : 152)
                let company = CGPoint(x: width * 0.85, y: tunnel.y)
                let internet = CGPoint(x: company.x, y: router.y)
                let full = picture == .fullTunnel
                let internalRoute = full || picture == .split
                ZStack(alignment: .topLeading) {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: reduceMotion || (!local && !snapshot.vpnUp))) { time in
                        Canvas { context, _ in
                            let phase = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2
                            func link(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ active: Bool, ok: Bool? = nil) {
                                var path = Path()
                                path.move(to: a)
                                let dx = (b.x - a.x) * 0.57
                                path.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y),
                                              control2: CGPoint(x: b.x - dx, y: b.y))
                                let failed = ok == false
                                let ink: Color = failed ? .red : active ? color : .secondary
                                let flowing = active && !failed
                                context.stroke(path, with: .color(ink.opacity(active || failed ? 0.75 : 0.32)),
                                               style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: flowing ? [] : [4, 5]))
                                if flowing && !reduceMotion {
                                    context.stroke(path.trimmedPath(from: phase, to: min(phase + 0.055, 1)),
                                                   with: .color(ink), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                }
                            }
                            link(mac, tunnel, vpn, snapshot.vpnUp)
                            link(mac, router, home, local)
                            link(tunnel, company, vpn, internalRoute, ok: internalOK)
                            link(full ? tunnel : router, internet, full ? vpn : home, full || local, ok: externalOK)
                        }
                    }
                    node(mac, "desktopcomputer", .mac, full ? "全流量" : "IPv4", .primary)
                    node(tunnel, "lock.shield.fill", .vpn,
                         snapshot.vpnInterface ?? (snapshot.vpnUp ? "已連線" : "未連線"),
                         snapshot.vpnUp ? vpn : .secondary)
                    node(router, "wifi.router.fill", .local,
                         local ? snapshot.defaultGateway ?? snapshot.defaultInterface ?? "本機" : full ? "未直接上網" : "未確認",
                         local ? home : .secondary)
                    node(company, "building.2.fill", .company, targetStatus,
                         internalRoute ? vpn : .secondary, ok: internalOK)
                    node(internet, "globe", .internet,
                         externalOK.map { $0 ? "IP 測試通過" : "IP 測試失敗" } ?? "尚未測試",
                         full ? vpn : local ? home : .secondary, ok: externalOK)
                }
            }
            .frame(height: compact ? 170 : 224)
            if picture == .fullTunnel {
                Label(externalOK == false ? "外網測試失敗，可能是公司 VPN 限制對外連線。" :
                        externalOK == true ? "目前可經 VPN 連到外網測試 IP。" : "公司 VPN 可能限制上網，請測試連線。",
                      systemImage: externalOK == true ? "info.circle" : "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(externalOK == true ? Color.secondary : .orange)
            }
        }
    }

    private func node(_ point: CGPoint, _ symbol: String, _ node: RouteNode, _ detail: String,
                      _ color: Color, ok: Bool? = nil) -> some View {
        let highlighted = editor?.selection.hovered == node || editor?.selection.selected == node
        let changed = editor?.draft.changedNodes(from: config).contains(node) == true
        let checking = testing && (node == .internet || (node == .company && snapshot.vpnUp && !config.targets.isEmpty))
        let diameter: CGFloat = compact ? 36 : 50
        let content = VStack(spacing: compact ? 2 : 3) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 17 : 23, weight: .medium))
                .foregroundStyle(color)
                .frame(width: diameter, height: diameter)
                .background(.background, in: Circle())
                .overlay(Circle().fill(color.opacity(0.05)))
                .overlay(Circle().stroke(color.opacity(0.5), lineWidth: 1.5))
                .overlay(alignment: .topTrailing) {
                    if !compact {
                        Image(systemName: node.editable ? "gearshape.circle.fill" : "info.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(changed ? Color.orange : highlighted ? .accentColor : .secondary)
                            .background(.background, in: Circle())
                    }
                }
                .scaleEffect(highlighted && !reduceMotion ? 1.08 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: highlighted)
                .overlay(alignment: .bottomTrailing) {
                    if checking {
                        ProgressView().controlSize(.small).background(.background, in: Circle())
                    } else if let ok {
                        Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: compact ? 13 : 16)).foregroundStyle(ok ? Color.green : .red)
                            .background(.background, in: Circle())
                    }
                }
            Text(node.rawValue).font((compact ? Font.caption : .callout).weight(.semibold))
            Text(detail).font(compact ? .caption2 : .caption).foregroundStyle(ok == false ? Color.red : .secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.82)
        .frame(width: compact ? 90 : 106, height: compact ? 70 : 94, alignment: .top)
        .accessibilityElement(children: .combine)

        return Group {
            if let editor {
                let selection = editor.selection
                Button {
                    selection.open(node, draft: editor.draft)
                } label: {
                    content.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { selection.hovered = node }
                    else if selection.hovered == node { selection.hovered = nil }
                }
                .help(node.rawValue + (node.editable ? "設定" : "資訊"))
                .popover(isPresented: Binding(
                    get: { selection.selected == node },
                    set: { if !$0 && selection.selected == node { selection.selected = nil } }
                )) { editor.popup(node) }
            } else {
                content
            }
        }
        .position(x: point.x, y: point.y + (compact ? 17 : 22))
    }
}
