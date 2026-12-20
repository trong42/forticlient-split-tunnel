import Foundation

enum RouteNode: String {
    case mac = "這台 Mac"
    case vpn = "FortiClient VPN"
    case company = "公司內網"
    case local = "本機網路"
    case internet = "網際網路"

    var editable: Bool { self != .local && self != .internet }
}

enum NetworkList: String {
    case cidrs = "內網網段"
    case targets = "測試目標"
}

/// 彈窗編輯的是副本，按「完成」才交給設定頁或首次使用導引。
struct RouteDraft: Equatable {
    var cidrs: [String]
    var targets: [String]
    var pin: Bool
    var poll: Int
    var health: Int

    init(_ config: AppConfig) {
        cidrs = config.internalCidrs
        targets = config.targets
        pin = config.pinVpnDns
        poll = config.pollIntervalSeconds
        health = config.healthIntervalSeconds
    }

    func changedNodes(from config: AppConfig) -> Set<RouteNode> {
        var nodes: Set<RouteNode> = []
        if cidrs != config.internalCidrs || targets != config.targets { nodes.insert(.company) }
        if pin != config.pinVpnDns { nodes.insert(.vpn) }
        if poll != config.pollIntervalSeconds || health != config.healthIntervalSeconds { nodes.insert(.mac) }
        return nodes
    }

    mutating func setNetwork(_ cidr: String, enabled: Bool) {
        if !enabled { cidrs.removeAll { $0 == cidr } }
        else if !cidrs.contains(cidr) { cidrs.insert(cidr, at: 0) }
    }

    mutating func add(_ input: String, to list: NetworkList) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = list == .cidrs ? ConfigText.parseCIDRs(value) : ConfigText.parseTargets(value)
        switch parsed {
        case .failure(let issue): return issue.message
        case .success(let lines):
            guard lines.count == 1, let line = lines.first else { return "一次請輸入一筆。" }
            let key = list == .cidrs ? \RouteDraft.cidrs : \RouteDraft.targets
            guard !self[keyPath: key].contains(line) else { return "已經有這一筆。" }
            self[keyPath: key].append(line)
            return nil
        }
    }
}
