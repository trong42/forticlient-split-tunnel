import SwiftUI

struct RoutePopover: View {
    @ObservedObject var model: AppModel
    @ObservedObject var selection: RouteMapSelection
    @Binding var draft: RouteDraft
    let node: RouteNode
    let setup: Bool

    private var snap: RouteSnapshot { model.snapshot }
    private var networks: Bool { selection.list == .cidrs }
    private var input: Binding<String> { networks ? $selection.networkInput : $selection.targetInput }
    private var entries: [String] { networks ? selection.working.cidrs : selection.working.targets }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(node.rawValue).font(.headline)
                Spacer()
                if (node == .company && !networks) || node == .internet {
                    Button(model.healthRunning ? "測試中…" : "重新測試", action: model.checkNow)
                        .disabled(model.healthRunning || (node == .company && (!snap.vpnUp || model.config.targets.isEmpty)))
                        .help("測試外網、DNS 與已儲存的內網目標")
                }
            }
            Divider()
            switch node {
            case .company: company
            case .vpn: vpn
            case .mac: mac
            case .local: local
            case .internet: internet
            }
            Divider()
            HStack {
                if node.editable {
                    Text(setup ? "按「開始使用」儲存。" : "完成後請按「儲存設定」。")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") { selection.selected = nil }
                        .keyboardShortcut(.cancelAction)
                    Button("完成") {
                        draft = selection.working
                        selection.selected = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(hasPendingInput)
                } else {
                    Spacer()
                    Button("關閉") { selection.selected = nil }
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(18)
        .frame(width: 374)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var hasPendingInput: Bool {
        [selection.networkInput, selection.targetInput].contains {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var company: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("設定項目", selection: $selection.list) {
                Text("內網網段").tag(NetworkList.cidrs)
                Text("測試目標").tag(NetworkList.targets)
            }
            .pickerStyle(.segmented).labelsHidden()
            .onChange(of: selection.list) { _, _ in selection.error = nil }
            Text(networks ? "分流時，以下 IPv4 網段走 VPN。右側為目前路由。" :
                    "指定連接埠時測試 TCP，否則使用 Ping。只測試已儲存的目標。")
                .font(.callout).foregroundStyle(.secondary)
            if entries.isEmpty {
                Text(networks ? "尚未加入網段" : "尚未設定測試目標（選填）")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 56)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(Array(entries.enumerated()), id: \.offset) { index, value in
                            entry(value, index: index)
                        }
                    }
                }
                .frame(height: min(144, CGFloat(entries.count) * 39))
            }
            HStack {
                TextField(networks ? "例如 10.1.2.0/24" : "例如 10.1.2.3:443", text: input)
                    .id(selection.list)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: input.wrappedValue) { _, _ in selection.error = nil }
                    .onSubmit(add)
                Button("加入", action: add)
                    .disabled(input.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = selection.error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else if hasPendingInput {
                Text("請先加入或清空「\(selection.networkInput.isEmpty ? "測試目標" : "內網網段")」的輸入內容。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if networks {
                Divider()
                ForEach(["10.0.0.0/8", "172.16.0.0/12"], id: \.self) { cidr in
                    Toggle("包含 \(cidr)", isOn: Binding(
                        get: { selection.working.cidrs.contains(cidr) },
                        set: { selection.working.setNetwork(cidr, enabled: $0) }
                    )).toggleStyle(.switch).controlSize(.small)
                }
                Text("大範圍網段可能與 Docker、Tailscale 或其他 VPN 重疊。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !snap.vpnUp {
                Text("VPN 未連線，暫停內網測試。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func add() {
        selection.error = selection.working.add(input.wrappedValue, to: selection.list)
        if selection.error == nil { input.wrappedValue = "" }
    }

    private func entry(_ value: String, index: Int) -> some View {
        HStack {
            Text(value).font(.callout.monospaced())
            Spacer()
            if networks {
                let iface = snap.cidrInterfaces[value]
                Text(iface ?? (model.config.internalCidrs.contains(value) ? "無路由" : "待儲存"))
                    .foregroundStyle(iface.map(NetParse.isTunnel) == true ? Color.green : .secondary)
            } else if let check = model.health?.lines.first(where: { $0.kind == "target" && $0.title == value }) {
                Text((value.contains(":") ? "TCP " : "Ping ") + (check.ok ? "通過" : "失敗"))
                    .foregroundStyle(check.ok ? Color.green : .red)
                    .help(check.detail)
            } else {
                Text(model.config.targets.contains(value) ? "未測試" : "待儲存").foregroundStyle(.secondary)
            }
            Button {
                if networks { selection.working.cidrs.remove(at: index) }
                else { selection.working.targets.remove(at: index) }
                selection.error = nil
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).help("移除 \(value)")
        }
        .padding(.horizontal, 8).frame(height: 34)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder private var mac: some View {
        LabeledContent("目前狀態", value: model.headline)
        LabeledContent("IPv4 預設路由", value: snap.defaultDescription)
        Picker("路由狀態偵測頻率", selection: $selection.working.poll) {
            ForEach([3, 5, 10], id: \.self) { Text("每 \($0) 秒").tag($0) }
        }
        Picker("連線健康檢查間隔", selection: $selection.working.health) {
            ForEach([15, 30, 60], id: \.self) { Text("每 \($0) 秒").tag($0) }
        }
        Text("偵測會讀取路由表，健康檢查會測試外網、DNS 和內網目標。")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var vpn: some View {
        LabeledContent("VPN 介面", value: snap.vpnInterface ?? (snap.vpnUp ? "未確認" : "未連線"))
        Toggle("分流時固定 DNS 走 VPN", isOn: $selection.working.pin)
        if snap.vpnDNS.isEmpty {
            Text("目前沒有偵測到 VPN DNS。").foregroundStyle(.secondary)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(snap.vpnDNS, id: \.self) { server in
                        LabeledContent(server.ip, value: snap.hostInterfaces[server.ip] ?? "無路由")
                        if let check = model.health?.lines.first(where: { $0.id == "dns-" + server.ip }) {
                            status(check.detail, ok: check.ok)
                        }
                    }
                }
            }.frame(height: min(160, CGFloat(snap.vpnDNS.count) * 60))
        }
    }

    @ViewBuilder private var local: some View {
        LabeledContent("IPv4 預設路由", value: snap.defaultDescription)
        if snap.localRoutes.isEmpty {
            Text("未偵測到實體網路閘道。").foregroundStyle(.secondary)
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(snap.localRoutes.enumerated()), id: \.offset) { _, route in
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent(route.interface, value: route.address ?? "未取得 IPv4")
                            LabeledContent("閘道", value: route.gateway).foregroundStyle(.secondary)
                        }
                    }
                }.textSelection(.enabled)
            }.frame(height: min(200, CGFloat(snap.localRoutes.count) * 55))
        }
    }

    @ViewBuilder private var internet: some View {
        if let report = model.health {
            LabeledContent("對外 IPv4", value: report.publicIP ?? "未取得")
                .textSelection(.enabled)
            status(report.externalDetail, ok: report.externalOK)
            ForEach(report.lines.filter { $0.kind == "dns-system" }) { check in
                status("系統 DNS · " + check.detail, ok: check.ok)
            }
        } else {
            Text(model.healthRunning ? "正在檢查連線…" : "尚未測試目前的網路。")
        }
    }

    private func status(_ detail: String, ok: Bool) -> some View {
        Label(detail, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .font(.callout).foregroundStyle(ok ? Color.primary : .red)
            .lineLimit(3).help(detail)
    }
}
