import Foundation

enum PasswordlessHelper {
    static let protectedDir = "/Library/Application Support/FortiClientSplitTunnel"
    static let protectedScript = "/Library/Application Support/FortiClientSplitTunnel/forticlient-split-tunnel.sh"
    static let sudoersFile = "/etc/sudoers.d/forticlient-split-tunnel"

    /// sudoers 規則中空白必須用反斜線跳脫。
    private static let sudoersCommand = "/Library/Application\\ Support/FortiClientSplitTunnel/forticlient-split-tunnel.sh"

    /// 檢查目前使用者是否已取得免密碼執行受保護腳本的授權。
    static func isAuthorized() -> Bool {
        guard FileManager.default.isExecutableFile(atPath: protectedScript) else {
            return false
        }
        let (code, _, _) = Shell.run("/usr/bin/sudo", ["-n", "-l", protectedScript])
        return code == 0
    }

    /// 檢查受保護的系統腳本是否與 App 內建版本相同（避免 App 升級後仍執行舊腳本）。
    static func scriptMatchesBundle(_ bundleScript: URL) -> Bool {
        FileManager.default.contentsEqual(atPath: protectedScript, andPath: bundleScript.path)
    }

    static func enableShell(sourceScript: String, username: String) -> String? {
        guard !username.isEmpty,
              !username.contains(where: { $0.isWhitespace || $0 == ":" || $0 == "#" }),
              FileManager.default.fileExists(atPath: sourceScript) else {
            return nil
        }
        let rule = "\(username) ALL=(root) NOPASSWD: \(sudoersCommand)"
        return """
        set -e
        export PATH=/usr/sbin:/usr/bin:/sbin:/bin
        install -d -o root -g wheel -m 755 \(PrivilegeRunner.shQuote(protectedDir))
        install -o root -g wheel -m 755 \(PrivilegeRunner.shQuote(sourceScript)) \(PrivilegeRunner.shQuote(protectedScript))
        TMP_SUDO=$(mktemp /tmp/fst-sudoers.XXXXXX)
        trap 'rm -f "$TMP_SUDO"' EXIT
        printf '%s\\n' \(PrivilegeRunner.shQuote(rule)) > "$TMP_SUDO"
        chmod 440 "$TMP_SUDO"
        visudo -cf "$TMP_SUDO" >/dev/null
        install -o root -g wheel -m 440 "$TMP_SUDO" \(PrivilegeRunner.shQuote(sudoersFile))
        """
    }

    static func disableShell() -> String {
        """
        set -e
        export PATH=/usr/sbin:/usr/bin:/sbin:/bin
        rm -f \(PrivilegeRunner.shQuote(sudoersFile))
        rm -rf \(PrivilegeRunner.shQuote(protectedDir))
        """
    }

    /// 嘗試以 sudo -n 免密碼執行；若尚未授權或需要密碼則回傳 nil 交由一般授權流程處理。
    static func runIfAuthorized(command: String, configPath: String) -> Result<String, PrivilegeError>? {
        guard isAuthorized() else { return nil }
        let (code, output, error) = Shell.run(
            "/usr/bin/sudo",
            ["-n", protectedScript, command, "--config", configPath]
        )
        let combined = [output, error].filter { !$0.isEmpty }.joined(separator: "\n")
        if code == 0 {
            return .success(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if combined.localizedCaseInsensitiveContains("password is required")
            || combined.localizedCaseInsensitiveContains("not allowed to execute") {
            return nil
        }
        return .failure(.failed(combined))
    }
}
