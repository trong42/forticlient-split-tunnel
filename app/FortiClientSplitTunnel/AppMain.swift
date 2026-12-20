import AppKit

@main
enum AppMain {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            AppDelegate.shared = delegate
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            app.run()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate?
    let model = AppModel()
    var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !others.isEmpty {
            NSApp.terminate(nil)
            return
        }
        installAppMenu()
        statusController = StatusItemController(model: model)
        model.start()
        if model.needsSetup {
            SetupGuideController.shared.show(model: model)
        }
    }

    /// 結束前若分流還在，先停用；取消或失敗就不結束。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if statusController == nil { return .terminateNow }
        if model.busy {
            model.alert = "目前有動作在進行，請等它完成再結束。"
            return .terminateCancel
        }
        guard model.needsRestoreBeforeQuit() else { return .terminateNow }
        model.restoreBeforeQuit { ok in
            NSApp.reply(toApplicationShouldTerminate: ok)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    @objc func showAbout(_ sender: Any?) {
        SettingsWindowController.shared.show(model: model, category: .about)
    }

    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.show(model: model, category: .general)
    }

    private func installAppMenu() {
        let appMenu = NSMenu()
        let about = NSMenuItem(title: "關於 FortiClient 分流", action: #selector(showAbout(_:)), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        let settings = NSMenuItem(title: "設定…", action: #selector(showSettings(_:)), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "結束 FortiClient 分流", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let root = NSMenu()
        let item = NSMenuItem()
        item.submenu = appMenu
        root.addItem(item)
        NSApp.mainMenu = root
    }
}
