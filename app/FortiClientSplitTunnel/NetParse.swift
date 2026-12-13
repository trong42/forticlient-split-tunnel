import Foundation

enum NetParse {
    static func isIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber), let number = Int(part), (0...255).contains(number) else {
                return false
            }
        }
        return true
    }

    static func ipv4Value(_ value: String) -> UInt32? {
        let parts = value.split(separator: ".")
        guard parts.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in parts {
            guard let number = UInt32(part), number <= 255 else { return nil }
            result = (result << 8) | number
        }
        return result
    }

    /// True when `cidr` covers `ip` (used to warn that a route would swallow the home LAN).
    static func cidrContains(_ cidr: String, ip: String) -> Bool {
        let trimmed = cidr.trimmingCharacters(in: .whitespaces)
        let address: String
        let bits: Int
        if let slash = trimmed.firstIndex(of: "/") {
            address = String(trimmed[..<slash])
            guard let parsed = Int(trimmed[trimmed.index(after: slash)...]), (0...32).contains(parsed) else {
                return false
            }
            bits = parsed
        } else {
            address = trimmed
            bits = 32
        }
        guard let base = ipv4Value(address), let host = ipv4Value(ip) else { return false }
        if bits == 0 { return true }
        let mask: UInt32 = bits == 32 ? UInt32.max : (UInt32.max << (32 - bits))
        return (base & mask) == (host & mask)
    }

    static func probeAddress(_ cidr: String) -> String? {
        let trimmed = cidr.trimmingCharacters(in: .whitespaces)
        let address = trimmed.split(separator: "/", maxSplits: 1).first.map(String.init) ?? trimmed
        return isIPv4(address) ? address : nil
    }

    /// A host inside the prefix. Looking up the network address itself is not reliable:
    /// `route get 172.16.0.0` misses `172.16.0.0/12` and follows the default route.
    static func routeProbe(_ cidr: String) -> String? {
        let trimmed = cidr.trimmingCharacters(in: .whitespaces)
        let address: String
        let bits: Int
        if let slash = trimmed.firstIndex(of: "/") {
            address = String(trimmed[..<slash])
            guard let parsed = Int(trimmed[trimmed.index(after: slash)...]), (0...32).contains(parsed) else {
                return nil
            }
            bits = parsed
        } else {
            address = trimmed
            bits = 32
        }
        guard let base = ipv4Value(address) else { return nil }
        if bits >= 31 { return dotted(base) }
        let mask: UInt32 = bits == 0 ? 0 : (UInt32.max << (32 - bits))
        return dotted((base & mask) + 1)
    }

    private static func dotted(_ value: UInt32) -> String {
        "\(value >> 24).\((value >> 16) & 255).\((value >> 8) & 255).\(value & 255)"
    }

    static func isTunnel(_ interface: String) -> Bool {
        interface.hasPrefix("utun") || interface.hasPrefix("ppp") || interface.hasPrefix("ipsec")
    }

    static func isPhysical(_ interface: String) -> Bool {
        interface.hasPrefix("en") || interface.hasPrefix("bridge")
    }
}

struct ConfigIssue: Error {
    var message: String
}

enum ConfigText {
    static func format(_ lines: [String]) -> String {
        lines.joined(separator: "\n")
    }

    static func parseCIDRs(_ text: String) -> Result<[String], ConfigIssue> {
        let lines = nonemptyLines(text)
        if lines.isEmpty { return .failure(ConfigIssue(message: "至少要有一個內網網段。")) }
        var cidrs: [String] = []
        for line in lines {
            guard let address = NetParse.probeAddress(line) else {
                return .failure(ConfigIssue(message: "「\(line)」不是有效的 IPv4 網段。"))
            }
            if let slash = line.firstIndex(of: "/") {
                guard let bits = Int(line[line.index(after: slash)...]), (0...32).contains(bits) else {
                    return .failure(ConfigIssue(message: "「\(line)」的前綴長度要介於 0 到 32。"))
                }
                cidrs.append("\(address)/\(bits)")
            } else {
                cidrs.append(address)
            }
        }
        return .success(cidrs)
    }

    static func parseTargets(_ text: String) -> Result<[String], ConfigIssue> {
        var targets: [String] = []
        for line in nonemptyLines(text) {
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 1 {
                guard NetParse.isIPv4(parts[0]) else {
                    return .failure(ConfigIssue(message: "「\(line)」不是有效的測試目標。請用 IP 或 IP:port。"))
                }
                targets.append(parts[0])
            } else {
                guard NetParse.isIPv4(parts[0]), let port = Int(parts[1]), (1...65535).contains(port) else {
                    return .failure(ConfigIssue(message: "「\(line)」不是有效的測試目標。請用 IP 或 IP:port。"))
                }
                targets.append("\(parts[0]):\(port)")
            }
        }
        return .success(targets)
    }

    private static func nonemptyLines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
