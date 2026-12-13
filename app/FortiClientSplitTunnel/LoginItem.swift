import Foundation
import ServiceManagement

enum LoginItem {
    static func setEnabled(_ enabled: Bool) -> String {
        let service = SMAppService.mainApp
        if enabled {
            if service.status == .enabled {
                return "已加入登入項目。"
            }
            do {
                try service.register()
            } catch {
                return "無法加入登入項目：\(error.localizedDescription)。若 App 不在「應用程式」資料夾，系統可能會拒絕。"
            }
        } else if service.status != .notRegistered {
            do {
                try service.unregister()
            } catch {
                return "無法移除登入項目：\(error.localizedDescription)"
            }
        }
        return describe(service.status)
    }

    /// 卸載前先移出登入項目，避免 App 被刪掉之後系統又把它打開。
    static func disableForUninstall() -> String {
        let message = setEnabled(false)
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            let status = SMAppService.mainApp.status
            if status == .notRegistered || status == .notFound { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        _ = Shell.run("/usr/bin/osascript", [
            "-e",
            "tell application \"System Events\" to delete login item \"FortiClientSplitTunnel\"",
        ])
        return message
    }

    private static func describe(_ status: SMAppService.Status) -> String {
        switch status {
        case .enabled:
            return "已加入登入項目。"
        case .requiresApproval:
            return "請到「系統設定 > 一般 > 登入項目與擴充功能」允許這個 App。"
        case .notRegistered:
            return "未加入登入項目。"
        case .notFound:
            return "系統找不到這個 App 的登入項目。"
        @unknown default:
            return "登入項目狀態：\(status)."
        }
    }
}
