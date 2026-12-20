import SwiftUI

enum RoutePicture {
    case vpnDown
    case fullTunnel
    case split
}

enum RouteNode: String {
    case cidrs
    case targets
    case dns
}

final class RouteMapSelection: ObservableObject {
    @Published var selected: RouteNode?
}

/// 設定頁上的路徑圖。節點會依 VPN 與分流狀態改變，點內網、測試、DNS 節點可以直接改。
struct SplitRouteMap: View {
    var picture: RoutePicture
    var gateway: String?
    var vpnInterface: String?
    @Binding var cidrs: String
    @Binding var targets: String
    @Binding var pinDNS: Bool
    var dnsServers: [String]
    @ObservedObject var cidrDraft: LineListDraft
    @ObservedObject var targetDraft: LineListDraft
    @ObservedObject var selection: RouteMapSelection

    private var home: Color { Color(nsColor: StatusIcon.homeColor) }
    private var vpn: Color { Color(nsColor: StatusIcon.vpnColor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(statusText)
                .font(.callout.weight(.semibold))
                .padding(.bottom, 10)

            node(icon: "desktopcomputer", title: "這台 Mac", detail: "流量從這裡出發", color: .primary, active: true)
            connector(active: true)
            node(
                icon: "wifi",
                title: "本機網路",
                detail: gatewayText,
                color: home,
                active: picture != .vpnDown || gateway != nil
            )
            connector(active: picture == .split)
            splitNode
            connector(active: picture != .vpnDown)

            if picture == .fullTunnel {
                node(
                    icon: "lock.shield",
                    title: "FortiClient VPN",
                    detail: vpnDetail,
                    color: vpn,
                    active: true
                )
                connector(active: true, color: vpn)
                node(
                    icon: "globe",
                    title: "全部流量",
                    detail: "內網和一般上網都走公司隧道",
                    color: vpn,
                    active: true
                )
            } else {
                branchLabel("內網", color: vpn, active: picture == .split)
                editableNode(
                    node: .cidrs,
                    icon: "network",
                    title: "內網網段",
                    detail: cidrDetail,
                    color: vpn,
                    active: picture == .split
                )
                if selection.selected == .cidrs {
                    LineListEditor(
                        text: $cidrs,
                        example: SetupExample.cidrs,
                        addPrompt: "例如 10.1.2.0/24",
                        validate: LineCheck.cidr,
                        draft: cidrDraft
                    )
                    .padding(.leading, 28)
                    .padding(.vertical, 6)
                }
                connector(active: picture == .split, color: vpn)
                node(
                    icon: "lock.shield",
                    title: "FortiClient VPN",
                    detail: vpnDetail,
                    color: vpn,
                    active: picture == .split
                )
                connector(active: picture == .split, color: vpn)
                node(
                    icon: "building.2",
                    title: "公司內網",
                    detail: picture == .vpnDown ? "VPN 未連線，目前到不了" : "上面的網段會送到這裡",
                    color: vpn,
                    active: picture == .split
                )

                editableNode(
                    node: .targets,
                    icon: "dot.radiowaves.left.and.right",
                    title: "測試目標",
                    detail: targetDetail,
                    color: vpn,
                    active: picture == .split
                )
                if selection.selected == .targets {
                    LineListEditor(
                        text: $targets,
                        example: SetupExample.targets,
                        addPrompt: "例如 10.1.2.3:443",
                        validate: LineCheck.target,
                        draft: targetDraft
                    )
                    .padding(.leading, 28)
                    .padding(.vertical, 6)
                }

                Button {
                    pinDNS.toggle()
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: pinDNS ? "lock.fill" : "lock.open")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(picture == .split && pinDNS ? vpn : Color.secondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("VPN DNS")
                                .font(.callout.weight(.semibold))
                            Text(dnsDetail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(pinDNS ? "點一下改成不固定" : "點一下改成固定走 VPN")
                                .font(.caption2)
                                .foregroundStyle(vpn)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(vpn.opacity(0.1))
                    )
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                branchLabel("其餘流量", color: home, active: picture == .split)
                    .padding(.top, 8)
                node(
                    icon: "globe",
                    title: "網際網路",
                    detail: internetDetail,
                    color: home,
                    active: picture == .split
                )
            }
        }
        .padding(14)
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

    private var splitNode: some View {
        node(
            icon: "arrow.triangle.branch",
            title: "分流",
            detail: splitDetail,
            color: picture == .split ? home : Color.secondary,
            active: picture == .split
        )
    }

    private func node(icon: String, title: String, detail: String, color: Color, active: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(active ? color : Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(active ? Color.primary : Color.secondary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill((active ? color : Color.secondary).opacity(active ? 0.12 : 0.05))
        )
    }

    private func editableNode(
        node target: RouteNode,
        icon: String,
        title: String,
        detail: String,
        color: Color,
        active: Bool
    ) -> some View {
        Button {
            selection.selected = selection.selected == target ? nil : target
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(active ? color : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.callout.weight(.semibold))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(selection.selected == target ? "再點一次收合" : "點一下設定")
                        .font(.caption2)
                        .foregroundStyle(color)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(selection.selected == target ? 0.2 : 0.1))
            )
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
    }

    private func connector(active: Bool, color: Color = Color.secondary) -> some View {
        Rectangle()
            .fill((active ? color : Color.secondary).opacity(active ? 0.8 : 0.25))
            .frame(width: 2, height: 12)
            .padding(.leading, 18)
    }

    private func branchLabel(_ title: String, color: Color, active: Bool) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(active ? color : Color.secondary)
            .padding(.top, 4)
    }

    private var statusText: String {
        switch picture {
        case .vpnDown: return "VPN 未連線"
        case .fullTunnel: return "VPN 已連線，分流未開：全部流量走公司隧道"
        case .split: return "分流已開：內網走 VPN，其餘走本機網路"
        }
    }

    private var gatewayText: String {
        if let gateway, !gateway.isEmpty { return "閘道 \(gateway)" }
        return "目前閘道"
    }

    private var vpnDetail: String {
        if picture == .vpnDown { return "尚未連線" }
        if let vpnInterface, !vpnInterface.isEmpty { return "已連線 \(vpnInterface)" }
        return "已連線"
    }

    private var splitDetail: String {
        switch picture {
        case .vpnDown: return "連上 VPN 後才能分流"
        case .fullTunnel: return "未開啟，流量還沒分開"
        case .split: return "已開啟"
        }
    }

    private var cidrDetail: String {
        let items = lines(cidrs)
        if items.isEmpty { return "尚未設定" }
        return items.joined(separator: "、")
    }

    private var targetDetail: String {
        let items = lines(targets)
        if items.isEmpty { return "未設定，可留空" }
        return items.joined(separator: "、")
    }

    private var dnsDetail: String {
        if !pinDNS { return "不固定。點一下可改" }
        if dnsServers.isEmpty { return "固定走 VPN，連上後讀取" }
        return "固定走 VPN：" + dnsServers.joined(separator: "、")
    }

    private var internetDetail: String {
        switch picture {
        case .vpnDown: return "走本機網路"
        case .fullTunnel: return "分流未開，一般上網也走 VPN"
        case .split: return "走本機閘道，不經過公司 VPN"
        }
    }

    private func lines(_ text: String) -> [String] {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

/// 一行一筆的網段或測試目標。空白時顯示範例，範例不會寫進設定。
final class LineListDraft: ObservableObject {
    @Published var pending = ""
    @Published var error: String?
}

struct LineListEditor: View {
    @Binding var text: String
    var example: String
    var addPrompt: String
    var validate: (String) -> String?

    @ObservedObject var draft: LineListDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if lines.isEmpty {
                Text(example)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(lines, id: \.self) { line in
                    HStack {
                        Text(line)
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button {
                            remove(line)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("移除")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack {
                TextField(addPrompt, text: $draft.pending)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit(add)
                Button("加入", action: add)
                    .disabled(draft.pending.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = draft.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var lines: [String] {
        text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func add() {
        let value = draft.pending.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if let message = validate(value) {
            draft.error = message
            return
        }
        if lines.contains(value) {
            draft.error = "已經有這一筆。"
            return
        }
        text = (lines + [value]).joined(separator: "\n")
        draft.pending = ""
        draft.error = nil
    }

    private func remove(_ line: String) {
        text = lines.filter { $0 != line }.joined(separator: "\n")
        draft.error = nil
    }
}

enum LineCheck {
    static func cidr(_ line: String) -> String? {
        if case .failure(let issue) = ConfigText.parseCIDRs(line) { return issue.message }
        return nil
    }

    static func target(_ line: String) -> String? {
        if case .failure(let issue) = ConfigText.parseTargets(line) { return issue.message }
        return nil
    }
}
