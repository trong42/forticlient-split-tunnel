import AppKit
import SwiftUI

@MainActor
final class SetupGuideController: NSWindowController, NSWindowDelegate {
    static let shared = SetupGuideController()
    private let draft = SetupDraft()
    private weak var model: AppModel?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "設定內網網段"
        window.minSize = NSSize(width: 480, height: 520)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(model: AppModel) {
        self.model = model
        if window?.isVisible != true {
            draft.cidrs = ConfigText.format(model.config.internalCidrs)
            draft.targets = ConfigText.format(model.config.targets)
            draft.pin = model.config.pinVpnDns
            draft.error = nil
        }
        window?.appearance = NSAppearance(named: .darkAqua)
        window?.contentViewController = NSHostingController(
            rootView: SetupGuideView(model: model, draft: draft) { [weak self] in
                self?.close()
            }
        )
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.orderFrontRegardless()
        window?.makeKeyAndOrderFront(nil)
        AppLog.event("打開設定導引")
    }
}

/// 空白欄位裡的範例。只是提示，不會寫進設定。
enum SetupExample {
    static let cidrs = "10.1.2.0/24\n10.8.0.0/16"
    static let targets = "10.1.2.3:443\n10.1.2.4"
}

struct ExampleEditor: View {
    @Binding var text: String
    var example: String
    var height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .frame(height: height)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(example)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
        }
        .padding(6)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.14), lineWidth: 1))
    }
}

final class SetupDraft: ObservableObject {
    @Published var cidrs = ""
    @Published var targets = ""
    @Published var pin = true
    @Published var error: String?
}

struct SetupGuideView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: SetupDraft
    var onFinished: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("先設定要走公司 VPN 的網段")
                .font(.title2.weight(.semibold))
            Text("公開版沒有預設內網網段。至少填一個網段後才能啟用分流。測試目標可以留空，之後再到設定裡補。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("包含 10.0.0.0/8", isOn: binding(for: "10.0.0.0/8"))
            Toggle("包含 172.16.0.0/12", isOn: binding(for: "172.16.0.0/12"))

            Text("內網網段，一行一個")
                .font(.headline)
            ExampleEditor(text: $draft.cidrs, example: SetupExample.cidrs, height: 90)

            Toggle("把 VPN DNS 固定走 VPN", isOn: $draft.pin)

            Text("內網測試目標（可留空）")
                .font(.headline)
            Text("一行一個 IP 或 IP:port。有 port 時只測 TCP。")
                .font(.caption)
                .foregroundStyle(.secondary)
            ExampleEditor(text: $draft.targets, example: SetupExample.targets, height: 70)

            if let error = draft.error ?? model.formError, !error.isEmpty {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("匯入設定") { model.importSettings() }
                Spacer()
                Button("開始使用") { finish() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 480, minHeight: 520)
    }

    private func binding(for cidr: String) -> Binding<Bool> {
        Binding(
            get: { lines.contains(cidr) },
            set: { enabled in
                var next = lines
                if enabled {
                    if !next.contains(cidr) { next.insert(cidr, at: 0) }
                } else {
                    next.removeAll { $0 == cidr }
                }
                draft.cidrs = next.joined(separator: "\n")
            }
        )
    }

    private var lines: [String] {
        draft.cidrs
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func finish() {
        if let error = model.saveSetup(cidrs: draft.cidrs, targets: draft.targets, pinVPNDns: draft.pin) {
            draft.error = error
            return
        }
        draft.error = nil
        onFinished()
    }
}
