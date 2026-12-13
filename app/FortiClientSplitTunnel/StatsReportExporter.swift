import Foundation

enum StatsReportExporter {
    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd (E)"
        f.locale = Locale(identifier: "zh_Hant_TW")
        return f
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()

    static func html(for report: StatsReport, generatedAt: Date = Date()) -> String {
        let totals = report.totals
        let splitPct = Int((totals.splitRatio * 100).rounded())
        let vpnTotal = totals.vpnRxBytes &+ totals.vpnTxBytes
        let localTotal = totals.localRxBytes &+ totals.localTxBytes

        let dailySection: String
        if report.daily.isEmpty {
            dailySection = ""
        } else {
            let maxSec = max(1.0, report.daily.map(\.totalSeconds).max() ?? 1.0)
            let rows = report.daily.map { day in
                let totalPct = min(100.0, (day.totalSeconds / maxSec) * 100.0)
                let splitOfDay = day.totalSeconds > 0 ? min(100.0, (day.splitSeconds / day.totalSeconds) * 100.0) : 0.0
                let dayPct = Int((day.splitRatio * 100).rounded())
                return """
                <tr>
                  <td>\(escape(dayFormatter.string(from: day.date)))</td>
                  <td class="num">\(day.sessionCount)</td>
                  <td class="num">\(escape(formatDuration(day.totalSeconds)))</td>
                  <td class="num">\(escape(formatDuration(day.splitSeconds))) (\(dayPct)%)</td>
                  <td class="bar-cell">
                    <div class="bar-track">
                      <div class="bar-total" style="width:\(String(format: "%.1f", totalPct))%">
                        <div class="bar-split" style="width:\(String(format: "%.1f", splitOfDay))%"></div>
                      </div>
                    </div>
                  </td>
                  <td class="num">\(escape(formatBytes(day.vpnRxBytes &+ day.vpnTxBytes)))</td>
                  <td class="num">\(escape(formatBytes(day.localRxBytes &+ day.localTxBytes)))</td>
                </tr>
                """
            }.joined(separator: "\n")

            dailySection = """
            <section>
              <h2>每日統計明細</h2>
              <p class="legend"><span class="dot green"></span>分流運作時間　<span class="dot orange"></span>未分流（全流量）</p>
              <table>
                <thead>
                  <tr>
                    <th>日期</th>
                    <th class="num">次數</th>
                    <th class="num">總連線</th>
                    <th class="num">分流時間</th>
                    <th>分佈圖</th>
                    <th class="num">VPN 流量</th>
                    <th class="num">本機流量</th>
                  </tr>
                </thead>
                <tbody>
                  \(rows)
                </tbody>
              </table>
            </section>
            """
        }

        let sessionRows: String
        if report.sessions.isEmpty {
            sessionRows = """
            <tr><td colspan="6" class="empty">此區間內沒有 VPN 連線紀錄。</td></tr>
            """
        } else {
            sessionRows = report.sessions.map { s in
                let endLabel = s.isActive ? "連線中" : shortTimeFormatter.string(from: s.endedAt)
                let pct = Int((s.splitRatio * 100).rounded())
                return """
                <tr>
                  <td>\(escape(shortTimeFormatter.string(from: s.startedAt)))</td>
                  <td>\(escape(endLabel))</td>
                  <td class="num">\(escape(formatDuration(s.duration)))</td>
                  <td class="num">\(escape(formatDuration(s.splitSeconds))) (\(pct)%)</td>
                  <td class="num">↓\(escape(formatBytes(s.vpnRxBytes))) / ↑\(escape(formatBytes(s.vpnTxBytes)))</td>
                  <td class="num">↓\(escape(formatBytes(s.localRxBytes))) / ↑\(escape(formatBytes(s.localTxBytes)))</td>
                </tr>
                """
            }.joined(separator: "\n")
        }

        return """
        <!DOCTYPE html>
        <html lang="zh-Hant">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>FortiClient VPN 統計報表 - \(escape(report.title))</title>
        <style>
          :root {
            --bg: #0f172a;
            --card: #1e293b;
            --border: rgba(255,255,255,0.1);
            --text: #f1f5f9;
            --muted: #94a3b8;
            --green: #22c55e;
            --orange: #f97316;
            --cyan: #14b8a6;
            --blue: #3b82f6;
          }
          @media print {
            :root {
              --bg: #ffffff;
              --card: #f8fafc;
              --border: #cbd5e1;
              --text: #0f172a;
              --muted: #475569;
            }
          }
          * { box-sizing: border-box; }
          body {
            margin: 0;
            padding: 32px 24px;
            background: var(--bg);
            color: var(--text);
            font-family: -apple-system, BlinkMacSystemFont, "PingFang TC", sans-serif;
            line-height: 1.5;
          }
          .wrap { max-width: 980px; margin: 0 auto; }
          header { display: flex; justify-content: space-between; align-items: flex-end; flex-wrap: wrap; gap: 12px; margin-bottom: 24px; }
          h1 { margin: 0; font-size: 24px; }
          .meta { color: var(--muted); font-size: 13px; }
          .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; margin-bottom: 28px; }
          .card { background: var(--card); border: 1px solid var(--border); border-radius: 12px; padding: 16px; }
          .card .label { color: var(--muted); font-size: 13px; margin-bottom: 4px; }
          .card .value { font-size: 24px; font-weight: 700; font-variant-numeric: tabular-nums; }
          .card .sub { color: var(--muted); font-size: 12px; margin-top: 4px; font-variant-numeric: tabular-nums; }
          section { margin-bottom: 28px; }
          h2 { font-size: 17px; margin: 0 0 10px; }
          .legend { font-size: 12px; color: var(--muted); margin: 0 0 10px; }
          .dot { display: inline-block; width: 9px; height: 9px; border-radius: 50%; margin-right: 5px; }
          .dot.green { background: var(--green); }
          .dot.orange { background: var(--orange); }
          table { width: 100%; border-collapse: collapse; background: var(--card); border: 1px solid var(--border); border-radius: 10px; overflow: hidden; font-size: 13px; }
          th, td { padding: 10px 12px; border-bottom: 1px solid var(--border); text-align: left; }
          th { color: var(--muted); font-weight: 600; background: rgba(255,255,255,0.03); }
          tr:last-child td { border-bottom: none; }
          .num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
          .bar-cell { width: 180px; }
          .bar-track { width: 100%; height: 10px; background: rgba(255,255,255,0.08); border-radius: 99px; overflow: hidden; }
          .bar-total { height: 100%; background: var(--orange); border-radius: 99px; overflow: hidden; }
          .bar-split { height: 100%; background: var(--green); }
          .empty { text-align: center; color: var(--muted); padding: 24px; }
        </style>
        </head>
        <body>
        <div class="wrap">
          <header>
            <div>
              <h1>FortiClient VPN 使用統計報表</h1>
              <div class="meta">區間：\(escape(report.title))（\(escape(dateTimeFormatter.string(from: report.start))) ～ \(escape(dateTimeFormatter.string(from: report.end)))）</div>
            </div>
            <div class="meta">產生時間：\(escape(dateTimeFormatter.string(from: generatedAt)))</div>
          </header>

          <div class="grid">
            <div class="card">
              <div class="label">VPN 總連線時間</div>
              <div class="value">\(escape(formatDuration(totals.totalSeconds)))</div>
              <div class="sub">共 \(totals.sessionCount) 次連線</div>
            </div>
            <div class="card">
              <div class="label">分流運作時間</div>
              <div class="value">\(escape(formatDuration(totals.splitSeconds)))</div>
              <div class="sub">佔總連線時間 \(splitPct)%</div>
            </div>
            <div class="card">
              <div class="label">VPN 介面流量</div>
              <div class="value">\(escape(formatBytes(vpnTotal)))</div>
              <div class="sub">↓ \(escape(formatBytes(totals.vpnRxBytes)))　↑ \(escape(formatBytes(totals.vpnTxBytes)))</div>
            </div>
            <div class="card">
              <div class="label">本機介面流量（連線期間）</div>
              <div class="value">\(escape(formatBytes(localTotal)))</div>
              <div class="sub">↓ \(escape(formatBytes(totals.localRxBytes)))　↑ \(escape(formatBytes(totals.localTxBytes)))</div>
            </div>
          </div>

          \(dailySection)

          <section>
            <h2>連線紀錄明細（共 \(report.sessions.count) 筆）</h2>
            <table>
              <thead>
                <tr>
                  <th>開始時間</th>
                  <th>結束時間</th>
                  <th class="num">連線時長</th>
                  <th class="num">分流時間</th>
                  <th class="num">VPN 流量</th>
                  <th class="num">本機流量</th>
                </tr>
              </thead>
              <tbody>
                \(sessionRows)
              </tbody>
            </table>
          </section>
        </div>
        </body>
        </html>
        """
    }

    static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    static func formatBytes(_ count: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: Int64(clamping: count))
    }
}
