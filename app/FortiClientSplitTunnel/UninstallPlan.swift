import Foundation

enum UninstallPlan {
    /// Root shell: restore routes, forget the installer receipt, unregister the
    /// bundle from Launch Services, then delete it. The app is still running;
    /// deleting the bundle is what removes the icon in 應用程式 and 啟動台.
    /// Returns nil when a path is not one this app is allowed to remove.
    static func shell(
        splitScript: String,
        configPath: String?,
        sudoUser: String,
        bundlePath: String,
        supportPath: String,
        libraryLogsPath: String
    ) -> String? {
        guard isAppBundle(bundlePath),
              isSupportDirectory(supportPath),
              isLibraryLogs(libraryLogsPath),
              !splitScript.isEmpty,
              !sudoUser.isEmpty else {
            return nil
        }

        var off = "export SUDO_USER=\(PrivilegeRunner.shQuote(sudoUser)); \(PrivilegeRunner.shQuote(splitScript)) off"
        if let configPath, !configPath.isEmpty {
            off += " --config \(PrivilegeRunner.shQuote(configPath))"
        }

        return #"""
        set -e
        export PATH=/usr/sbin:/usr/bin:/sbin:/bin
        \#(off)
        pkgutil --forget com.tingrong.FortiClientSplitTunnel || true
        /usr/bin/sudo -u "$SUDO_USER" /usr/sbin/pkgutil --forget com.tingrong.FortiClientSplitTunnel || true
        FST_BUNDLE=\#(PrivilegeRunner.shQuote(bundlePath))
        FST_SUPPORT=\#(PrivilegeRunner.shQuote(supportPath))
        FST_LOGS=\#(PrivilegeRunner.shQuote(libraryLogsPath))
        norm_support=${FST_SUPPORT// /_}
        norm_logs=${FST_LOGS// /_}
        case "$FST_BUNDLE" in
          *.app) ;;
          *) exit 1 ;;
        esac
        case "$norm_support" in
          */Library/Application_Support/FortiClientSplitTunnel) ;;
          *) exit 1 ;;
        esac
        case "$norm_logs" in
          */Library/Logs/FortiClientSplitTunnel) ;;
          *) exit 1 ;;
        esac
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$FST_BUNDLE" || true
        rm -f /etc/sudoers.d/forticlient-split-tunnel
        rm -rf -- "$FST_BUNDLE" "$FST_SUPPORT" "$FST_LOGS" "/Library/Application Support/FortiClientSplitTunnel"
        """#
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
