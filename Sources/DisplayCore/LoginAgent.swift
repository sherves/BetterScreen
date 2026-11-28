import Foundation
import Darwin

/// 登录时启动：管理 ~/Library/LaunchAgents/com.betterscreen.app.plist
/// Run the installed app directly and keep it running throughout the login session.
public enum LoginAgent {
    public static let label = "com.betterscreen.app"
    static let legacyLabel = "com.holmes.displayfocus"

    public static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    private static var legacyPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(legacyLabel).plist")
    }
    public static var isInstalled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    /// 从 .app 运行时用当前路径，否则（如 CLI）默认 /Applications/BetterScreen.app
    public static var appPath: String {
        let b = Bundle.main.bundlePath
        return b.hasSuffix(".app") ? b : "/Applications/BetterScreen.app"
    }
    private static var domain: String { "gui/\(getuid())" }

    /// 检查当前登录会话的 launchd 是否已托管本 LaunchAgent（用于判断是否会自动拉起）
    public static var isManagedByLaunchd: Bool {
        Proc.run("/bin/launchctl", ["print", "\(domain)/\(label)"]).status == 0
    }

    /// 若存在旧版 DisplayFocus LaunchAgent（文件、悬空符号链接或已加载任务），先迁移恢复状态再安全卸载移除，避免断联黑屏或双开冲突
    private static func retireLegacyAgentIfPresent() {
        var st = stat()
        let plistEntryExists = (Darwin.lstat(legacyPlistURL.path, &st) == 0)
        let jobLoaded = (Proc.run("/bin/launchctl", ["print", "\(domain)/\(legacyLabel)"]).status == 0)
        guard plistEntryExists || jobLoaded else { return }
        DisplayTrial.migrateLegacyIfNeeded()
        HeadlessMode.migrateLegacyIfNeeded()
        Proc.run("/bin/launchctl", ["bootout", "\(domain)/\(legacyLabel)"])
        if plistEntryExists {
            _ = Darwin.unlink(legacyPlistURL.path)
        }
    }

    /// 写入 plist 并 bootstrap；返回非致命警告（文件已写入，下次登录仍会生效）
    @discardableResult
    public static func enable() throws -> String? {
        try writeConfiguration()
        retireLegacyAgentIfPresent()
        Proc.run("/bin/launchctl", ["bootout", "\(domain)/\(label)"])          // 已加载则先卸载，忽略错误
        let r = Proc.run("/bin/launchctl", ["bootstrap", domain, plistURL.path])
        return r.status == 0 ? nil : "launchctl bootstrap 返回 \(r.status)：\(r.output)（文件已写入，下次登录生效）"
    }

    private static func writeConfiguration() throws {
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": [appPath + "/Contents/MacOS/BetterScreen"],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "KeepAlive": true,
            "ThrottleInterval": 10,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        if (try? Data(contentsOf: plistURL)) != data { try data.write(to: plistURL, options: .atomic) }
    }

    /// Maintain next-login configuration without spawning a second app process.
    public static func ensureEnabled() throws {
        try writeConfiguration()
        retireLegacyAgentIfPresent()
    }

    public static func disable() throws {
        Proc.run("/bin/launchctl", ["bootout", "\(domain)/\(label)"])
        if isInstalled { try FileManager.default.removeItem(at: plistURL) }
    }
}
