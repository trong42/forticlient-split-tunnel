import Foundation

struct VPNDNS: Sendable, Hashable {
    var ip: String
    var interface: String
}

enum RoutePicture {
    case vpnDown, fullTunnel, split, incomplete
}

struct LocalRoute: Sendable, Equatable {
    var interface: String
    var gateway: String
    var address: String?
}

struct RouteSnapshot: Sendable, Equatable {
    func picture(config: AppConfig) -> RoutePicture {
        if !vpnUp { return .vpnDown }
        if fullTunnelHalves || defaultInterface.map(NetParse.isTunnel) == true { return .fullTunnel }
        return splitApplied(config: config) ? .split : .incomplete
    }

    var defaultInterface: String?
    var defaultGateway: String?
    var fullTunnelHalves: Bool
    var vpnDNS: [VPNDNS]
    var cidrInterfaces: [String: String]
    var hostInterfaces: [String: String]
    var localRoutes: [LocalRoute] = []

    static let empty = RouteSnapshot(
        defaultInterface: nil,
        defaultGateway: nil,
        fullTunnelHalves: false,
        vpnDNS: [],
        cidrInterfaces: [:],
        hostInterfaces: [:]
    )

    var vpnInterface: String? {
        if let defaultInterface, NetParse.isTunnel(defaultInterface) { return defaultInterface }
        if let dns = vpnDNS.first { return dns.interface }
        return cidrInterfaces.values.first(where: NetParse.isTunnel)
    }

    var vpnUp: Bool {
        if fullTunnelHalves { return true }
        if let defaultInterface, NetParse.isTunnel(defaultInterface) { return true }
        if !vpnDNS.isEmpty { return true }
        return cidrInterfaces.values.contains(where: NetParse.isTunnel)
    }

    func splitApplied(config: AppConfig) -> Bool {
        guard let defaultInterface, NetParse.isPhysical(defaultInterface) else { return false }
        guard !fullTunnelHalves, vpnUp, !config.internalCidrs.isEmpty else { return false }
        for cidr in config.internalCidrs {
            guard let interface = cidrInterfaces[cidr], NetParse.isTunnel(interface) else { return false }
        }
        if config.pinVpnDns {
            for dns in vpnDNS {
                guard let interface = hostInterfaces[dns.ip], NetParse.isTunnel(interface) else { return false }
            }
        }
        return true
    }

    var defaultDescription: String {
        guard let defaultInterface else { return "沒有預設路由" }
        if let defaultGateway, NetParse.isIPv4(defaultGateway) {
            return "\(defaultGateway)（\(defaultInterface)）"
        }
        return defaultInterface
    }
}

enum RouteMonitor {
    static func capture(config: AppConfig) -> RouteSnapshot {
        let defaultText = Shell.run("/sbin/route", ["-n", "get", "default"]).1
        let (gateway, defaultInterface) = parseRouteGet(defaultText)
        let netstat = Shell.run("/usr/sbin/netstat", ["-rn", "-f", "inet"]).1
        let dnsText = Shell.run("/usr/sbin/scutil", ["--dns"]).1
        let dns = parseDNS(dnsText)

        var cidrInterfaces: [String: String] = [:]
        for cidr in config.internalCidrs {
            guard let probe = NetParse.routeProbe(cidr), let iface = interface(of: probe) else { continue }
            cidrInterfaces[cidr] = iface
        }
        var hostInterfaces: [String: String] = [:]
        for item in dns {
            if let iface = interface(of: item.ip) {
                hostInterfaces[item.ip] = iface
            }
        }

        return RouteSnapshot(
            defaultInterface: defaultInterface,
            defaultGateway: gateway,
            fullTunnelHalves: hasHalves(netstat),
            vpnDNS: dns,
            cidrInterfaces: cidrInterfaces,
            hostInterfaces: hostInterfaces,
            localRoutes: localDefaults(netstat).map { route in
                var result = route
                result.address = localAddress(route.interface)
                return result
            }
        )
    }

    // VPN 接管預設路由時，實體網卡的 scoped default 仍可提供閘道資訊。
    static func localDefaults(_ table: String) -> [LocalRoute] {
        var routes: [LocalRoute] = []
        for row in table.split(separator: "\n") {
            let fields = row.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 4, fields[0] == "default",
                  NetParse.isPhysical(String(fields[3])), NetParse.isIPv4(String(fields[1])) else { continue }
            let route = LocalRoute(interface: String(fields[3]), gateway: String(fields[1]))
            if !routes.contains(route) { routes.append(route) }
        }
        return routes
    }

    private static func localAddress(_ name: String) -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return nil }
        defer { freeifaddrs(first) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = current?.pointee {
            current = entry.ifa_next
            guard let address = entry.ifa_addr, address.pointee.sa_family == AF_INET,
                  String(cString: entry.ifa_name) == name else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer,
                           socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: buffer)
            }
        }
        return nil
    }

    static func interface(of host: String) -> String? {
        let text = Shell.run("/sbin/route", ["-n", "get", host]).1
        return parseRouteGet(text).interface
    }

    static func parseRouteGet(_ text: String) -> (gateway: String?, interface: String?) {
        var gateway: String?
        var interface: String?
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let range = line.range(of: "gateway:") {
                gateway = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else if let range = line.range(of: "interface:") {
                interface = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return (gateway, interface)
    }

    static func hasHalves(_ text: String) -> Bool {
        for raw in text.split(separator: "\n") {
            guard let field = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).first else { continue }
            switch field {
            case "0/1", "128.0/1", "0.0.0.0/1", "128.0.0.0/1":
                return true
            default:
                break
            }
        }
        return false
    }

    static func parseDNS(_ text: String) -> [VPNDNS] {
        var servers: [String] = []
        var found: [VPNDNS] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("resolver #") {
                servers = []
                continue
            }
            if line.hasPrefix("nameserver[") {
                let pieces = line.split(separator: ":", maxSplits: 1)
                if pieces.count == 2 {
                    let ip = pieces[1].trimmingCharacters(in: .whitespaces)
                    if NetParse.isIPv4(ip) { servers.append(ip) }
                }
                continue
            }
            if line.hasPrefix("if_index") {
                if let open = line.lastIndex(of: "("), let close = line.lastIndex(of: ")"), open < close {
                    let interface = String(line[line.index(after: open)..<close])
                    if NetParse.isTunnel(interface) {
                        for ip in servers where NetParse.isIPv4(ip) {
                            found.append(VPNDNS(ip: ip, interface: interface))
                        }
                    }
                }
                servers = []
            }
        }
        var seen = Set<VPNDNS>()
        return found.filter { seen.insert($0).inserted }.sorted { $0.ip < $1.ip }
    }
}
