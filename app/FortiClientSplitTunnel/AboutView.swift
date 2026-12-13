import AppKit
import SwiftUI

@MainActor
final class AboutWindowController: NSWindowController {
    static let shared = AboutWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "關於 FortiClient 分流"
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(configURL: URL) {
        let view = AboutView(configURL: configURL)
            .preferredColorScheme(.dark)
        window?.contentViewController = NSHostingController(rootView: view)
        window?.center()
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct AboutView: View {
    let configURL: URL

    private var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "FortiClient 分流"
    }

    private let repoURL = URL(string: "https://github.com/trong42/forticlient-split-tunnel")!
    private let releasesURL = URL(string: "https://github.com/trong42/forticlient-split-tunnel/releases")!
    private let mailURL = URL(string: "mailto:trong42@gmail.com")!

    var body: some View {
        VStack(spacing: 14) {
            headerSection
            Divider().opacity(0.5)
            legendSection
            Divider().opacity(0.5)
            linksSection
            Divider().opacity(0.5)
            footerSection
        }
        .padding(20)
        .frame(width: 380)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerSection: some View {
        VStack(spacing: 6) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 76, height: 76)
            }
            Text(displayName)
                .font(.title3.weight(.semibold))
            Text("版本 \(AppVersion.marketing)（Build \(AppVersion.build)）")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("讓公司內網流量走 FortiClient VPN，一般上網走本機網路。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
        }
    }

    private var legendSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("選單列狀態圖例")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            legendRow(StatusIcon.color(for: .vpnDown), "灰點", "VPN 未連線")
            legendRow(StatusIcon.color(for: .fullTunnel), "橘點", "VPN 已連，一般上網仍走公司隧道")
            legendRow(StatusIcon.color(for: .healthy), "綠點", "分流運作中")
            legendRow(StatusIcon.color(for: .needsReapply), "紅點", "路由被改回或檢查失敗")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendRow(_ nsColor: NSColor, _ name: String, _ desc: String) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(nsColor: nsColor))
                .frame(width: 9, height: 9)
                .overlay(Circle().stroke(Color.white.opacity(0.45), lineWidth: 1))
            Text(name)
                .font(.callout.weight(.medium))
                .frame(width: 32, alignment: .leading)
            Text(desc)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本機路徑與專案")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                actionButton("打開設定檔", systemImage: "doc.text") {
                    NSWorkspace.shared.activateFileViewerSelecting([configURL])
                }
                actionButton("打開 Log 資料夾", systemImage: "folder") {
                    NSWorkspace.shared.open(AppLog.directory)
                }
            }
            HStack(spacing: 8) {
                actionButton("GitHub 專案", systemImage: "chevron.left.forwardslash.chevron.right") {
                    NSWorkspace.shared.open(repoURL)
                }
                actionButton("版本更新紀錄", systemImage: "tag") {
                    NSWorkspace.shared.open(releasesURL)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func actionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
    }

    private var footerSection: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Text("© 2026 Ting Rong · MIT License")
                Text("·")
                Link("trong42@gmail.com", destination: mailURL)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text("適用於 Apple Silicon · macOS 14 以上")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}
