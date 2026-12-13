import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let model: AppModel
    private let item: NSStatusItem
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var cancellable: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        popover.contentSize = NSSize(width: 360, height: 540)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: StatusPanel(model: model))

        if let button = item.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        model.openSettings = { [weak self] in
            self?.popover.performClose(nil)
            self?.showSettings()
        }
        cancellable = model.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                self?.render()
            }
        }
        render()
    }

    func showSettings() {
        NSApp.activate()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "FortiClient 分流設定"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.setContentSize(NSSize(width: 520, height: 560))
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        model.beginEditing()
        if settingsWindow?.isVisible != true {
            settingsWindow?.center()
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func render() {
        guard let button = item.button else { return }
        let image = Self.dot(Self.color(for: model.phase))
        image.isTemplate = false
        button.image = image
        button.toolTip = model.headline
        button.setAccessibilityLabel(model.headline)
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            model.pollRoutes(health: .ifDue)
        }
    }

    private static func color(for phase: StatusPhase) -> NSColor {
        switch phase {
        case .vpnDown:
            return .systemGray
        case .fullTunnel:
            return .systemOrange
        case .healthy:
            return .systemGreen
        case .needsReapply, .checkFailed:
            return .systemRed
        }
    }

    private static func dot(_ color: NSColor) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
