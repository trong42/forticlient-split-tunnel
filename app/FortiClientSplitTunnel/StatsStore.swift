import Foundation
import SQLite3

struct PeriodStats: Sendable, Equatable {
    var sessionCount: Int
    var totalSeconds: TimeInterval
    var splitSeconds: TimeInterval
    var vpnRxBytes: UInt64
    var vpnTxBytes: UInt64
    var localRxBytes: UInt64
    var localTxBytes: UInt64

    var splitRatio: Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1.0, max(0.0, splitSeconds / totalSeconds))
    }

    static let empty = PeriodStats(
        sessionCount: 0,
        totalSeconds: 0,
        splitSeconds: 0,
        vpnRxBytes: 0,
        vpnTxBytes: 0,
        localRxBytes: 0,
        localTxBytes: 0
    )
}

struct SessionRecord: Identifiable, Sendable, Equatable {
    var id: Int64
    var startedAt: Date
    var endedAt: Date
    var vpnInterface: String
    var localInterface: String?
    var splitSeconds: TimeInterval
    var vpnRxBytes: UInt64
    var vpnTxBytes: UInt64
    var localRxBytes: UInt64
    var localTxBytes: UInt64
    var isActive: Bool

    var duration: TimeInterval {
        max(0, endedAt.timeIntervalSince(startedAt))
    }

    var splitRatio: Double {
        guard duration > 0 else { return 0 }
        return min(1.0, max(0.0, splitSeconds / duration))
    }
}

struct DailyStats: Identifiable, Sendable, Equatable {
    var date: Date
    var sessionCount: Int
    var totalSeconds: TimeInterval
    var splitSeconds: TimeInterval
    var vpnRxBytes: UInt64
    var vpnTxBytes: UInt64
    var localRxBytes: UInt64
    var localTxBytes: UInt64

    var id: Date { date }
    var splitRatio: Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1.0, max(0.0, splitSeconds / totalSeconds))
    }
}

struct StatsReport: Sendable, Equatable {
    var title: String
    var start: Date
    var end: Date
    var totals: PeriodStats
    var daily: [DailyStats]
    var sessions: [SessionRecord]
}

struct StatsSummary: Sendable, Equatable {
    var today: PeriodStats
    var week: PeriodStats
    var month: PeriodStats
    var recentSessions: [SessionRecord]

    static let empty = StatsSummary(
        today: .empty,
        week: .empty,
        month: .empty,
        recentSessions: []
    )
}

final class StatsStore: @unchecked Sendable {
    let dbURL: URL
    private let queue = DispatchQueue(label: "com.tingrong.FortiClientSplitTunnel.stats")
    private var db: OpaquePointer?

    init(dbURL: URL) {
        self.dbURL = dbURL
        queue.sync {
            openAndMigrate()
        }
    }

    static func live() -> StatsStore {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/FortiClientSplitTunnel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return StatsStore(dbURL: dir.appendingPathComponent("stats.sqlite"))
    }

    deinit {
        queue.sync {
            if let db {
                sqlite3_close(db)
            }
        }
    }

    private func openAndMigrate() {
        var handle: OpaquePointer?
        if sqlite3_open_v2(
            dbURL.path,
            &handle,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) != SQLITE_OK {
            if let handle { sqlite3_close(handle) }
            return
        }
        db = handle
        sqlite3_busy_timeout(db, 2000)

        let schema = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS vpn_sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            started_at REAL NOT NULL,
            ended_at REAL NOT NULL,
            vpn_iface TEXT NOT NULL,
            local_iface TEXT,
            vpn_rx_bytes INTEGER NOT NULL DEFAULT 0,
            vpn_tx_bytes INTEGER NOT NULL DEFAULT 0,
            local_rx_bytes INTEGER NOT NULL DEFAULT 0,
            local_tx_bytes INTEGER NOT NULL DEFAULT 0,
            is_active INTEGER NOT NULL DEFAULT 1
        );
        CREATE TABLE IF NOT EXISTS split_segments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id INTEGER NOT NULL,
            started_at REAL NOT NULL,
            ended_at REAL NOT NULL,
            is_active INTEGER NOT NULL DEFAULT 1
        );
        CREATE INDEX IF NOT EXISTS idx_vpn_sessions_time ON vpn_sessions(started_at, ended_at);
        CREATE INDEX IF NOT EXISTS idx_split_segments_session ON split_segments(session_id);
        UPDATE vpn_sessions SET is_active = 0 WHERE is_active = 1;
        UPDATE split_segments SET is_active = 0 WHERE is_active = 1;
        """
        sqlite3_exec(db, schema, nil, nil, nil)
    }

    func startSession(at date: Date, vpnInterface: String, localInterface: String?) -> Int64? {
        queue.sync {
            guard let db else { return nil }
            let sql = """
            INSERT INTO vpn_sessions (started_at, ended_at, vpn_iface, local_iface, is_active)
            VALUES (?, ?, ?, ?, 1);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(stmt) }
            let ts = date.timeIntervalSince1970
            sqlite3_bind_double(stmt, 1, ts)
            sqlite3_bind_double(stmt, 2, ts)
            sqlite3_bind_text(stmt, 3, (vpnInterface as NSString).utf8String, -1, nil)
            if let localInterface {
                sqlite3_bind_text(stmt, 4, (localInterface as NSString).utf8String, -1, nil)
            } else {
                sqlite3_bind_null(stmt, 4)
            }
            guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
            return sqlite3_last_insert_rowid(db)
        }
    }

    func updateSession(
        id: Int64,
        endedAt: Date,
        localInterface: String?,
        vpnRx: UInt64,
        vpnTx: UInt64,
        localRx: UInt64,
        localTx: UInt64,
        isActive: Bool
    ) {
        queue.sync {
            guard let db else { return }
            let sql = """
            UPDATE vpn_sessions
            SET ended_at = ?, local_iface = COALESCE(?, local_iface),
                vpn_rx_bytes = ?, vpn_tx_bytes = ?,
                local_rx_bytes = ?, local_tx_bytes = ?,
                is_active = ?
            WHERE id = ?;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, endedAt.timeIntervalSince1970)
            if let localInterface {
                sqlite3_bind_text(stmt, 2, (localInterface as NSString).utf8String, -1, nil)
            } else {
                sqlite3_bind_null(stmt, 2)
            }
            sqlite3_bind_int64(stmt, 3, Int64(clamping: vpnRx))
            sqlite3_bind_int64(stmt, 4, Int64(clamping: vpnTx))
            sqlite3_bind_int64(stmt, 5, Int64(clamping: localRx))
            sqlite3_bind_int64(stmt, 6, Int64(clamping: localTx))
            sqlite3_bind_int(stmt, 7, isActive ? 1 : 0)
            sqlite3_bind_int64(stmt, 8, id)
            sqlite3_step(stmt)
        }
    }

    func startSplitSegment(sessionId: Int64, at date: Date) -> Int64? {
        queue.sync {
            guard let db else { return nil }
            let sql = """
            INSERT INTO split_segments (session_id, started_at, ended_at, is_active)
            VALUES (?, ?, ?, 1);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(stmt) }
            let ts = date.timeIntervalSince1970
            sqlite3_bind_int64(stmt, 1, sessionId)
            sqlite3_bind_double(stmt, 2, ts)
            sqlite3_bind_double(stmt, 3, ts)
            guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
            return sqlite3_last_insert_rowid(db)
        }
    }

    func updateSplitSegment(id: Int64, endedAt: Date, isActive: Bool) {
        queue.sync {
            guard let db else { return }
            let sql = "UPDATE split_segments SET ended_at = ?, is_active = ? WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, endedAt.timeIntervalSince1970)
            sqlite3_bind_int(stmt, 2, isActive ? 1 : 0)
            sqlite3_bind_int64(stmt, 3, id)
            sqlite3_step(stmt)
        }
    }

    func loadSummary(now: Date = Date(), calendar: Calendar = .current) -> StatsSummary {
        queue.sync {
            guard db != nil else { return .empty }
            let todayStart = calendar.startOfDay(for: now)
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? todayStart
            let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? todayStart

            return StatsSummary(
                today: queryPeriod(start: todayStart, end: now),
                week: queryPeriod(start: weekStart, end: now),
                month: queryPeriod(start: monthStart, end: now),
                recentSessions: queryRecentSessions(limit: 25)
            )
        }
    }

    func clearAll() {
        queue.sync {
            guard let db else { return }
            sqlite3_exec(db, "DELETE FROM split_segments; DELETE FROM vpn_sessions;", nil, nil, nil)
        }
    }

    func pruneOlderThan(days: Int, now: Date = Date()) {
        guard days > 0 else { return }
        let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86400).timeIntervalSince1970
        queue.sync {
            guard let db else { return }
            let deleteSegments = """
            DELETE FROM split_segments
            WHERE session_id IN (SELECT id FROM vpn_sessions WHERE is_active = 0 AND ended_at < ?);
            """
            var segStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, deleteSegments, -1, &segStmt, nil) == SQLITE_OK {
                sqlite3_bind_double(segStmt, 1, cutoff)
                sqlite3_step(segStmt)
                sqlite3_finalize(segStmt)
            }
            let deleteSessions = "DELETE FROM vpn_sessions WHERE is_active = 0 AND ended_at < ?;"
            var sessStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, deleteSessions, -1, &sessStmt, nil) == SQLITE_OK {
                sqlite3_bind_double(sessStmt, 1, cutoff)
                sqlite3_step(sessStmt)
                sqlite3_finalize(sessStmt)
            }
        }
    }

    func loadReport(start: Date, end: Date, title: String, calendar: Calendar = .current) -> StatsReport {
        queue.sync {
            guard db != nil, end >= start else {
                return StatsReport(title: title, start: start, end: end, totals: .empty, daily: [], sessions: [])
            }
            let totals = queryPeriod(start: start, end: end)
            let sessions = querySessions(start: start, end: end)

            var daily: [DailyStats] = []
            var cursor = calendar.startOfDay(for: start)
            while cursor <= end {
                let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) ?? cursor.addingTimeInterval(86400)
                let sliceStart = max(start, cursor)
                let sliceEnd = min(end, nextDay.addingTimeInterval(-0.001))
                if sliceEnd >= sliceStart {
                    let dayStats = queryPeriod(start: sliceStart, end: sliceEnd)
                    if dayStats.sessionCount > 0 || dayStats.totalSeconds > 0 {
                        daily.append(DailyStats(
                            date: cursor,
                            sessionCount: dayStats.sessionCount,
                            totalSeconds: dayStats.totalSeconds,
                            splitSeconds: dayStats.splitSeconds,
                            vpnRxBytes: dayStats.vpnRxBytes,
                            vpnTxBytes: dayStats.vpnTxBytes,
                            localRxBytes: dayStats.localRxBytes,
                            localTxBytes: dayStats.localTxBytes
                        ))
                    }
                }
                cursor = nextDay
            }

            return StatsReport(
                title: title,
                start: start,
                end: end,
                totals: totals,
                daily: daily,
                sessions: sessions
            )
        }
    }

    private func queryPeriod(start: Date, end: Date) -> PeriodStats {
        guard let db else { return .empty }
        let s = start.timeIntervalSince1970
        let e = end.timeIntervalSince1970
        guard e >= s else { return .empty }

        // 與區間 [s, e] 取交集，跨午夜／跨週／跨月也能精準切分時長。
        let sessionSQL = """
        SELECT
            COUNT(*),
            COALESCE(SUM(MAX(0.0, MIN(ended_at, ?) - MAX(started_at, ?))), 0.0),
            COALESCE(SUM(vpn_rx_bytes), 0),
            COALESCE(SUM(vpn_tx_bytes), 0),
            COALESCE(SUM(local_rx_bytes), 0),
            COALESCE(SUM(local_tx_bytes), 0)
        FROM vpn_sessions
        WHERE ended_at >= ? AND started_at <= ?;
        """
        var count = 0
        var totalSeconds = 0.0
        var vpnRx: UInt64 = 0
        var vpnTx: UInt64 = 0
        var localRx: UInt64 = 0
        var localTx: UInt64 = 0

        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sessionSQL, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_double(stmt, 1, e)
            sqlite3_bind_double(stmt, 2, s)
            sqlite3_bind_double(stmt, 3, s)
            sqlite3_bind_double(stmt, 4, e)
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = Int(sqlite3_column_int(stmt, 0))
                totalSeconds = sqlite3_column_double(stmt, 1)
                vpnRx = UInt64(max(0, sqlite3_column_int64(stmt, 2)))
                vpnTx = UInt64(max(0, sqlite3_column_int64(stmt, 3)))
                localRx = UInt64(max(0, sqlite3_column_int64(stmt, 4)))
                localTx = UInt64(max(0, sqlite3_column_int64(stmt, 5)))
            }
            sqlite3_finalize(stmt)
        }

        let splitSQL = """
        SELECT COALESCE(SUM(MAX(0.0, MIN(ended_at, ?) - MAX(started_at, ?))), 0.0)
        FROM split_segments
        WHERE ended_at >= ? AND started_at <= ?;
        """
        var splitSeconds = 0.0
        var splitStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, splitSQL, -1, &splitStmt, nil) == SQLITE_OK {
            sqlite3_bind_double(splitStmt, 1, e)
            sqlite3_bind_double(splitStmt, 2, s)
            sqlite3_bind_double(splitStmt, 3, s)
            sqlite3_bind_double(splitStmt, 4, e)
            if sqlite3_step(splitStmt) == SQLITE_ROW {
                splitSeconds = sqlite3_column_double(splitStmt, 0)
            }
            sqlite3_finalize(splitStmt)
        }

        return PeriodStats(
            sessionCount: count,
            totalSeconds: totalSeconds,
            splitSeconds: min(totalSeconds, splitSeconds),
            vpnRxBytes: vpnRx,
            vpnTxBytes: vpnTx,
            localRxBytes: localRx,
            localTxBytes: localTx
        )
    }

    private func queryRecentSessions(limit: Int) -> [SessionRecord] {
        let sql = """
        SELECT
            v.id, v.started_at, v.ended_at, v.vpn_iface, v.local_iface,
            v.vpn_rx_bytes, v.vpn_tx_bytes, v.local_rx_bytes, v.local_tx_bytes, v.is_active,
            COALESCE((SELECT SUM(MAX(0.0, s.ended_at - s.started_at)) FROM split_segments s WHERE s.session_id = v.id), 0.0)
        FROM vpn_sessions v
        ORDER BY v.started_at DESC
        LIMIT ?;
        """
        return fetchSessions(sql: sql) { stmt in
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }
    }

    private func querySessions(start: Date, end: Date) -> [SessionRecord] {
        let sql = """
        SELECT
            v.id, v.started_at, v.ended_at, v.vpn_iface, v.local_iface,
            v.vpn_rx_bytes, v.vpn_tx_bytes, v.local_rx_bytes, v.local_tx_bytes, v.is_active,
            COALESCE((SELECT SUM(MAX(0.0, MIN(s.ended_at, ?) - MAX(s.started_at, ?))) FROM split_segments s WHERE s.session_id = v.id AND s.ended_at >= ? AND s.started_at <= ?), 0.0)
        FROM vpn_sessions v
        WHERE v.ended_at >= ? AND v.started_at <= ?
        ORDER BY v.started_at ASC;
        """
        let s = start.timeIntervalSince1970
        let e = end.timeIntervalSince1970
        return fetchSessions(sql: sql) { stmt in
            sqlite3_bind_double(stmt, 1, e)
            sqlite3_bind_double(stmt, 2, s)
            sqlite3_bind_double(stmt, 3, s)
            sqlite3_bind_double(stmt, 4, e)
            sqlite3_bind_double(stmt, 5, s)
            sqlite3_bind_double(stmt, 6, e)
        }
    }

    private func fetchSessions(sql: String, bind: (OpaquePointer?) -> Void) -> [SessionRecord] {
        guard let db else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)

        var rows: [SessionRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            let started = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
            let ended = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
            let vpnIface = sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? "utun"
            let localIface = sqlite3_column_text(stmt, 4).map { String(cString: $0) }
            let vpnRx = UInt64(max(0, sqlite3_column_int64(stmt, 5)))
            let vpnTx = UInt64(max(0, sqlite3_column_int64(stmt, 6)))
            let localRx = UInt64(max(0, sqlite3_column_int64(stmt, 7)))
            let localTx = UInt64(max(0, sqlite3_column_int64(stmt, 8)))
            let isActive = sqlite3_column_int(stmt, 9) != 0
            let splitSecs = sqlite3_column_double(stmt, 10)
            rows.append(SessionRecord(
                id: id,
                startedAt: started,
                endedAt: ended,
                vpnInterface: vpnIface,
                localInterface: localIface,
                splitSeconds: splitSecs,
                vpnRxBytes: vpnRx,
                vpnTxBytes: vpnTx,
                localRxBytes: localRx,
                localTxBytes: localTx,
                isActive: isActive
            ))
        }
        return rows
    }
}

/// 追蹤進行中的 VPN 連線、分流區段與介面流量差值，定期寫入 SQLite。
final class StatsTracker {
    private let store: StatsStore
    private var sessionId: Int64?
    private var splitSegmentId: Int64?
    private var trackedVpnIface: String?
    private var trackedLocalIface: String?
    private var lastVpnBytes: InterfaceBytes?
    private var lastLocalBytes: InterfaceBytes?
    private var accVpnRx: UInt64 = 0
    private var accVpnTx: UInt64 = 0
    private var accLocalRx: UInt64 = 0
    private var accLocalTx: UInt64 = 0
    private var lastFlush: Date = .distantPast

    init(store: StatsStore) {
        self.store = store
    }

    func record(
        vpnUp: Bool,
        vpnInterface: String?,
        localInterface: String?,
        isSplit: Bool,
        trackTraffic: Bool = true,
        now: Date = Date()
    ) -> Bool {
        guard vpnUp, let vpnIface = vpnInterface, !vpnIface.isEmpty else {
            return finishSession(at: now)
        }

        var changed = false
        if sessionId == nil || trackedVpnIface != vpnIface {
            if sessionId != nil {
                _ = finishSession(at: now)
            }
            sessionId = store.startSession(at: now, vpnInterface: vpnIface, localInterface: localInterface)
            trackedVpnIface = vpnIface
            trackedLocalIface = localInterface
            lastVpnBytes = trackTraffic ? NetTraffic.bytes(for: vpnIface) : nil
            lastLocalBytes = trackTraffic ? localInterface.flatMap { NetTraffic.bytes(for: $0) } : nil
            accVpnRx = 0
            accVpnTx = 0
            accLocalRx = 0
            accLocalTx = 0
            lastFlush = now
            changed = true
        } else if trackTraffic {
            let curVpn = NetTraffic.bytes(for: vpnIface)
            let dVpn = NetTraffic.delta(previous: lastVpnBytes, current: curVpn)
            accVpnRx &+= dVpn.rx
            accVpnTx &+= dVpn.tx
            lastVpnBytes = curVpn

            if let localInterface, !localInterface.isEmpty {
                if trackedLocalIface != localInterface {
                    trackedLocalIface = localInterface
                    lastLocalBytes = NetTraffic.bytes(for: localInterface)
                } else {
                    let curLocal = NetTraffic.bytes(for: localInterface)
                    let dLocal = NetTraffic.delta(previous: lastLocalBytes, current: curLocal)
                    accLocalRx &+= dLocal.rx
                    accLocalTx &+= dLocal.tx
                    lastLocalBytes = curLocal
                }
            }
        }

        if let sid = sessionId {
            if isSplit {
                if splitSegmentId == nil {
                    splitSegmentId = store.startSplitSegment(sessionId: sid, at: now)
                    changed = true
                } else if now.timeIntervalSince(lastFlush) >= 30, let segId = splitSegmentId {
                    store.updateSplitSegment(id: segId, endedAt: now, isActive: true)
                }
            } else if let segId = splitSegmentId {
                store.updateSplitSegment(id: segId, endedAt: now, isActive: false)
                splitSegmentId = nil
                changed = true
            }

            if changed || now.timeIntervalSince(lastFlush) >= 30 {
                store.updateSession(
                    id: sid,
                    endedAt: now,
                    localInterface: trackedLocalIface,
                    vpnRx: accVpnRx,
                    vpnTx: accVpnTx,
                    localRx: accLocalRx,
                    localTx: accLocalTx,
                    isActive: true
                )
                lastFlush = now
                changed = true
            }
        }
        return changed
    }

    @discardableResult
    func finishSession(at now: Date = Date()) -> Bool {
        guard let sid = sessionId else { return false }
        if let segId = splitSegmentId {
            store.updateSplitSegment(id: segId, endedAt: now, isActive: false)
            splitSegmentId = nil
        }
        store.updateSession(
            id: sid,
            endedAt: now,
            localInterface: trackedLocalIface,
            vpnRx: accVpnRx,
            vpnTx: accVpnTx,
            localRx: accLocalRx,
            localTx: accLocalTx,
            isActive: false
        )
        sessionId = nil
        trackedVpnIface = nil
        trackedLocalIface = nil
        lastVpnBytes = nil
        lastLocalBytes = nil
        return true
    }
}
