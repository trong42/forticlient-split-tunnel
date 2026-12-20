import AppKit
import SwiftUI

@MainActor
final class SetupGuideController: NSWindowController, NSWindowDelegate {
    static let shared = SetupGuideController()
    private let draft = SetupDraft()
    private weak var model: AppModel?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "設定內網網段"
        window.minSize = NSSize(width: 520, height: 620)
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
            draft.network = RouteDraft(model.config)
            draft.selection.selected = nil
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

final class SetupDraft: ObservableObject {
    @Published var network = RouteDraft(.default)
    @Published var error: String?
    let selection = RouteMapSelection()
}

struct SetupGuideView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var draft: SetupDraft
    var onFinished: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("先設定要走公司 VPN 的網段")
                    .font(.title2.weight(.semibold))
                Text("公開版沒有預設內網網段。至少填一個網段後才能啟用分流。測試目標可以留空，之後再到設定裡補。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                SplitRouteMap(model: model, draft: $draft.network, selection: draft.selection, setup: true)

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
        }
        .frame(minWidth: 520, minHeight: 620)
    }

    private func finish() {
        if let error = model.saveSetup(draft.network) {
            draft.error = error
            return
        }
        draft.error = nil
        onFinished()
    }
}
