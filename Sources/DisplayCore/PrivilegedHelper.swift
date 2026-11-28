import Foundation
import Darwin
import notify
import CryptoKit

public struct PersistentPowerConfig: Codable, Equatable, Sendable {
    public var lidSleepDisabled: Bool
    public var updatedAt: TimeInterval?

    public init(lidSleepDisabled: Bool, updatedAt: TimeInterval? = nil) {
        self.lidSleepDisabled = lidSleepDisabled
        self.updatedAt = updatedAt
    }
}

public struct HelperStatus: Codable, Equatable, Sendable {
    public let installed: Bool
    public let running: Bool
    public let version: String?
    public let persistedLidSleepDisabled: Bool?
    public let actualLidSleepDisabled: Bool?
    public let reassertCount: Int
    public let lastReassertAt: TimeInterval?

    public init(
        installed: Bool,
        running: Bool,
        version: String?,
        persistedLidSleepDisabled: Bool?,
        actualLidSleepDisabled: Bool?,
        reassertCount: Int = 0,
        lastReassertAt: TimeInterval? = nil
    ) {
        self.installed = installed
        self.running = running
        self.version = version
        self.persistedLidSleepDisabled = persistedLidSleepDisabled
        self.actualLidSleepDisabled = actualLidSleepDisabled
        self.reassertCount = reassertCount
        self.lastReassertAt = lastReassertAt
    }

    public var needsUpdate: Bool {
        running && version != PrivilegedHelper.protocolVersion
    }
}

public enum PrivilegedHelperError: Error, CustomStringConvertible {
    case cancelled
    case binaryMissing(String)
    case installFailed(String)
    case ipcFailed(String)
    case invalidRequest(String)
    case unauthorized

    public var description: String {
        switch self {
        case .cancelled:
            return "已取消管理员授权"
        case .binaryMissing(let p):
            return "找不到后台服务程序：\(p)"
        case .installFailed(let msg):
            return "安装管理员后台服务失败：\(msg)"
        case .ipcFailed(let msg):
            return "管理员后台服务通信失败：\(msg)"
        case .invalidRequest(let msg):
            return "无效请求：\(msg)"
        case .unauthorized:
            return "权限校验未通过（仅允许本机管理员用户）"
        }
    }
}

struct HelperRequest: Codable {
    let action: String
    var disabled: Bool? = nil
    var vendorHex: String? = nil
    var productHex: String? = nil
    var plistBase64: String? = nil
}

struct HelperResponse: Codable {
    let ok: Bool
    var error: String? = nil
    var version: String? = nil
    var uid: UInt32? = nil
    var persistedLidSleepDisabled: Bool? = nil
    var actualLidSleepDisabled: Bool? = nil
    var reassertCount: Int? = nil
    var lastReassertAt: TimeInterval? = nil
}

/// 以系统 root LaunchDaemon 运行的受限免密后台服务：
/// 1. 开机自动读取 /Library/Application Support/BetterScreen/power.json 并重新应用「合盖不休眠」，关机重启不失效；
/// 2. 纯内核事件驱动防覆盖守护：通过 Darwin notify(3) 监听 powerd 偏好变更与供电切换，阻塞式 poll(-1) 实现 0 空闲定时唤醒，毫秒级拦截第三方重置；
/// 3. 通过本地 Unix Domain Socket（root:admin 0660 + getpeereid 校验）响应白名单特权操作，免除重复输入密码；
/// 4. 不提供任意 shell 执行接口，仅支持合盖不休眠开关、状态同步、HiDPI 覆盖文件写入/移除与卸载。
public enum PrivilegedHelper {
    public static let label = "com.betterscreen.helper"
    public static let protocolVersion = "0.9.0"
    public static let defaultPowerNotifyNames = [
        "com.apple.system.powermanagement.prefschange",
        "com.apple.system.powermanagement.poweradapter",
    ]
    public static let binaryPath = "/Library/PrivilegedHelperTools/\(label)"
    public static let plistPath = "/Library/LaunchDaemons/\(label).plist"
    public static let defaultSocketPath = "/var/run/\(label).sock"
    public static let defaultConfigDir = "/Library/Application Support/BetterScreen"
    public static let defaultConfigPath = "\(defaultConfigDir)/power.json"
    public static let defaultLogPath = "/var/log/\(label).log"

    static let legacyLabel = "com.holmes.displayfocus.helper"
    static let legacyBinaryPath = "/Library/PrivilegedHelperTools/\(legacyLabel)"
    static let legacyPlistPath = "/Library/LaunchDaemons/\(legacyLabel).plist"
    static let legacySocketPath = "/var/run/\(legacyLabel).sock"
    static let legacyConfigDir = "/Library/Application Support/DisplayFocus"
    static let legacyConfigPath = "\(legacyConfigDir)/power.json"

    #if BETTERSCREEN_FIXTURES
    static var socketPathOverride: String?
    static var configPathOverride: String?
    static var hidpiBaseDirOverride: String?
    static var pmsetApplyOverride: ((Bool) -> Result<Bool, Error>)?
    static var pmsetQueryOverride: (() -> Bool)?
    static var notifyRegisterOverride: ((String) -> (token: Int32, fd: Int32)?)?
    static var notifyCancelOverride: ((Int32) -> Void)?
    #endif

    public static var socketPath: String {
        #if BETTERSCREEN_FIXTURES
        if let o = socketPathOverride { return o }
        #endif
        return defaultSocketPath
    }

    public static var configPath: String {
        #if BETTERSCREEN_FIXTURES
        if let o = configPathOverride { return o }
        #endif
        return defaultConfigPath
    }

    static var hidpiBaseDir: String {
        #if BETTERSCREEN_FIXTURES
        if let o = hidpiBaseDirOverride { return o }
        #endif
        return HiDPIOverride.baseDir
    }

    public static var isInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: binaryPath) &&
            FileManager.default.fileExists(atPath: plistPath)
    }

    /// 严格校验十六进制 Vendor/Product ID，禁止任何路径穿越字符
    public static func isValidHexID(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 8 else { return false }
        return s.unicodeScalars.allSatisfy { u in
            (u.value >= 48 && u.value <= 57) || (u.value >= 97 && u.value <= 102)
        }
    }

    // MARK: - 持久化配置读写

    private static func readPersistedConfigLocked() -> PersistentPowerConfig? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)) else { return nil }
        return try? JSONDecoder().decode(PersistentPowerConfig.self, from: data)
    }

    public static func readPersistedConfig() -> PersistentPowerConfig? {
        daemonStateLock.lock()
        defer { daemonStateLock.unlock() }
        return readPersistedConfigLocked()
    }

    private static func writePersistedConfigLocked(_ config: PersistentPowerConfig) throws {
        let url = URL(fileURLWithPath: configPath)
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(config)
        try data.write(to: url, options: .atomic)
        try verifyAndSecurePath(configPath, mode: 0o644, uid: 0, gid: 0, expectSocket: false)
    }

    static func writePersistedConfig(_ config: PersistentPowerConfig) throws {
        daemonStateLock.lock()
        defer { daemonStateLock.unlock() }
        try writePersistedConfigLocked(config)
    }

    // MARK: - LaunchDaemon Plist 生成

    public static func launchDaemonPlistData(programPath: String = binaryPath) throws -> Data {
        let dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": [programPath, "privileged-daemon"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ThrottleInterval": 5,
            "StandardErrorPath": "/var/log/\(label).log",
        ]
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    // MARK: - 客户端 API（免密调用）

    static func ping(timeoutSeconds: Int = 2) -> HelperResponse? {
        try? send(HelperRequest(action: "ping"), timeoutSeconds: timeoutSeconds)
    }

    public static func isReachable() -> Bool {
        ping()?.ok == true
    }

    public static func status() -> HelperStatus {
        let inst = isInstalled
        let persistedLocal = readPersistedConfig()?.lidSleepDisabled
        if let resp = ping(), resp.ok {
            return HelperStatus(
                installed: true,
                running: true,
                version: resp.version,
                persistedLidSleepDisabled: resp.persistedLidSleepDisabled ?? persistedLocal,
                actualLidSleepDisabled: resp.actualLidSleepDisabled,
                reassertCount: resp.reassertCount ?? 0,
                lastReassertAt: resp.lastReassertAt
            )
        }
        return HelperStatus(
            installed: inst,
            running: false,
            version: nil,
            persistedLidSleepDisabled: persistedLocal,
            actualLidSleepDisabled: nil,
            reassertCount: 0,
            lastReassertAt: nil
        )
    }

    public static func setLidSleepDisabled(_ disabled: Bool) throws {
        let resp = try send(HelperRequest(action: "set_lid_sleep_disabled", disabled: disabled), timeoutSeconds: 10)
        guard resp.ok else {
            throw PrivilegedHelperError.ipcFailed(resp.error ?? "设置合盖不休眠失败")
        }
    }

    @discardableResult
    public static func syncLidSleep() throws -> Bool {
        let resp = try send(HelperRequest(action: "sync_lid_sleep"), timeoutSeconds: 10)
        guard resp.ok else {
            throw PrivilegedHelperError.ipcFailed(resp.error ?? "同步合盖不休眠失败")
        }
        return resp.actualLidSleepDisabled ?? false
    }

    public static func installHiDPI(vendorHex: String, productHex: String, plistData: Data) throws {
        guard isValidHexID(vendorHex), isValidHexID(productHex) else {
            throw PrivilegedHelperError.invalidRequest("无效的显示器 Vendor/Product ID")
        }
        let req = HelperRequest(
            action: "hidpi_install",
            vendorHex: vendorHex,
            productHex: productHex,
            plistBase64: plistData.base64EncodedString()
        )
        let resp = try send(req, timeoutSeconds: 10)
        guard resp.ok else {
            throw PrivilegedHelperError.ipcFailed(resp.error ?? "写入 HiDPI 覆盖文件失败")
        }
    }

    public static func removeHiDPI(vendorHex: String, productHex: String) throws {
        guard isValidHexID(vendorHex), isValidHexID(productHex) else {
            throw PrivilegedHelperError.invalidRequest("无效的显示器 Vendor/Product ID")
        }
        let req = HelperRequest(action: "hidpi_remove", vendorHex: vendorHex, productHex: productHex)
        let resp = try send(req, timeoutSeconds: 10)
        guard resp.ok else {
            throw PrivilegedHelperError.ipcFailed(resp.error ?? "移除 HiDPI 覆盖文件失败")
        }
    }

    // MARK: - 一次性授权安装 / 卸载

    public static func sourceBinaryPath() -> String? {
        let fm = FileManager.default
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let candidates: [String] = [
            exe.lastPathComponent == "BetterScreenRecovery" || exe.lastPathComponent == "betterscreen"
                ? exe.path
                : exe.deletingLastPathComponent().appendingPathComponent("BetterScreenRecovery").path,
            "/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery",
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// 一次性管理员授权安装/更新系统 LaunchDaemon（root），并可选初始化/更新持久化「合盖不休眠」状态
    public static func install(initialLidSleepDisabled: Bool? = nil, via mode: PowerManager.AuthMode = .osascript) throws {
        guard let srcBin = sourceBinaryPath() else {
            throw PrivilegedHelperError.binaryMissing("/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery")
        }

        let srcData = try Data(contentsOf: URL(fileURLWithPath: srcBin))
        let srcSHA256 = SHA256.hash(data: srcData).map { String(format: "%02x", $0) }.joined()
        let plistData = try launchDaemonPlistData()
        let seedValue = initialLidSleepDisabled ?? readPersistedConfig()?.lidSleepDisabled ?? PowerManager.isLidSleepDisabled
        let seedConfig = PersistentPowerConfig(lidSleepDisabled: seedValue, updatedAt: Date().timeIntervalSince1970)
        let configData = try JSONEncoder().encode(seedConfig)

        let overwriteConfig = initialLidSleepDisabled != nil
        let shell = buildInstallShell(
            srcBin: srcBin,
            plistData: plistData,
            configData: configData,
            overwriteConfig: overwriteConfig,
            initialLidSleepDisabled: initialLidSleepDisabled,
            expectedSrcSHA256: srcSHA256
        )

        try runPrivilegedCommand(shell, via: mode)

        // 等待守护进程绑定 Unix Socket（不调用 kickstart -k，避免误杀刚启动的实例触发 5 秒 ThrottleInterval 冻结）
        var ready = false
        for _ in 0..<40 {
            if let resp = ping(timeoutSeconds: 1), resp.ok {
                ready = true
                break
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard ready else {
            throw PrivilegedHelperError.installFailed("后台服务已安装但未在 4 秒内响应，请检查 /var/log/\(label).log")
        }

        if let desired = initialLidSleepDisabled {
            if PowerManager.isLidSleepDisabled != desired {
                try setLidSleepDisabled(desired)
            }
        } else {
            _ = try? syncLidSleep()
        }
    }

    static func buildConfigMigrationShell(
        configDir: String = defaultConfigDir,
        configPath: String = defaultConfigPath,
        legacyDir: String = legacyConfigDir,
        legacyPath: String = legacyConfigPath,
        configB64: String,
        overwriteConfig: Bool,
        setOwnership: Bool = true
    ) -> String {
        let chownDir = setOwnership ? "chown root:wheel \(Proc.q(configDir)); " : ""
        let chownTmp = setOwnership ? "chown root:wheel \"$TMP_CFG\"; " : ""
        var lines = [
            "if [ -L \(Proc.q(configDir)) ]; then rm -f \(Proc.q(configDir)); fi",
            "mkdir -p \(Proc.q(configDir))",
            "\(chownDir)chmod 755 \(Proc.q(configDir))",
            "if [ -L \(Proc.q(configPath)) ]; then rm -f \(Proc.q(configPath)); fi",
            "TMP_CFG=\(Proc.q(configDir))/.power.json.tmp.$$",
        ]
        if overwriteConfig {
            lines += [
                "rm -f \"$TMP_CFG\"",
                "printf '%s' \(Proc.q(configB64)) | /usr/bin/base64 -D > \"$TMP_CFG\"",
                "\(chownTmp)chmod 644 \"$TMP_CFG\"",
                "mv -f \"$TMP_CFG\" \(Proc.q(configPath))",
                "if [ ! -L \(Proc.q(legacyDir)) ] && [ -d \(Proc.q(legacyDir)) ]; then rm -f \(Proc.q(legacyPath)); rmdir \(Proc.q(legacyDir)) 2>/dev/null || true; fi",
            ]
        } else {
            lines.append(
                "if [ ! -f \(Proc.q(configPath)) ]; then " +
                "rm -f \"$TMP_CFG\"; " +
                "MIGRATED=0; CLEAN_LEGACY=0; " +
                "if [ ! -L \(Proc.q(legacyDir)) ] && [ -d \(Proc.q(legacyDir)) ]; then " +
                "if [ -L \(Proc.q(legacyPath)) ]; then " +
                "rm -f \(Proc.q(legacyPath)); rmdir \(Proc.q(legacyDir)) 2>/dev/null || true; " +
                "elif [ -f \(Proc.q(legacyPath)) ]; then " +
                "CLEAN_LEGACY=1; cp -f \(Proc.q(legacyPath)) \"$TMP_CFG\"; " +
                "VAL=$(/usr/bin/plutil -extract lidSleepDisabled raw -expect bool -o - \"$TMP_CFG\" 2>/dev/null) || VAL=\"\"; " +
                "if [ \"$VAL\" = \"true\" ] || [ \"$VAL\" = \"false\" ]; then " +
                "printf '{\"lidSleepDisabled\":%s}\\n' \"$VAL\" > \"$TMP_CFG\"; MIGRATED=1; " +
                "else rm -f \"$TMP_CFG\"; fi; " +
                "fi; fi; " +
                "if [ \"$MIGRATED\" != \"1\" ]; then " +
                "printf '%s' \(Proc.q(configB64)) | /usr/bin/base64 -D > \"$TMP_CFG\"; " +
                "fi; " +
                "\(chownTmp)chmod 644 \"$TMP_CFG\"; " +
                "mv -f \"$TMP_CFG\" \(Proc.q(configPath)); " +
                "if [ \"$CLEAN_LEGACY\" = \"1\" ]; then " +
                "rm -f \(Proc.q(legacyPath)); rmdir \(Proc.q(legacyDir)) 2>/dev/null || true; " +
                "fi; fi"
            )
        }
        return lines.joined(separator: "; ")
    }

    static func buildInstallShell(
        srcBin: String,
        plistData: Data,
        configData: Data,
        overwriteConfig: Bool,
        initialLidSleepDisabled: Bool?,
        expectedSrcSHA256: String? = nil
    ) -> String {
        let plistB64 = plistData.base64EncodedString()
        let configB64 = configData.base64EncodedString()
        var lines = [
            "set -e",
            "umask 022",
            "if [ -L \(Proc.q(defaultConfigDir)) ]; then rm -f \(Proc.q(defaultConfigDir)); fi",
            "mkdir -p '/Library/PrivilegedHelperTools' \(Proc.q(defaultConfigDir)) '/Library/LaunchDaemons'",
            "chown root:wheel \(Proc.q(defaultConfigDir))",
            "chmod 755 \(Proc.q(defaultConfigDir))",
            "TMP_BIN=\"/Library/PrivilegedHelperTools/.helper.tmp.$$\"",
            "TMP_PLIST=\"/Library/LaunchDaemons/.\(label).plist.tmp.$$\"",
            "TMP_CFG=\(Proc.q(defaultConfigDir))/.power.json.tmp.$$",
            "trap 'rm -f \"$TMP_BIN\" \"$TMP_PLIST\" \"$TMP_CFG\"' EXIT",
            "rm -f \"$TMP_BIN\"",
            "cp -f \(Proc.q(srcBin)) \"$TMP_BIN\"",
            "xattr -c \"$TMP_BIN\" 2>/dev/null || true",
            "chown root:wheel \"$TMP_BIN\"",
            "chmod 755 \"$TMP_BIN\"",
        ]
        if let sha = expectedSrcSHA256, !sha.isEmpty {
            lines.append("[ \"$(/usr/bin/shasum -a 256 \"$TMP_BIN\" | /usr/bin/awk '{print $1}')\" = \(Proc.q(sha)) ]")
        }
        lines += [
            "/usr/bin/codesign --verify --strict \"$TMP_BIN\"",
            "/bin/launchctl bootout system/\(label) 2>/dev/null || true",
            "/bin/launchctl bootout system/\(legacyLabel) 2>/dev/null || true",
            "rm -f \(Proc.q(legacyPlistPath)) \(Proc.q(legacyBinaryPath)) \(Proc.q(legacySocketPath))",
            "sleep 0.2",
            "mv -f \"$TMP_BIN\" \(Proc.q(binaryPath))",
            "rm -f \"$TMP_PLIST\"",
            "printf '%s' \(Proc.q(plistB64)) | /usr/bin/base64 -D > \"$TMP_PLIST\"",
            "chown root:wheel \"$TMP_PLIST\"",
            "chmod 644 \"$TMP_PLIST\"",
            "mv -f \"$TMP_PLIST\" \(Proc.q(plistPath))",
            buildConfigMigrationShell(configB64: configB64, overwriteConfig: overwriteConfig, setOwnership: true),
        ]
        if let desired = initialLidSleepDisabled {
            lines.append("/usr/bin/pmset -a disablesleep \(desired ? "1" : "0")")
        }
        lines += [
            "/bin/launchctl enable system/\(label) 2>/dev/null || true",
            "/bin/launchctl bootstrap system \(Proc.q(plistPath))",
        ]
        return lines.joined(separator: "; ")
    }

    /// 兼容旧测试签名：不再从用户可写临时路径复制文件，改为直接在 root shell 内生成静态 plist 与配置
    static func buildInstallShell(
        srcBin: String,
        tmpPlistPath: String,
        tmpConfigPath: String,
        overwriteConfig: Bool,
        initialLidSleepDisabled: Bool?
    ) -> String {
        _ = tmpPlistPath
        _ = tmpConfigPath
        let plistData = (try? launchDaemonPlistData()) ?? Data()
        let seed = PersistentPowerConfig(lidSleepDisabled: initialLidSleepDisabled ?? false, updatedAt: 0)
        let configData = (try? JSONEncoder().encode(seed)) ?? Data("{\"lidSleepDisabled\":false}".utf8)
        return buildInstallShell(
            srcBin: srcBin,
            plistData: plistData,
            configData: configData,
            overwriteConfig: overwriteConfig,
            initialLidSleepDisabled: initialLidSleepDisabled
        )
    }

    /// 卸载系统 LaunchDaemon 与免密后台服务（保留或清除持久化配置可选）
    public static func uninstall(via mode: PowerManager.AuthMode = .osascript) throws {
        if isReachable(), let resp = try? send(HelperRequest(action: "uninstall"), timeoutSeconds: 5), resp.ok {
            let checkSystemFiles = (socketPath == defaultSocketPath)
            for _ in 0..<30 {
                let sockGone = !FileManager.default.fileExists(atPath: socketPath)
                let sysGone = !checkSystemFiles || !isInstalled
                if sockGone && sysGone { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            return
        }
        let shell = [
            "/bin/launchctl bootout system/\(label) 2>/dev/null || true",
            "rm -f \(Proc.q(plistPath)) \(Proc.q(binaryPath)) \(Proc.q(defaultSocketPath)) \(Proc.q(defaultConfigPath))",
        ].joined(separator: "; ")
        try runPrivilegedCommand(shell, via: mode)
    }

    private static func runPrivilegedCommand(_ shell: String, via mode: PowerManager.AuthMode) throws {
        if geteuid() == 0 {
            let res = Proc.run("/bin/bash", ["-c", shell])
            guard res.status == 0 else {
                throw PrivilegedHelperError.installFailed(res.output)
            }
            return
        }
        switch mode {
        case .appleScript:
            try runViaAppleScript(shell, runner: .appleScript)
        case .osascript:
            try runViaAppleScript(shell, runner: .osascript)
        case .sudoOrPrompt:
            if isatty(STDIN_FILENO) != 0 {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
                p.arguments = ["/bin/bash", "-c", shell]
                do {
                    try p.run()
                    p.waitUntilExit()
                } catch {
                    throw PrivilegedHelperError.installFailed("\(error)")
                }
                guard p.terminationStatus == 0 else {
                    throw PrivilegedHelperError.installFailed("sudo 退出码 \(p.terminationStatus)")
                }
            } else {
                try runViaAppleScript(shell, runner: .osascript)
            }
        }
    }

    private static func runViaAppleScript(_ shell: String, runner: HiDPIOverride.Runner) throws {
        do {
            try HiDPIOverride.runPrivileged(shell, via: runner)
        } catch let err as ScaleError {
            switch err {
            case .cancelled: throw PrivilegedHelperError.cancelled
            case .privileged(let m): throw PrivilegedHelperError.installFailed(m)
            default: throw PrivilegedHelperError.installFailed("\(err)")
            }
        }
    }

    // MARK: - Unix Domain Socket 客户端传输

    static func send(_ request: HelperRequest, timeoutSeconds: Int = 10) throws -> HelperResponse {
        let path = socketPath
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw PrivilegedHelperError.ipcFailed("socket() 失败 (errno \(errno))") }
        defer { Darwin.close(fd) }

        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = try makeSockAddr(path)
        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectRes == 0 else {
            throw PrivilegedHelperError.ipcFailed("连接后台服务失败 (errno \(errno))")
        }

        var payload = try JSONEncoder().encode(request)
        payload.append(0x0A) // newline delimiter
        try writeAll(fd: fd, data: payload)

        let lineData = try readLine(fd: fd, maxBytes: 65536)
        return try JSONDecoder().decode(HelperResponse.self, from: lineData)
    }

    // MARK: - 守护进程主循环（root LaunchDaemon，纯内核事件驱动 · 零空闲定时唤醒）

    private static let daemonStateLock = NSLock()
    private static var daemonStopFlag: sig_atomic_t = 0
    private static var stopPipeWriteFD: Int32 = -1
    private static var guardReassertCount: Int = 0
    private static var lastGuardReassertAt: TimeInterval? = nil
    private static var lastGuardEventUptime: TimeInterval = 0
    private static var guardReassertTimestamps: [TimeInterval] = []
    private static var guardBackoffUntilUptime: TimeInterval = 0

    static let guardCoalesceWindow: TimeInterval = 0.15
    static let guardRateWindow: TimeInterval = 60.0
    static let guardMaxReassertsPerWindow: Int = 6
    static let guardBackoffDuration: TimeInterval = 15.0

    static func requestDaemonStop() {
        let savedErrno = errno
        defer { errno = savedErrno }
        daemonStopFlag = 1
        let wfd = stopPipeWriteFD
        if wfd >= 0 {
            var byte: UInt8 = 1
            _ = Darwin.write(wfd, &byte, 1)
        }
    }

    private static func setNonBlocking(_ fd: Int32) {
        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
    }

    /// 清空非阻塞 fd 中已到达的数据；返回 true 表示遇到 EOF 或不可恢复读取错误
    @discardableResult
    static func drainNonBlocking(_ fd: Int32) -> Bool {
        var buf = [UInt8](repeating: 0, count: 64)
        while true {
            let n = Darwin.read(fd, &buf, buf.count)
            if n > 0 { continue }
            if n == 0 { return true }
            let err = errno
            if err == EINTR { continue }
            if err == EAGAIN || err == EWOULDBLOCK { return false }
            return true
        }
    }

    /// 守护进程启动时限制日志体积，防止长期运行或异常风暴导致 /var/log 无限增长
    static func capLogFileIfNeeded(
        at path: String = defaultLogPath,
        maxBytes: Int = 1_048_576,
        keepBytes: Int = 65_536
    ) {
        let fd = Darwin.open(path, O_RDWR | O_NOFOLLOW)
        guard fd >= 0 else { return }
        defer { Darwin.close(fd) }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > off_t(maxBytes) else {
            return
        }

        let keep = min(max(0, keepBytes), Int(st.st_size))
        if keep > 0 {
            var tail = [UInt8](repeating: 0, count: keep)
            let offset = st.st_size - off_t(keep)
            let readCount = tail.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.pread(fd, base, keep, offset)
            }
            if readCount > 0 {
                var startIdx = 0
                if let nl = tail[..<readCount].firstIndex(of: 0x0A), nl + 1 < readCount {
                    startIdx = nl + 1
                }
                let writeLen = readCount - startIdx
                let written = tail.withUnsafeBytes { raw -> Int in
                    guard let base = raw.baseAddress else { return -1 }
                    return Darwin.pwrite(fd, base.advanced(by: startIdx), writeLen, 0)
                }
                if written == writeLen {
                    _ = Darwin.ftruncate(fd, off_t(writeLen))
                    _ = Darwin.lseek(STDERR_FILENO, 0, SEEK_END)
                    return
                }
            }
        }
        _ = Darwin.ftruncate(fd, 0)
        _ = Darwin.lseek(STDERR_FILENO, 0, SEEK_END)
    }

    private struct NotifySubscription {
        let name: String
        let token: Int32
        let fd: Int32
    }

    private static func registerNotifySubscription(_ name: String) -> NotifySubscription? {
        #if BETTERSCREEN_FIXTURES
        if let reg = notifyRegisterOverride {
            guard let pair = reg(name), pair.fd >= 0 else { return nil }
            setNonBlocking(pair.fd)
            return NotifySubscription(name: name, token: pair.token, fd: pair.fd)
        }
        #endif
        var nfd: Int32 = -1
        var token: Int32 = NOTIFY_TOKEN_INVALID
        let status = name.withCString { cName in
            notify_register_file_descriptor(cName, &nfd, 0, &token)
        }
        guard status == NOTIFY_STATUS_OK, nfd >= 0 else {
            if token != NOTIFY_TOKEN_INVALID { _ = notify_cancel(token) }
            return nil
        }
        setNonBlocking(nfd)
        return NotifySubscription(name: name, token: token, fd: nfd)
    }

    private static func cancelNotifySubscription(_ sub: NotifySubscription) {
        #if BETTERSCREEN_FIXTURES
        if let cancel = notifyCancelOverride {
            cancel(sub.token)
            return
        }
        #endif
        _ = notify_cancel(sub.token)
    }

    /// 启动 Unix Socket 服务，开机自动套用持久化「合盖不休眠」，并通过内核 Darwin notify 事件实现 0 空闲定时唤醒的防覆盖守护
    public static func runDaemon(
        enforceBootConfig: Bool = true,
        guardInterval: TimeInterval = 0,
        powerNotifyNames: [String] = defaultPowerNotifyNames,
        onReady: (() -> Void)? = nil
    ) throws {
        signal(SIGPIPE, SIG_IGN)
        if geteuid() == 0 {
            capLogFileIfNeeded()
        }
        daemonStopFlag = 0
        daemonStateLock.lock()
        guardReassertCount = 0
        lastGuardReassertAt = nil
        lastGuardEventUptime = 0
        guardReassertTimestamps.removeAll()
        guardBackoffUntilUptime = 0
        daemonStateLock.unlock()

        // 自唤醒管道：SIGTERM / SIGINT / requestDaemonStop() 写入 1 字节立即唤醒阻塞式 poll(-1)
        var stopFDs: [Int32] = [-1, -1]
        guard Darwin.pipe(&stopFDs) == 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon pipe() 失败 (errno \(errno))")
        }
        setNonBlocking(stopFDs[0])
        setNonBlocking(stopFDs[1])
        stopPipeWriteFD = stopFDs[1]
        signal(SIGTERM) { _ in PrivilegedHelper.requestDaemonStop() }
        signal(SIGINT) { _ in PrivilegedHelper.requestDaemonStop() }
        defer {
            // 先恢复默认信号处理，再清空 stopPipeWriteFD 并关闭管道，避免竞态写入已回收 fd
            signal(SIGTERM, SIG_DFL)
            signal(SIGINT, SIG_DFL)
            stopPipeWriteFD = -1
            Darwin.close(stopFDs[0])
            Darwin.close(stopFDs[1])
        }

        if enforceBootConfig {
            enforcePersistedPowerOnBootAsync()
        }

        let path = socketPath
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        _ = Darwin.unlink(path)

        let serverFD = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard serverFD >= 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon socket() 失败 (errno \(errno))")
        }
        defer {
            Darwin.close(serverFD)
            _ = Darwin.unlink(path)
        }

        var noSigPipe: Int32 = 1
        _ = setsockopt(serverFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var addr = try makeSockAddr(path)
        let bindRes: Int32 = {
            let oldMask = Darwin.umask(0o177)
            defer { Darwin.umask(oldMask) }
            return withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.bind(serverFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
        }()
        guard bindRes == 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon bind(\(path)) 失败 (errno \(errno))")
        }

        if geteuid() == 0 {
            let adminGID = resolveAdminGID()
            try verifyAndSecurePath(path, mode: 0o660, uid: 0, gid: adminGID, expectSocket: true)
        } else {
            try verifyAndSecurePath(path, mode: 0o600, expectSocket: true)
        }

        guard Darwin.listen(serverFD, 16) == 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon listen() 失败 (errno \(errno))")
        }

        // 注册内核级电源/偏好变更文件描述符（notify_cancel 会自动关闭其 fd）
        var notifySubs: [NotifySubscription] = []
        var pendingNotifyNames: [String] = []
        for name in powerNotifyNames {
            if let sub = registerNotifySubscription(name) {
                notifySubs.append(sub)
            } else {
                pendingNotifyNames.append(name)
            }
        }
        defer {
            for sub in notifySubs {
                cancelNotifySubscription(sub)
            }
        }

        onReady?()

        let notifyFallbackInterval: TimeInterval = 5.0
        let notifyReregisterBackoff: TimeInterval = 5.0
        var lastNotifyReregisterUptime: TimeInterval = 0
        var lastGuardUptime = ProcessInfo.processInfo.systemUptime
        var pendingPowerGuardDeadline: TimeInterval? = nil

        while daemonStopFlag == 0 {
            // 若存在因 notifyd 重启或初始注册失败而缺失的通道，按退避周期尝试重新注册
            if !pendingNotifyNames.isEmpty {
                let now = ProcessInfo.processInfo.systemUptime
                if lastNotifyReregisterUptime == 0 || (now - lastNotifyReregisterUptime >= notifyReregisterBackoff) {
                    lastNotifyReregisterUptime = now
                    var stillPending: [String] = []
                    for name in pendingNotifyNames {
                        if let sub = registerNotifySubscription(name) {
                            notifySubs.append(sub)
                        } else {
                            stillPending.append(name)
                        }
                    }
                    pendingNotifyNames = stillPending
                }
            }

            // 纯事件驱动时 poll(-1) 无限期在内核中挂起（0 次空闲定时唤醒）；
            // 仅在显式指定 guardInterval、所有 notifyFD 失效（5000ms 回退）或存在合并/重注册截止期时设置有限超时
            let effectiveInterval: TimeInterval = (guardInterval > 0)
                ? guardInterval
                : (notifySubs.isEmpty ? notifyFallbackInterval : 0)
            var pollMs: Int32
            if effectiveInterval > 0 {
                pollMs = max(20, min(5000, Int32(effectiveInterval * 1000)))
            } else if !pendingNotifyNames.isEmpty {
                pollMs = Int32(notifyReregisterBackoff * 1000)
            } else {
                pollMs = -1
            }
            if let deadline = pendingPowerGuardDeadline {
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                let waitMs: Int32 = remaining <= 0 ? 0 : max(1, Int32(ceil(remaining * 1000)))
                pollMs = (pollMs < 0) ? waitMs : min(pollMs, waitMs)
            }

            var pfds: [pollfd] = [
                pollfd(fd: serverFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: stopFDs[0], events: Int16(POLLIN), revents: 0),
            ]
            for sub in notifySubs {
                pfds.append(pollfd(fd: sub.fd, events: Int16(POLLIN), revents: 0))
            }

            let pr = pfds.withUnsafeMutableBufferPointer { buf in
                Darwin.poll(buf.baseAddress, nfds_t(buf.count), pollMs)
            }
            if pr < 0 {
                if errno == EINTR { continue }
                break
            }

            let errMask = Int16(POLLHUP | POLLERR | POLLNVAL)

            if (pfds[1].revents & Int16(POLLIN)) != 0 {
                let stopEOF = drainNonBlocking(stopFDs[0])
                if daemonStopFlag != 0 || stopEOF { break }
            } else if (pfds[1].revents & errMask) != 0 {
                break
            }

            if (pfds[0].revents & Int16(POLLERR | POLLNVAL)) != 0 {
                break
            }
            if (pfds[0].revents & Int16(POLLIN)) != 0 {
                let clientFD = Darwin.accept(serverFD, nil, nil)
                if clientFD >= 0 {
                    handleClient(fd: clientFD)
                }
            }

            if daemonStopFlag != 0 { break }

            var powerEventTriggered = false
            var deadIndices: [Int] = []
            for i in 0..<notifySubs.count {
                let revents = pfds[2 + i].revents
                let hasErr = (revents & errMask) != 0
                let hasIn = (revents & Int16(POLLIN)) != 0
                var broken = hasErr
                if hasIn {
                    if drainNonBlocking(notifySubs[i].fd) {
                        broken = true
                    } else if !hasErr {
                        powerEventTriggered = true
                    }
                }
                if broken {
                    deadIndices.append(i)
                }
            }
            if !deadIndices.isEmpty {
                let now = ProcessInfo.processInfo.systemUptime
                for idx in deadIndices.reversed() {
                    let dead = notifySubs.remove(at: idx)
                    cancelNotifySubscription(dead)
                    if !pendingNotifyNames.contains(dead.name) {
                        pendingNotifyNames.append(dead.name)
                    }
                }
                lastNotifyReregisterUptime = now
            }

            if powerEventTriggered && daemonStopFlag == 0 {
                if guardInterval > 0 {
                    pendingPowerGuardDeadline = nil
                    guardPersistedLidSleepIfNeeded(bypassCoalesce: true)
                    lastGuardUptime = ProcessInfo.processInfo.systemUptime
                } else {
                    let now = ProcessInfo.processInfo.systemUptime
                    daemonStateLock.lock()
                    let prevEvent = lastGuardEventUptime
                    daemonStateLock.unlock()
                    if prevEvent == 0 || (now - prevEvent) >= guardCoalesceWindow {
                        pendingPowerGuardDeadline = nil
                        guardPersistedLidSleepIfNeeded(bypassCoalesce: true)
                        lastGuardUptime = ProcessInfo.processInfo.systemUptime
                    } else if pendingPowerGuardDeadline == nil {
                        pendingPowerGuardDeadline = prevEvent + guardCoalesceWindow
                    }
                }
            }

            if let deadline = pendingPowerGuardDeadline, daemonStopFlag == 0 {
                let now = ProcessInfo.processInfo.systemUptime
                if now >= deadline {
                    pendingPowerGuardDeadline = nil
                    guardPersistedLidSleepIfNeeded(bypassCoalesce: true)
                    lastGuardUptime = ProcessInfo.processInfo.systemUptime
                }
            } else if effectiveInterval > 0 && daemonStopFlag == 0 && !powerEventTriggered {
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastGuardUptime >= effectiveInterval {
                    lastGuardUptime = now
                    guardPersistedLidSleepIfNeeded(bypassCoalesce: true)
                }
            }
        }
    }

    private static func enforcePersistedPowerOnBootAsync() {
        DispatchQueue.global(qos: .userInitiated).async {
            // 系统刚启动时 powerd 可能需要几秒才接受 pmset 设置，循环重试至确认生效
            for _ in 0..<15 {
                if daemonStopFlag != 0 { return }
                let done: Bool = {
                    daemonStateLock.lock()
                    defer { daemonStateLock.unlock() }
                    if daemonStopFlag != 0 { return true }
                    guard let cfg = readPersistedConfigLocked(), cfg.lidSleepDisabled else { return true }
                    if queryPmsetLidSleepDisabled() { return true }
                    guard readPersistedConfigLocked()?.lidSleepDisabled == true else { return true }
                    if case .success(true) = applyPmsetLidSleepDisabled(true) {
                        return true
                    }
                    return false
                }()
                if done { return }
                Thread.sleep(forTimeInterval: 1.0)
            }
        }
    }

    /// 持续防覆盖守护：仅在 power.json 明确为 lidSleepDisabled == true 时运行；
    /// 通过零子进程 IOKit 读取检测 SleepDisabled 是否被第三方应用或电源事件意外改为 0，若被覆盖则立即重设，并带事件合并与频率限制防风暴。
    static func guardPersistedLidSleepIfNeeded(bypassCoalesce: Bool = false) {
        if !bypassCoalesce {
            let sleepFor: TimeInterval = {
                daemonStateLock.lock()
                defer { daemonStateLock.unlock() }
                guard lastGuardEventUptime > 0 else { return 0 }
                let now = ProcessInfo.processInfo.systemUptime
                let remaining = (lastGuardEventUptime + guardCoalesceWindow) - now
                return remaining > 0 ? min(remaining, guardCoalesceWindow) : 0
            }()
            if sleepFor > 0 {
                Thread.sleep(forTimeInterval: sleepFor)
                if daemonStopFlag != 0 { return }
            }
        }

        daemonStateLock.lock()
        defer { daemonStateLock.unlock() }

        let now = ProcessInfo.processInfo.systemUptime
        lastGuardEventUptime = now

        guard let cfg = readPersistedConfigLocked(), cfg.lidSleepDisabled else { return }
        guard !queryPmsetLidSleepDisabled() else { return }

        if now < guardBackoffUntilUptime {
            return
        }
        guardReassertTimestamps.removeAll { now - $0 > guardRateWindow }
        if guardReassertTimestamps.count >= guardMaxReassertsPerWindow {
            guardBackoffUntilUptime = now + guardBackoffDuration
            let ts = ISO8601DateFormatter().string(from: Date())
            fputs("[\(ts)] BetterScreenHelper: rate-limited (\(guardMaxReassertsPerWindow) reassertions in \(Int(guardRateWindow))s); backing off for \(Int(guardBackoffDuration))s\n", stderr)
            fflush(stderr)
            return
        }

        guard readPersistedConfigLocked()?.lidSleepDisabled == true else { return }

        let ts = ISO8601DateFormatter().string(from: Date())
        switch applyPmsetLidSleepDisabled(true) {
        case .success(true):
            guardReassertCount += 1
            lastGuardReassertAt = Date().timeIntervalSince1970
            guardReassertTimestamps.append(ProcessInfo.processInfo.systemUptime)
            fputs("[\(ts)] BetterScreenHelper: detected external SleepDisabled=0 reset; re-applied SleepDisabled=1 (count=\(guardReassertCount))\n", stderr)
            fflush(stderr)
        case .success(false):
            guardReassertTimestamps.append(ProcessInfo.processInfo.systemUptime)
            fputs("[\(ts)] BetterScreenHelper: re-applied SleepDisabled=1 after external reset, but readback stayed 0\n", stderr)
            fflush(stderr)
        case .failure(let err):
            guardReassertTimestamps.append(ProcessInfo.processInfo.systemUptime)
            fputs("[\(ts)] BetterScreenHelper: failed to re-apply SleepDisabled=1 after external reset: \(err)\n", stderr)
            fflush(stderr)
        }
    }

    private static func handleClient(fd: Int32) {
        var clientClosed = false
        func closeClientIfNeeded() {
            if !clientClosed {
                clientClosed = true
                Darwin.close(fd)
            }
        }
        defer { closeClientIfNeeded() }

        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var peerUID: uid_t = 0
        var peerGID: gid_t = 0
        guard getpeereid(fd, &peerUID, &peerGID) == 0, isAuthorizedPeer(uid: peerUID) else {
            let resp = HelperResponse(ok: false, error: PrivilegedHelperError.unauthorized.description)
            if var data = try? JSONEncoder().encode(resp) {
                data.append(0x0A)
                try? writeAll(fd: fd, data: data)
            }
            return
        }

        let response: HelperResponse
        var shouldTriggerUninstall = false
        do {
            let lineData = try readLine(fd: fd, maxBytes: 65536)
            let req = try JSONDecoder().decode(HelperRequest.self, from: lineData)
            let (resp, uninstallFlag) = processRequest(req)
            response = resp
            shouldTriggerUninstall = uninstallFlag
        } catch {
            response = HelperResponse(ok: false, error: "请求解析失败：\(error)")
        }

        if var data = try? JSONEncoder().encode(response) {
            data.append(0x0A)
            try? writeAll(fd: fd, data: data)
        }

        if shouldTriggerUninstall {
            // 先完成响应写入并关闭客户端 fd（防止重复 close），再同步清理文件与 bootout，避免主循环提前退出跳过卸载
            _ = Darwin.shutdown(fd, SHUT_WR)
            closeClientIfNeeded()

            if geteuid() == 0 {
                try? FileManager.default.removeItem(atPath: plistPath)
                try? FileManager.default.removeItem(atPath: binaryPath)
            }
            try? FileManager.default.removeItem(atPath: configPath)
            _ = Darwin.unlink(socketPath)
            requestDaemonStop()
            if geteuid() == 0 {
                _ = Proc.run("/bin/launchctl", ["bootout", "system/\(label)"])
            }
        }
    }

    static func processRequest(_ req: HelperRequest) -> (HelperResponse, Bool) {
        switch req.action {
        case "ping":
            daemonStateLock.lock()
            let persisted = readPersistedConfigLocked()?.lidSleepDisabled
            let actual = queryPmsetLidSleepDisabled()
            let count = guardReassertCount
            let lastAt = lastGuardReassertAt
            daemonStateLock.unlock()
            return (HelperResponse(
                ok: true,
                version: protocolVersion,
                uid: geteuid(),
                persistedLidSleepDisabled: persisted,
                actualLidSleepDisabled: actual,
                reassertCount: count,
                lastReassertAt: lastAt
            ), false)

        case "set_lid_sleep_disabled":
            guard let disabled = req.disabled else {
                return (HelperResponse(ok: false, error: "缺少 disabled 参数"), false)
            }
            daemonStateLock.lock()
            defer { daemonStateLock.unlock() }
            do {
                let cfg = PersistentPowerConfig(lidSleepDisabled: disabled, updatedAt: Date().timeIntervalSince1970)
                try writePersistedConfigLocked(cfg)
            } catch {
                return (HelperResponse(ok: false, error: "写入持久化配置失败：\(error)"), false)
            }
            if !disabled {
                guardReassertCount = 0
                lastGuardReassertAt = nil
                guardReassertTimestamps.removeAll()
                guardBackoffUntilUptime = 0
            }
            switch applyPmsetLidSleepDisabled(disabled) {
            case .success(let actual):
                return (HelperResponse(
                    ok: true,
                    version: protocolVersion,
                    uid: geteuid(),
                    persistedLidSleepDisabled: disabled,
                    actualLidSleepDisabled: actual,
                    reassertCount: guardReassertCount,
                    lastReassertAt: lastGuardReassertAt
                ), false)
            case .failure(let err):
                return (HelperResponse(ok: false, error: "\(err)"), false)
            }

        case "sync_lid_sleep":
            daemonStateLock.lock()
            defer { daemonStateLock.unlock() }
            let persisted = readPersistedConfigLocked()?.lidSleepDisabled
            let actualBefore = queryPmsetLidSleepDisabled()
            if let desired = persisted, desired != actualBefore {
                switch applyPmsetLidSleepDisabled(desired) {
                case .success(let actual):
                    return (HelperResponse(
                        ok: true,
                        version: protocolVersion,
                        uid: geteuid(),
                        persistedLidSleepDisabled: desired,
                        actualLidSleepDisabled: actual,
                        reassertCount: guardReassertCount,
                        lastReassertAt: lastGuardReassertAt
                    ), false)
                case .failure(let err):
                    return (HelperResponse(ok: false, error: "\(err)"), false)
                }
            }
            return (HelperResponse(
                ok: true,
                version: protocolVersion,
                uid: geteuid(),
                persistedLidSleepDisabled: persisted,
                actualLidSleepDisabled: actualBefore,
                reassertCount: guardReassertCount,
                lastReassertAt: lastGuardReassertAt
            ), false)

        case "hidpi_install":
            guard let vHex = req.vendorHex, let pHex = req.productHex,
                  isValidHexID(vHex), isValidHexID(pHex),
                  let b64 = req.plistBase64, let rawData = Data(base64Encoded: b64) else {
                return (HelperResponse(ok: false, error: "HiDPI 参数无效"), false)
            }
            let sanitizedData: Data
            do {
                sanitizedData = try validateAndSanitizeHiDPIPlist(rawData, vendorHex: vHex, productHex: pHex)
            } catch let err as PrivilegedHelperError {
                return (HelperResponse(ok: false, error: err.description), false)
            } catch {
                return (HelperResponse(ok: false, error: "HiDPI Plist 校验失败：\(error)"), false)
            }
            let dir = "\(hidpiBaseDir)/DisplayVendorID-\(vHex)"
            let file = "\(dir)/DisplayProductID-\(pHex)"
            do {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                var dirSt = stat()
                guard Darwin.lstat(dir, &dirSt) == 0, (dirSt.st_mode & S_IFMT) == S_IFDIR else {
                    return (HelperResponse(ok: false, error: "HiDPI 目录无效（不允许符号链接）"), false)
                }
                try sanitizedData.write(to: URL(fileURLWithPath: file), options: .atomic)
                try verifyAndSecurePath(file, mode: 0o644, uid: 0, gid: 0, expectSocket: false)
                return (HelperResponse(ok: true, version: protocolVersion, uid: geteuid()), false)
            } catch {
                return (HelperResponse(ok: false, error: "写入 HiDPI 失败：\(error)"), false)
            }

        case "hidpi_remove":
            guard let vHex = req.vendorHex, let pHex = req.productHex,
                  isValidHexID(vHex), isValidHexID(pHex) else {
                return (HelperResponse(ok: false, error: "HiDPI 参数无效"), false)
            }
            let dir = "\(hidpiBaseDir)/DisplayVendorID-\(vHex)"
            let file = "\(dir)/DisplayProductID-\(pHex)"
            var dirSt = stat()
            if Darwin.lstat(dir, &dirSt) == 0, (dirSt.st_mode & S_IFMT) == S_IFDIR {
                _ = Darwin.unlink(file)
                if let contents = try? FileManager.default.contentsOfDirectory(atPath: dir), contents.isEmpty {
                    _ = Darwin.rmdir(dir)
                }
            }
            return (HelperResponse(ok: true, version: protocolVersion, uid: geteuid()), false)

        case "uninstall":
            return (HelperResponse(ok: true, version: protocolVersion, uid: geteuid()), true)

        default:
            return (HelperResponse(ok: false, error: "不支持的操作：\(req.action)"), false)
        }
    }

    // MARK: - 内部系统调用与安全校验辅助

    private static func exactInt(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        if CFNumberIsFloatType(num) { return nil }
        return num.intValue
    }

    /// 严格校验 HiDPI 覆盖 Plist 白名单结构并重新序列化为干净的 XML，拒绝任意未知键或原始客户端字节
    static func validateAndSanitizeHiDPIPlist(
        _ data: Data,
        vendorHex: String,
        productHex: String
    ) throws -> Data {
        guard isValidHexID(vendorHex), isValidHexID(productHex),
              let expectedVendor = UInt32(vendorHex, radix: 16),
              let expectedProduct = UInt32(productHex, radix: 16) else {
            throw PrivilegedHelperError.invalidRequest("HiDPI 参数无效")
        }
        guard let rawObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = rawObj as? [String: Any] else {
            throw PrivilegedHelperError.invalidRequest("HiDPI Plist 格式无效")
        }
        let allowedKeys: Set<String> = [
            "DisplayProductName",
            "DisplayVendorID",
            "DisplayProductID",
            "scale-resolutions",
        ]
        guard Set(dict.keys) == allowedKeys else {
            throw PrivilegedHelperError.invalidRequest("HiDPI Plist 仅允许标准白名单字段")
        }
        guard let productName = dict["DisplayProductName"] as? String,
              productName.count <= 128,
              !productName.contains("\0") else {
            throw PrivilegedHelperError.invalidRequest("HiDPI DisplayProductName 无效")
        }
        guard let vendorID = exactInt(dict["DisplayVendorID"]),
              vendorID >= 0,
              UInt32(exactly: vendorID) == expectedVendor else {
            throw PrivilegedHelperError.invalidRequest("HiDPI DisplayVendorID 与请求不匹配")
        }
        guard let productID = exactInt(dict["DisplayProductID"]),
              productID >= 0,
              UInt32(exactly: productID) == expectedProduct else {
            throw PrivilegedHelperError.invalidRequest("HiDPI DisplayProductID 与请求不匹配")
        }
        guard let rawResolutions = dict["scale-resolutions"] as? [Any],
              (1...64).contains(rawResolutions.count) else {
            throw PrivilegedHelperError.invalidRequest("HiDPI scale-resolutions 数量无效")
        }
        var resolutions: [Data] = []
        resolutions.reserveCapacity(rawResolutions.count)
        for item in rawResolutions {
            guard let entry = item as? Data, (entry.count == 8 || entry.count == 16) else {
                throw PrivilegedHelperError.invalidRequest("HiDPI scale-resolutions 条目格式无效")
            }
            resolutions.append(entry)
        }
        let cleanDict: [String: Any] = [
            "DisplayProductName": productName,
            "DisplayVendorID": Int(expectedVendor),
            "DisplayProductID": Int(expectedProduct),
            "scale-resolutions": resolutions,
        ]
        guard let sanitized = try? PropertyListSerialization.data(fromPropertyList: cleanDict, format: .xml, options: 0) else {
            throw PrivilegedHelperError.invalidRequest("HiDPI Plist 序列化失败")
        }
        return sanitized
    }

    private static func verifyAndSecurePath(
        _ path: String,
        mode: mode_t,
        uid: uid_t = 0,
        gid: gid_t = 0,
        expectSocket: Bool
    ) throws {
        var st = stat()
        guard Darwin.lstat(path, &st) == 0 else {
            throw PrivilegedHelperError.ipcFailed("lstat(\(path)) 失败 (errno \(errno))")
        }
        let fileType = st.st_mode & S_IFMT
        if expectSocket {
            guard fileType == S_IFSOCK else {
                throw PrivilegedHelperError.ipcFailed("路径并非 Unix Socket：\(path)")
            }
        } else {
            guard fileType == S_IFREG else {
                throw PrivilegedHelperError.ipcFailed("路径并非普通文件：\(path)")
            }
        }
        if geteuid() == 0 {
            guard Darwin.lchown(path, uid, gid) == 0 else {
                throw PrivilegedHelperError.ipcFailed("lchown(\(path)) 失败 (errno \(errno))")
            }
            guard Darwin.chmod(path, mode) == 0 else {
                throw PrivilegedHelperError.ipcFailed("chmod(\(path)) 失败 (errno \(errno))")
            }
        } else {
            _ = Darwin.chmod(path, mode)
        }
    }

    private static func queryPmsetLidSleepDisabled() -> Bool {
        #if BETTERSCREEN_FIXTURES
        if let q = pmsetQueryOverride { return q() }
        #endif
        return PowerManager.isLidSleepDisabled
    }

    private static func applyPmsetLidSleepDisabled(_ disabled: Bool) -> Result<Bool, Error> {
        #if BETTERSCREEN_FIXTURES
        if let f = pmsetApplyOverride { return f(disabled) }
        #endif
        let value = disabled ? "1" : "0"
        let res = Proc.run("/usr/bin/pmset", ["-a", "disablesleep", value])
        guard res.status == 0 else {
            return .failure(PowerError.privileged(res.output))
        }
        let actual = PowerManager.isLidSleepDisabled
        guard actual == disabled else {
            return .failure(PowerError.verificationFailed(disabled))
        }
        return .success(actual)
    }

    private static func resolveAdminGID() -> gid_t {
        if let gr = getgrnam("admin") {
            return gr.pointee.gr_gid
        }
        return 80 // standard macOS admin gid
    }

    /// 允许 root、守护进程自身 UID（测试夹具）或本机 admin 组成员连接
    static func isAuthorizedPeer(uid: uid_t) -> Bool {
        if uid == 0 || uid == geteuid() { return true }
        let adminGID = resolveAdminGID()
        guard let pw = getpwuid(uid), let rawName = pw.pointee.pw_name else { return false }
        let userName = String(cString: rawName)
        let baseGID = Int32(pw.pointee.pw_gid)
        if gid_t(baseGID) == adminGID { return true }
        let maxGroups: Int32 = 1024
        var ngroups: Int32 = 64
        var groups = [Int32](repeating: 0, count: Int(ngroups))
        let res = userName.withCString { cName in
            getgrouplist(cName, baseGID, &groups, &ngroups)
        }
        if res == -1 && ngroups > 0 {
            let capped = min(ngroups, maxGroups)
            ngroups = capped
            groups = [Int32](repeating: 0, count: Int(capped))
            _ = userName.withCString { cName in
                getgrouplist(cName, baseGID, &groups, &ngroups)
            }
        }
        let count = max(0, min(Int(ngroups), groups.count))
        for i in 0..<count where gid_t(groups[i]) == adminGID {
            return true
        }
        return false
    }

    static func makeSockAddr(_ path: String) throws -> sockaddr_un {
        let bytes = Array(path.utf8)
        guard !bytes.isEmpty, bytes.count < 104 else {
            throw PrivilegedHelperError.invalidRequest("Unix Socket 路径长度无效（\(bytes.count) 字节，允许 1..103 字节）")
        }
        var addr = sockaddr_un()
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: UInt8.self, capacity: 104) { dst in
                for i in 0..<bytes.count { dst[i] = bytes[i] }
                dst[bytes.count] = 0
            }
        }
        return addr
    }

    private static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(fd, base.advanced(by: sent), raw.count - sent)
                if n <= 0 {
                    if errno == EINTR { continue }
                    throw PrivilegedHelperError.ipcFailed("write 失败 (errno \(errno))")
                }
                sent += n
            }
        }
    }

    private static func readLine(fd: Int32, maxBytes: Int) throws -> Data {
        var result = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while result.count < maxBytes {
            let n = Darwin.read(fd, &buf, min(buf.count, maxBytes - result.count))
            if n < 0 {
                if errno == EINTR { continue }
                throw PrivilegedHelperError.ipcFailed("read 失败 (errno \(errno))")
            }
            if n == 0 { break }
            if let nl = buf.prefix(n).firstIndex(of: 0x0A) {
                result.append(contentsOf: buf[..<nl])
                return result
            }
            result.append(contentsOf: buf.prefix(n))
        }
        guard !result.isEmpty else {
            throw PrivilegedHelperError.ipcFailed("后台服务返回空响应")
        }
        return result
    }
}
