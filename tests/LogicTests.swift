import Foundation

@main
enum LogicTests {
    static func main() {
        testNetParse()
        testConfigText()
        testRouteDraft()
        testRouteParsing()
        testSplitDecision()
        testUninstallPlan()
        testUpdateCatalog()
        testStatsStore()
        print("logic tests passed")
    }

    static func testNetParse() {
        expect(NetParse.isIPv4("192.168.0.1"), "home gateway is IPv4")
        expect(!NetParse.isIPv4("192.168.0"), "short address is not IPv4")
        expect(!NetParse.isIPv4("192.168.0.256"), "octet 256 is not IPv4")
        expect(NetParse.probeAddress("10.1.2.0/24") == "10.1.2.0", "probe keeps the network address")
        expect(NetParse.routeProbe("172.16.0.0/12") == "172.16.0.1", "network address is not a host probe")
        expect(NetParse.routeProbe("10.0.0.0/8") == "10.0.0.1", "broad block is probed inside the range")
        expect(NetParse.routeProbe("10.1.2.3") == "10.1.2.3", "a single host stays itself")
        expect(NetParse.cidrContains("192.168.0.0/16", ip: "192.168.0.1"), "home LAN is inside 192.168.0.0/16")
        expect(!NetParse.cidrContains("10.1.2.0/24", ip: "192.168.0.1"), "remote /24 does not cover home")
        expect(!NetParse.cidrContains("10.0.0.0/8", ip: "192.168.0.1"), "10/8 does not cover home")
        expect(NetParse.isTunnel("utun8") && !NetParse.isTunnel("en8"), "utun is the tunnel")
        expect(NetParse.isPhysical("en8") && !NetParse.isPhysical("utun8"), "en is the physical NIC")
    }

    static func testConfigText() {
        switch ConfigText.parseCIDRs("10.1.2.0/24\n\n10.0.0.0/8") {
        case .success(let cidrs):
            expect(cidrs == ["10.1.2.0/24", "10.0.0.0/8"], "cidrs keep order and skip blanks")
        case .failure(let issue):
            fail(issue.message)
        }
        switch ConfigText.parseCIDRs("") {
        case .success(let cidrs):
            expect(cidrs.isEmpty, "empty cidr list is a valid blank default")
        case .failure(let issue):
            fail(issue.message)
        }
        if case .success = ConfigText.parseCIDRs("999.1.1.1/24") { fail("octet 999 should fail") }
        if case .success = ConfigText.parseCIDRs("10.1.2.0/33") { fail("prefix 33 should fail") }

        switch ConfigText.parseTargets("10.1.2.3:443\n10.1.2.4") {
        case .success(let targets):
            expect(targets == ["10.1.2.3:443", "10.1.2.4"], "targets accept host and host:port")
        case .failure(let issue):
            fail(issue.message)
        }
        switch ConfigText.parseTargets("") {
        case .success(let targets):
            expect(targets.isEmpty, "empty target list is valid")
        case .failure(let issue):
            fail(issue.message)
        }
        if case .success = ConfigText.parseTargets("10.1.2.3:0") { fail("port 0 should fail") }
        if case .success = ConfigText.parseTargets("not-an-ip") { fail("hostname target should fail") }
    }

    static func testRouteDraft() {
        let original = RouteDraft(.default)
        var edited = original
        expect(edited.add("10.1.2.0/24", to: .cidrs) == nil, "add subnet")
        expect(edited.add("10.1.2.0/24", to: .cidrs) != nil, "block duplicate subnet")
        expect(edited.add("10.1.2.3:0443", to: .targets) == nil, "add target")
        expect(edited.add("10.1.2.3:443", to: .targets) != nil, "compare normalized ports")
        expect(edited.add(":", to: .targets) != nil, "reject missing host and port")
        expect(edited.add("10.1.2.3:", to: .targets) != nil, "reject missing port")
        expect(edited.add("10.1.2.3:65536", to: .targets) != nil, "reject invalid port")
        edited.setNetwork("10.0.0.0/8", enabled: true)
        edited.setNetwork("10.0.0.0/8", enabled: true)
        expect(edited.cidrs.count == 2, "quick switch is idempotent")
        edited.setNetwork("10.0.0.0/8", enabled: false)
        expect(edited.cidrs == ["10.1.2.0/24"], "quick switch keeps other networks")
        expect(edited.changedNodes(from: .default) == [.company], "company badge")
        edited.pin.toggle()
        edited.poll = 10
        expect(edited.changedNodes(from: .default) == [.company, .vpn, .mac], "dirty nodes")
        expect(original == RouteDraft(.default), "edits are isolated from parent draft")
    }

    static func testRouteParsing() {
        let route = """
           route to: default
        destination: default
            gateway: 192.168.0.1
          interface: en8
        """
        let parsed = RouteMonitor.parseRouteGet(route)
        expect(parsed.gateway == "192.168.0.1" && parsed.interface == "en8", "default route is home")

        let tunnel = """
            gateway: utun8
          interface: utun8
        """
        let tunnelRoute = RouteMonitor.parseRouteGet(tunnel)
        expect(tunnelRoute.interface == "utun8" && tunnelRoute.gateway == "utun8", "full tunnel has no gateway IP")

        let table = """
        Destination        Gateway            Flags        Netif
        default            192.168.0.1        UGScg        en8
        0/1                10.10.40.2         UGSc         utun3
        """
        let scoped = """
        default link#15 UCSg utun3
        default 192.0.2.1 UGScIg en1
        default 192.0.2.1 UGScIg en8
        """
        expect(RouteMonitor.localDefaults(scoped).map(\.interface) == ["en1", "en8"], "physical gateways survive full tunnel")
        expect(RouteMonitor.hasHalves(table), "0/1 is a full-tunnel route")
        expect(!RouteMonitor.hasHalves("default            192.168.0.1        UGScg        en8\n"), "home default is not halves")

        let dns = """
        resolver #1
          nameserver[0] : 10.9.0.2
          nameserver[1] : 10.9.0.1
          if_index : 29 (utun8)
        resolver #2
          nameserver[0] : 1.1.1.1
          if_index : 12 (en8)
        """
        let servers = RouteMonitor.parseDNS(dns)
        expect(servers.map(\.ip) == ["10.9.0.1", "10.9.0.2"], "VPN DNS is sorted and home DNS is ignored")
        expect(servers.allSatisfy { $0.interface == "utun8" }, "VPN DNS stays on utun8")
    }

    static func testSplitDecision() {
        expect(AppConfig.default.internalCidrs.isEmpty && AppConfig.default.targets.isEmpty, "shipped defaults have no private networks")
        expect(AppConfig.default.pinVpnDns, "pinning VPN DNS stays on by default")
        let exported = AppConfig(
            internalCidrs: ["10.1.2.0/24"],
            pinVpnDns: false,
            targets: ["10.1.2.3:443"],
            launchAtLogin: false,
            appearance: .light,
            updateFrequency: .daily
        )
        switch ConfigStore.decodeConfig(try! ConfigStore.encoded(exported)) {
        case .success(let decoded):
            expect(decoded == exported, "full settings round-trip")
        case .failure(let issue):
            fail(issue.message)
        }
        switch ConfigStore.decodeConfig(try! ConfigStore.encoded(.default)) {
        case .success(let decoded):
            expect(decoded.internalCidrs.isEmpty && decoded.targets.isEmpty, "default settings stay blank after encode")
        case .failure(let issue):
            fail(issue.message)
        }

        let profile = NetworkProfile(internalCidrs: ["10.1.2.0/24"], pinVpnDns: false, targets: ["10.1.2.3:443"])
        let encoded = try! profile.encoded()
        switch NetworkProfile.decode(encoded) {
        case .success(let decoded):
            expect(decoded == profile, "network profile round-trips")
        case .failure(let issue):
            fail(issue.message)
        }
        if case .success = NetworkProfile.decode(Data(#"{"internalCidrs":["999.1.1.0/24"],"pinVpnDns":true,"targets":[]}"#.utf8)) {
            fail("invalid imported cidr should fail")
        }

        let config = AppConfig(
            internalCidrs: ["10.1.2.0/24", "10.0.0.0/8"],
            pinVpnDns: true,
            targets: ["10.1.2.3:443"],
            launchAtLogin: false
        )
        var split = RouteSnapshot.empty
        split.defaultInterface = "en8"
        split.defaultGateway = "10.0.0.1"
        split.cidrInterfaces = ["10.1.2.0/24": "utun8", "10.0.0.0/8": "utun8"]
        split.vpnDNS = [VPNDNS(ip: "10.9.0.2", interface: "utun8")]
        split.hostInterfaces = ["10.9.0.2": "utun8"]
        expect(split.vpnUp && split.splitApplied(config: config), "split is on when default is home and internal routes use utun")

        var overlapped = split
        overlapped.hostInterfaces = ["10.9.0.2": "en8"]
        expect(!overlapped.splitApplied(config: config), "DNS that falls onto the home LAN is not split")

        var full = RouteSnapshot.empty
        full.defaultInterface = "utun8"
        full.defaultGateway = "utun8"
        expect(full.vpnUp && !full.splitApplied(config: config), "default on utun is still full tunnel")

        var halves = split
        halves.fullTunnelHalves = true
        expect(RouteSnapshot.empty.picture(config: config) == .vpnDown, "no route is not a live local path")
        expect(split.picture(config: config) == .split, "split map")
        expect(overlapped.picture(config: config) == .incomplete, "DNS conflict does not redirect the internet to VPN")
        expect(full.picture(config: config) == .fullTunnel, "VPN default takes both branches")
        expect(halves.picture(config: config) == .fullTunnel, "half routes override physical default")
        expect(!halves.splitApplied(config: config), "0/1 routes mean split is not applied")
    }

    static func testUninstallPlan() {
        let shell = UninstallPlan.shell(
            splitScript: "/Users/ting/Applications/FortiClientSplitTunnel.app/Contents/Resources/forticlient-split-tunnel.sh",
            configPath: "/Users/ting/Library/Application Support/FortiClientSplitTunnel/config.json",
            sudoUser: "ting",
            bundlePath: "/Users/ting/Applications/FortiClientSplitTunnel.app",
            supportPath: "/Users/ting/Library/Application Support/FortiClientSplitTunnel",
            libraryLogsPath: "/Users/ting/Library/Logs/FortiClientSplitTunnel"
        )
        guard let shell else { fail("expected an uninstall shell") }
        expect(shell.contains("lsregister -u"), "bundle is unregistered before it is deleted")
        expect(shell.contains("rm -rf --"), "bundle is deleted in the root shell")
        expect(!shell.contains("setsid"), "cleanup does not depend on a detached child")
        expect(shell.contains("pkgutil --forget com.tingrong.FortiClientSplitTunnel || true"), "receipt is forgotten")
        expect(shell.contains(#"sudo -u "$SUDO_USER" /usr/sbin/pkgutil --forget"#), "user-home receipt is forgotten")
        expect(shell.contains("'/Users/ting/Applications/FortiClientSplitTunnel.app'"), "bundle path is quoted")
        expect(shell.contains("Application_Support"), "support path check does not rely on a backslash")
        expect(!shell.contains("developer/forticlient-split-tunnel/logs"), "repo logs are not deleted")
        expect(shell.contains("set -e\n"), "a failed route restore stops uninstall")

        expect(UninstallPlan.shell(
            splitScript: "/bin/true",
            configPath: nil,
            sudoUser: "ting",
            bundlePath: "/",
            supportPath: "/Users/ting/Library/Application Support/FortiClientSplitTunnel",
            libraryLogsPath: "/Users/ting/Library/Logs/FortiClientSplitTunnel"
        ) == nil, "refuses to delete /")
        expect(UninstallPlan.shell(
            splitScript: "/bin/true",
            configPath: nil,
            sudoUser: "ting",
            bundlePath: "/Applications/FortiClientSplitTunnel.app",
            supportPath: "/tmp/FortiClientSplitTunnel",
            libraryLogsPath: "/Users/ting/Library/Logs/FortiClientSplitTunnel"
        ) == nil, "refuses a support path outside Application Support")

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fst-uninstall-\(ProcessInfo.processInfo.processIdentifier).sh")
        try? shell.write(to: url, atomically: true, encoding: .utf8)
        let parsed = Shell.run("/bin/bash", ["-n", url.path])
        try? FileManager.default.removeItem(at: url)
        expect(parsed.0 == 0, "uninstall shell parses: \(parsed.2)")
    }

    static func testUpdateCatalog() {
        expect(SemVer.parse("v0.1.9")! < SemVer.parse("0.2.0")!, "minor beats patch")
        expect(SemVer.parse("0.1.3") == SemVer.parse("v0.1.3"), "tag prefix does not change the version")
        expect(SemVer.parse("1.0") == nil, "two components are not a release version")

        let newer = Data("""
        {"tag_name":"v0.1.4","html_url":"https://github.com/trong42/forticlient-split-tunnel/releases/tag/v0.1.4","assets":[
          {"name":"notes.txt","browser_download_url":"https://example.test/notes.txt"},
          {"name":"FortiClientSplitTunnel-0.1.4.pkg","browser_download_url":"https://github.com/trong42/forticlient-split-tunnel/releases/download/v0.1.4/FortiClientSplitTunnel-0.1.4.pkg"},
          {"name":"other.pkg","browser_download_url":"https://example.test/other.pkg"}
        ]}
        """.utf8)
        guard case .offer(let offer) = UpdateCatalog.read(json: newer, current: "0.1.3") else {
            fail("newer release should be offered")
        }
        expect(offer.version == "0.1.4", "offer uses the release version")
        expect(offer.packageURL.lastPathComponent == "FortiClientSplitTunnel-0.1.4.pkg", "offer prefers the matching pkg")

        expect(UpdateCatalog.read(json: newer, current: "0.1.4") == .notNewer, "same version is not an update")
        expect(UpdateCatalog.read(json: newer, current: "0.2.0") == .notNewer, "older release is not an update")

        let bare = Data(#"{"tag_name":"v0.9.0","assets":[]}"#.utf8)
        expect(UpdateCatalog.read(json: bare, current: "0.1.3") == .unreadable, "a release without a pkg is not installable")
        expect(UpdateCatalog.read(json: Data("{}".utf8), current: "0.1.3") == .unreadable, "missing tag is unreadable")
    }

    static func testStatsStore() {
        let d = NetTraffic.delta(
            previous: InterfaceBytes(rx: 1000, tx: 500),
            current: InterfaceBytes(rx: 2500, tx: 800)
        )
        expect(d == InterfaceBytes(rx: 1500, tx: 300), "traffic delta adds positive byte changes")
        let reset = NetTraffic.delta(
            previous: InterfaceBytes(rx: 5000, tx: 5000),
            current: InterfaceBytes(rx: 100, tx: 100)
        )
        expect(reset == InterfaceBytes(rx: 0, tx: 0), "counter reset returns zero delta")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fst-stats-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = StatsStore(dbURL: dir.appendingPathComponent("stats.sqlite"))
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10, minute: 0))!
        // Session crossing midnight: 23:30 on Dec 12 -> 01:00 on Dec 13 (5400s total; 3600s today)
        let start = now.addingTimeInterval(-10.5 * 3600) // Dec 12 23:30
        let end = now.addingTimeInterval(-9.0 * 3600)    // Dec 13 01:00
        let sid = store.startSession(at: start, vpnInterface: "utun8", localInterface: "en8")!
        store.updateSession(
            id: sid,
            endedAt: end,
            localInterface: "en8",
            vpnRx: 1024,
            vpnTx: 512,
            localRx: 4096,
            localTx: 2048,
            isActive: false
        )
        // Split active from Dec 13 00:00 -> 00:30 (1800s)
        let splitStart = cal.startOfDay(for: now)
        let segId = store.startSplitSegment(sessionId: sid, at: splitStart)!
        store.updateSplitSegment(id: segId, endedAt: splitStart.addingTimeInterval(1800), isActive: false)

        let summary = store.loadSummary(now: now, calendar: cal)
        expect(summary.today.sessionCount == 1, "today includes midnight-crossing session")
        expect(abs(summary.today.totalSeconds - 3600) < 1.0, "today clips duration at midnight")
        expect(abs(summary.today.splitSeconds - 1800) < 1.0, "today counts split segment duration")
        expect(summary.today.vpnRxBytes == 1024 && summary.today.localRxBytes == 4096, "traffic bytes are summed")
        expect(summary.recentSessions.count == 1, "recent sessions lists the record")

        let report = store.loadReport(start: start, end: end, title: "測試區間", calendar: cal)
        expect(report.daily.count == 2, "midnight-crossing session produces 2 daily buckets")
        let html = StatsReportExporter.html(for: report, generatedAt: now)
        expect(html.contains("FortiClient VPN 使用統計報表"), "HTML report includes title")
        expect(html.contains("測試區間"), "HTML report includes range title")
        expect(html.contains("每日統計明細"), "HTML report includes daily table")

        store.clearAll()
        let cleared = store.loadSummary(now: now, calendar: cal)
        expect(cleared.today.sessionCount == 0 && cleared.recentSessions.isEmpty, "clearAll removes records")
    }

    static func expect(_ condition: Bool, _ message: String) {
        if !condition { fail(message) }
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("FAIL \(message)\n".utf8))
        Foundation.exit(1)
    }
}
