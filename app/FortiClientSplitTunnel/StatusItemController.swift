import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let model: AppModel
    private let navigation = PanelNavigation()
    private let item: NSStatusItem
    private let popover = NSPopover()
    private var cancellable: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: 28)
        super.init()

        popover.contentSize = NSSize(width: 340, height: 520)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: StatusPanel(model: model, navigation: navigation)
        )

        navigation.onDesiredHeight = { [weak self] height in
            self?.resizePopover(to: height)
        }
        model.onTogglePopoverHotKey = { [weak self] in
            self?.togglePopover(nil)
        }
        model.onAppearanceChanged = { [weak self] mode in
            self?.applyAppearance(mode)
        }
        applyAppearance(model.config.appearance)

        if let button = item.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        cancellable = model.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.render()
            }
        }
        model.onNeedsSetup = { [weak self] in
            guard let self else { return }
            // 確認視窗剛關掉時立刻開導引，視窗可能還在後面。下一輪再拉到前面。
            DispatchQueue.main.async {
                SetupGuideController.shared.show(model: self.model)
            }
        }
        model.onSetupCompleted = {
            SetupGuideController.shared.close()
        }
        model.onVpnConnected = { [weak self] in
            guard let self else { return }
            if self.model.needsSetup {
                SetupGuideController.shared.show(model: self.model)
            } else {
                self.showPopover()
            }
        }
        render()
    }

    private func applyAppearance(_ mode: AppAppearanceMode) {
        let appearance: NSAppearance?
        switch mode {
        case .system: appearance = nil
        case .light: appearance = NSAppearance(named: .aqua)
        case .dark: appearance = NSAppearance(named: .darkAqua)
        }
        popover.appearance = appearance
        SettingsWindowController.shared.applyAppearance(appearance)
    }

    private func showPopover() {
        guard let button = item.button, !popover.isShown else { return }
        navigation.section = .overview
        syncMaxHeight(for: button)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
        popover.contentViewController?.view.window?.makeKey()
    }

    private func syncMaxHeight(for button: NSStatusBarButton) {
        let screenHeight = button.window?.screen?.visibleFrame.height
            ?? NSScreen.main?.visibleFrame.height
            ?? 800
        navigation.updateMaxScreenHeight(screenHeight)
    }

    private func resizePopover(to height: CGFloat) {
        guard abs(popover.contentSize.height - height) > 2 else { return }
        let target = NSSize(width: 340, height: height)
        if popover.isShown {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                popover.contentSize = target
            }
        } else {
            popover.contentSize = target
        }
    }

    private func render() {
        guard let button = item.button else { return }
        button.image = StatusIcon.image(for: model.phase)
        button.toolTip = model.headline
        button.setAccessibilityLabel(model.headline)
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            syncMaxHeight(for: button)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
            model.pollRoutes(health: .ifDue)
        }
    }
}
