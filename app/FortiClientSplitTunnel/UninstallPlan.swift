import Foundation

enum UninstallPlan {
    /// Root shell: restore routes, forget the installer receipt, then detach a
    /// process that deletes the app only after `pid` has exited.
    /// Returns nil when a path is not one this app is allowed to remove.
    static func shell(
        splitScript: String,
        configPath: String?,
        sudoUser: String,
        pid: Int32,
        bundlePath: String,
        supportPath: String,
        libraryLogsPath: String
    ) -> String? {
        guard pid > 0,
              isAppBundle(bundlePath),
              isSupportDirectory(supportPath),
              isLibraryLogs(libraryLogsPath),
              !splitScript.isEmpty,
              !sudoUser.isEmpty else {
            return nil
        }

        var off = "SUDO_USER=\(PrivilegeRunner.shQuote(sudoUser)) \(PrivilegeRunner.shQuote(splitScript)) off"
        if let configPath, !configPath.isEmpty {
            off += " --config \(PrivilegeRunner.shQuote(configPath))"
        }

        let cleanup = """
        trap '' HUP
        i=0
        while kill -0 "$FST_PID" 2>/dev/null && [ "$i" -lt 150 ]; do
          sleep 0.2
          i=$((i+1))
        done
        sleep 0.5
        case "$FST_BUNDLE" in
          *.app) ;;
          *) exit 1 ;;
        esac
        case "$FST_SUPPORT" in
          */Library/Application\\ Support/FortiClientSplitTunnel) ;;
          *) exit 1 ;;
        esac
        case "$FST_LOGS" in
          */Library/Logs/FortiClientSplitTunnel) ;;
          *) exit 1 ;;
        esac
        rm -rf -- "$FST_BUNDLE" "$FST_SUPPORT" "$FST_LOGS"
        """

        return """
        set -e
        export PATH=/usr/sbin:/usr/bin:/sbin:/bin
        \(off)
        pkgutil --forget com.tingrong.FortiClientSplitTunnel || true
        FST_PID=\(pid)
        FST_BUNDLE=\(PrivilegeRunner.shQuote(bundlePath))
        FST_SUPPORT=\(PrivilegeRunner.shQuote(supportPath))
        FST_LOGS=\(PrivilegeRunner.shQuote(libraryLogsPath))
        /usr/bin/perl -MPOSIX=setsid -e 'fork and exit; setsid(); fork and exit; exec @ARGV' /bin/bash -c \(PrivilegeRunner.shQuote(cleanup)) </dev/null >/dev/null 2>&1
        """
    }

    static func isAppBundle(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        return url.path != "/" && url.pathExtension == "app" && !url.path.contains("\n")
    }

    static func isSupportDirectory(_ path: String) -> Bool {
        hasSuffix(path, "Library/Application Support/FortiClientSplitTunnel")
    }

    static func isLibraryLogs(_ path: String) -> Bool {
        hasSuffix(path, "Library/Logs/FortiClientSplitTunnel")
    }

    private static func hasSuffix(_ path: String, _ suffix: String) -> Bool {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return standardized.hasSuffix("/" + suffix) && !standardized.contains("\n")
    }
}
