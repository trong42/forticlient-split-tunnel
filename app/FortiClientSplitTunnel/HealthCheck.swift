import Foundation

struct CheckLine: Sendable, Identifiable {
    var id: String
    var title: String
    var ok: Bool
    var detail: String
    var kind: String
}

struct HealthReport: Sendable {
    var externalOK: Bool
    var externalDetail: String
    var publicIP: String?
    var lines: [CheckLine]

    func blocksSuccess(pinVPNDns: Bool) -> Bool {
        if !externalOK { return true }
        if lines.contains(where: { $0.kind == "dns-system" && !$0.ok }) { return true }
        let vpnDNS = lines.filter { $0.kind == "dns-vpn" }
        if pinVPNDns, !vpnDNS.isEmpty, vpnDNS.allSatisfy({ !$0.ok }) { return true }
        if lines.contains(where: { $0.kind == "target" && !$0.ok }) { return true }
        return false
    }
}

enum HealthCheck {
    static func run(targets: [String], vpnDNS: [String]) -> HealthReport {
        let external = checkExternal()
        var lines: [CheckLine] = []
        let system = dig(name: "www.google.com", server: nil)
        lines.append(CheckLine(
            id: "dns-system",
            title: "系統 DNS",
            ok: system.ok,
            detail: system.detail,
            kind: "dns-system"
        ))
        for ip in vpnDNS where NetParse.isIPv4(ip) {
            let result = dig(name: "www.google.com", server: ip)
            lines.append(CheckLine(
                id: "dns-\(ip)",
                title: "VPN DNS \(ip)",
                ok: result.ok,
                detail: result.detail,
                kind: "dns-vpn"
            ))
        }
        for target in targets {
            lines.append(checkTarget(target))
        }
        return HealthReport(
            externalOK: external.ok,
            externalDetail: external.detail,
            publicIP: publicIP(),
            lines: lines
        )
    }

    private static func checkExternal() -> (ok: Bool, detail: String) {
        let ping = Shell.run("/sbin/ping", ["-c", "1", "-W", "2000", "1.1.1.1"])
        if ping.0 == 0 { return (true, "ping 1.1.1.1 成功") }
        let tcp = Shell.run("/usr/bin/nc", ["-z", "-G", "3", "-w", "3", "1.1.1.1", "443"])
        if tcp.0 == 0 { return (true, "TCP 1.1.1.1:443 成功") }
        return (false, "ping 1.1.1.1 與 TCP 443 都失敗")
    }

    private static func publicIP() -> String? {
        let result = Shell.run("/usr/bin/curl", ["-4", "-fsS", "-m", "5", "https://api.ipify.org"])
        let text = result.1.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.0 == 0 && NetParse.isIPv4(text) ? text : nil
    }

    private static func dig(name: String, server: String?) -> (ok: Bool, detail: String) {
        var args = ["+time=2", "+tries=1", "+short"]
        if let server { args.append("@\(server)") }
        args.append(name)
        let result = Shell.run("/usr/bin/dig", args)
        let lines = result.1.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let addresses = lines.filter { NetParse.isIPv4($0) }
        if !addresses.isEmpty {
            return (true, addresses.joined(separator: " "))
        }
        let detail = result.1.trimmingCharacters(in: .whitespacesAndNewlines)
        if detail.isEmpty {
            return (false, result.2.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "沒有回應" : "沒有回應")
        }
        return (false, detail.replacingOccurrences(of: "\n", with: " "))
    }

    private static func checkTarget(_ target: String) -> CheckLine {
        let parts = target.split(separator: ":", maxSplits: 1).map(String.init)
        let host = parts[0]
        let via = RouteMonitor.interface(of: host).map { "走 \($0)" } ?? "沒有路由"
        if parts.count == 2 {
            let port = parts[1]
            let result = Shell.run("/usr/bin/nc", ["-z", "-G", "3", "-w", "3", host, port])
            return CheckLine(
                id: "target-\(target)",
                title: target,
                ok: result.0 == 0,
                detail: result.0 == 0 ? "TCP 連上，\(via)" : "TCP 連不上，\(via)",
                kind: "target"
            )
        }
        let result = Shell.run("/sbin/ping", ["-c", "1", "-W", "2000", host])
        return CheckLine(
            id: "target-\(target)",
            title: target,
            ok: result.0 == 0,
            detail: result.0 == 0 ? "ping 成功，\(via)" : "ping 失敗，\(via)",
            kind: "target"
        )
    }
}
