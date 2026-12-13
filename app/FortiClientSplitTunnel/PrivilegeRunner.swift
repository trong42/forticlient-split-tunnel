import Foundation

enum PrivilegeError: Error, Sendable {
    case cancelled
    case failed(String)

    var message: String {
        switch self {
        case .cancelled:
            return "已取消授權，路由沒有變更。"
        case .failed(let raw):
            if raw.contains("Could not detect VPN") {
                return "找不到 FortiClient 的 VPN 介面。請先連上 VPN。"
            }
            if raw.contains("Could not detect local") {
                return "找不到家裡的網路閘道。"
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "授權或腳本執行失敗。詳情在 logs/app/events.log。"
            }
            return trimmed.count > 500 ? String(trimmed.prefix(500)) + "…" : trimmed
        }
    }

    var logText: String {
        switch self {
        case .cancelled:
            return "cancelled"
        case .failed(let raw):
            return raw
        }
    }
}

enum PrivilegeRunner {
    static func shQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func run(command: String) -> Result<String, PrivilegeError> {
        let wrapped = "export PATH=/usr/sbin:/usr/bin:/sbin:/bin; \(command)"
        let escaped = wrapped
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        do shell script "\(escaped)" with administrator privileges with prompt "FortiClient 分流需要管理員密碼才能修改路由"
        """
        let (code, output, error) = Shell.run("/usr/bin/osascript", ["-e", source])
        if code == 0 {
            return .success(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let combined = [output, error].filter { !$0.isEmpty }.joined(separator: "\n")
        if combined.contains("(-128)") || combined.localizedCaseInsensitiveContains("User canceled") {
            return .failure(.cancelled)
        }
        return .failure(.failed(combined))
    }
}
