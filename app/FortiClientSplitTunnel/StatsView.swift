import AppKit
import SwiftUI

private enum StatsPeriod: String, CaseIterable, Identifiable {
    case today = "今日"
    case week = "本週"
    case month = "本月"

    var id: String { rawValue }
}

private enum ExportRangeMode: String, CaseIterable, Identifiable {
    case day = "單日"
    case month = "每月"
    case year = "每年"
    case custom = "自訂區間"

    var id: String { rawValue }
}

private final class StatsViewState: ObservableObject {
    @Published var period: StatsPeriod = .today
    @Published var showExport = false
    @Published var exportMode: ExportRangeMode = .month
    @Published var anchorDate = Date()
    @Published var customStart = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
    @Published var customEnd = Date()
    @Published var exportStatus: String?
}

struct StatsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var state = StatsViewState()

    private var stats: PeriodStats {
        switch state.period {
        case .today: return model.statsSummary.today
        case .week: return model.statsSummary.week
        case .month: return model.statsSummary.month
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("統計區間", selection: $state.period) {
                    ForEach(StatsPeriod.allCases) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Button {
                    state.showExport.toggle()
                } label: {
                    Label("匯出", systemImage: "square.and.arrow.up")
                        .font(.callout)
                }
                .buttonStyle(.bordered)
                .help("匯出 HTML 統計報表")

                Button {
                    model.refreshStats()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .help("重新整理統計")
            }

            if state.showExport {
                exportPanel
            }

            summaryGrid

            Divider().opacity(0.5)

            HStack {
                Text("最近連線紀錄")
                    .font(.headline)
                Spacer()
                if !model.statsSummary.recentSessions.isEmpty {
                    Button("清除") {
                        confirmClear()
                    }
                    .foregroundStyle(.red)
                    .buttonStyle(.borderless)
                    .font(.callout)
                }
            }

            if model.statsSummary.recentSessions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text("目前還沒有 VPN 連線紀錄")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("連上 FortiClient VPN 後，會自動記錄上線時間、分流比例與介面流量。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(model.statsSummary.recentSessions) { session in
                        SessionRowView(session: session)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            statCard(
                title: "\(state.period.rawValue)連線",
                value: StatsFormat.duration(stats.totalSeconds),
                detail: "共 \(stats.sessionCount) 次",
                accent: Color(nsColor: StatusIcon.vpnColor)
            )
            statCard(
                title: "分流時間",
                value: StatsFormat.duration(stats.splitSeconds),
                detail: "佔比 \(Int((stats.splitRatio * 100).rounded()))%",
                accent: Color(nsColor: StatusIcon.color(for: .healthy))
            )
            statCard(
                title: "VPN 流量",
                value: StatsFormat.bytes(stats.vpnRxBytes &+ stats.vpnTxBytes),
                detail: "↓\(StatsFormat.bytes(stats.vpnRxBytes)) ↑\(StatsFormat.bytes(stats.vpnTxBytes))",
                accent: Color(nsColor: StatusIcon.vpnColor)
            )
            statCard(
                title: "本機流量",
                value: StatsFormat.bytes(stats.localRxBytes &+ stats.localTxBytes),
                detail: "↓\(StatsFormat.bytes(stats.localRxBytes)) ↑\(StatsFormat.bytes(stats.localTxBytes))",
                accent: Color(nsColor: StatusIcon.homeColor)
            )
        }
    }

    private func statCard(title: String, value: String, detail: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
        )
    }

    private var exportPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("匯出類型", selection: $state.exportMode) {
                ForEach(ExportRangeMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch state.exportMode {
            case .day:
                DatePicker("選擇日期", selection: $state.anchorDate, displayedComponents: .date)
                    .font(.callout)
            case .month:
                DatePicker("選擇月份中的任一天", selection: $state.anchorDate, displayedComponents: .date)
                    .font(.callout)
            case .year:
                DatePicker("選擇年份中的任一天", selection: $state.anchorDate, displayedComponents: .date)
                    .font(.callout)
            case .custom:
                DatePicker("開始日期", selection: $state.customStart, displayedComponents: .date)
                    .font(.callout)
                DatePicker("結束日期", selection: $state.customEnd, displayedComponents: .date)
                    .font(.callout)
            }

            HStack {
                Button("產生並匯出 HTML…") {
                    exportHTMLReport()
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Button("收起") {
                    state.showExport = false
                }
                .buttonStyle(.borderless)
                .font(.callout)
            }

            if let status = state.exportStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.1), lineWidth: 1))
        )
    }

    private func exportHTMLReport() {
        let cal = Calendar.current
        let start: Date
        let end: Date
        let title: String
        let fileTag: String
        let df = DateFormatter()

        switch state.exportMode {
        case .day:
            start = cal.startOfDay(for: state.anchorDate)
            end = cal.date(byAdding: .day, value: 1, to: start)?.addingTimeInterval(-1) ?? start
            df.dateFormat = "yyyy-MM-dd"
            let d = df.string(from: start)
            title = "單日（\(d)）"
            fileTag = d
        case .month:
            let interval = cal.dateInterval(of: .month, for: state.anchorDate)
            start = interval?.start ?? cal.startOfDay(for: state.anchorDate)
            end = interval?.end.addingTimeInterval(-1) ?? state.anchorDate
            df.dateFormat = "yyyy-MM"
            let m = df.string(from: start)
            title = "每月（\(m)）"
            fileTag = m
        case .year:
            let interval = cal.dateInterval(of: .year, for: state.anchorDate)
            start = interval?.start ?? cal.startOfDay(for: state.anchorDate)
            end = interval?.end.addingTimeInterval(-1) ?? state.anchorDate
            df.dateFormat = "yyyy"
            let y = df.string(from: start)
            title = "每年（\(y)）"
            fileTag = y
        case .custom:
            let s0 = min(state.customStart, state.customEnd)
            let e0 = max(state.customStart, state.customEnd)
            start = cal.startOfDay(for: s0)
            let eStart = cal.startOfDay(for: e0)
            end = cal.date(byAdding: .day, value: 1, to: eStart)?.addingTimeInterval(-1) ?? eStart
            df.dateFormat = "yyyy-MM-dd"
            let sStr = df.string(from: start)
            let eStr = df.string(from: eStart)
            title = "自訂區間（\(sStr) ～ \(eStr)）"
            fileTag = "\(sStr)_to_\(eStr)"
        }

        let panel = NSSavePanel()
        panel.nameFieldStringValue = "forticlient-vpn-report-\(fileTag).html"
        panel.allowedContentTypes = [.html]
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let report = model.statsStore.loadReport(start: start, end: end, title: title, calendar: cal)
        let html = StatsReportExporter.html(for: report)
        do {
            try html.write(to: destURL, atomically: true, encoding: .utf8)
            state.exportStatus = "已匯出：\(destURL.lastPathComponent)"
            NSWorkspace.shared.open(destURL)
        } catch {
            state.exportStatus = "匯出失敗：\(error.localizedDescription)"
        }
    }

    private func confirmClear() {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "要清除所有統計紀錄嗎？"
        alert.informativeText = "這會刪除歷史的 VPN 連線時長與流量統計，無法復原。"
        alert.addButton(withTitle: "清除")
        alert.addButton(withTitle: "取消")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn {
            model.clearStats()
        }
    }
}

private struct SessionRowView: View {
    let session: SessionRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if session.isActive {
                    Circle()
                        .fill(Color(nsColor: StatusIcon.color(for: .healthy)))
                        .frame(width: 6, height: 6)
                }
                Text(StatsFormat.range(start: session.startedAt, end: session.endedAt, active: session.isActive))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                Spacer()
                Text(StatsFormat.duration(session.duration))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
            }

            HStack(spacing: 8) {
                Text("分流 \(Int((session.splitRatio * 100).rounded()))%")
                Spacer()
                Text("VPN \(StatsFormat.bytes(session.vpnRxBytes &+ session.vpnTxBytes))")
                Text("本機 \(StatsFormat.bytes(session.localRxBytes &+ session.localTxBytes))")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.white.opacity(0.035))
        )
    }
}

enum StatsFormat {
    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static func clockTime(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    static func bytes(_ count: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: Int64(clamping: count))
    }

    static func range(start: Date, end: Date, active: Bool) -> String {
        let s = dayTimeFormatter.string(from: start)
        if active { return "\(s) – 連線中" }
        let cal = Calendar.current
        let e = cal.isDate(start, inSameDayAs: end)
            ? timeFormatter.string(from: end)
            : dayTimeFormatter.string(from: end)
        return "\(s) – \(e)"
    }
}
