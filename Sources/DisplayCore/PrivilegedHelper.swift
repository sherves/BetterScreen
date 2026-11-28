import Foundation
import Darwin
import notify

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
/// 1. 开机自动读取 /Library/Application Support/DisplayFocus/power.json 并重新应用「合盖不休眠」，关机重启不失效；
/// 2. 纯内核事件驱动防覆盖守护：通过 Darwin notify(3) 监听 powerd 偏好变更与供电切换，阻塞式 poll(-1) 实现 0 空闲定时唤醒，毫秒级拦截第三方重置；
/// 3. 通过本地 Unix Domain Socket（root:admin 0660 + getpeereid 校验）响应白名单特权操作，免除重复输入密码；
/// 4. 不提供任意 shell 执行接口，仅支持合盖不休眠开关、状态同步、HiDPI 覆盖文件写入/移除与卸载。
public enum PrivilegedHelper {
    public static let label = "com.holmes.displayfocus.helper"
    public static let protocolVersion = "0.8.3"
    public static let defaultPowerNotifyNames = [
        "com.apple.system.powermanagement.prefschange",
        "com.apple.system.powermanagement.poweradapter",
    ]
    public static let binaryPath = "/Library/PrivilegedHelperTools/\(label)"
    public static let plistPath = "/Library/LaunchDaemons/\(label).plist"
    public static let defaultSocketPath = "/var/run/\(label).sock"
    public static let defaultConfigDir = "/Library/Application Support/DisplayFocus"
    public static let defaultConfigPath = "\(defaultConfigDir)/power.json"

    #if DISPLAYFOCUS_FIXTURES
    static var socketPathOverride: String?
    static var configPathOverride: String?
    static var hidpiBaseDirOverride: String?
    static var pmsetApplyOverride: ((Bool) -> Result<Bool, Error>)?
    static var pmsetQueryOverride: (() -> Bool)?
    #endif

    public static var socketPath: String {
        #if DISPLAYFOCUS_FIXTURES
        if let o = socketPathOverride { return o }
        #endif
        return defaultSocketPath
    }

    public static var configPath: String {
        #if DISPLAYFOCUS_FIXTURES
        if let o = configPathOverride { return o }
        #endif
        return defaultConfigPath
    }

    static var hidpiBaseDir: String {
        #if DISPLAYFOCUS_FIXTURES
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

    public static func readPersistedConfig() -> PersistentPowerConfig? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)) else { return nil }
        return try? JSONDecoder().decode(PersistentPowerConfig.self, from: data)
    }

    static func writePersistedConfig(_ config: PersistentPowerConfig) throws {
        let url = URL(fileURLWithPath: configPath)
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(config)
        try data.write(to: url, options: .atomic)
        _ = chmod(configPath, 0o644)
        if geteuid() == 0 {
            _ = chown(configPath, 0, 0)
        }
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
            exe.lastPathComponent == "DisplayFocusRecovery" || exe.lastPathComponent == "displayfocus"
                ? exe.path
                : exe.deletingLastPathComponent().appendingPathComponent("DisplayFocusRecovery").path,
            "/Applications/DisplayFocus.app/Contents/MacOS/DisplayFocusRecovery",
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// 一次性管理员授权安装/更新系统 LaunchDaemon（root），并可选初始化/更新持久化「合盖不休眠」状态
    public static func install(initialLidSleepDisabled: Bool? = nil, via mode: PowerManager.AuthMode = .osascript) throws {
        guard let srcBin = sourceBinaryPath() else {
            throw PrivilegedHelperError.binaryMissing("/Applications/DisplayFocus.app/Contents/MacOS/DisplayFocusRecovery")
        }

        let tmpDir = FileManager.default.temporaryDirectory
        let tmpPlist = tmpDir.appendingPathComponent("DisplayFocus-helper-\(UUID().uuidString).plist")
        let tmpConfig = tmpDir.appendingPathComponent("DisplayFocus-power-\(UUID().uuidString).json")
        defer {
            try? FileManager.default.removeItem(at: tmpPlist)
            try? FileManager.default.removeItem(at: tmpConfig)
        }

        try launchDaemonPlistData().write(to: tmpPlist, options: .atomic)

        let seedValue = initialLidSleepDisabled ?? readPersistedConfig()?.lidSleepDisabled ?? PowerManager.isLidSleepDisabled
        let seedConfig = PersistentPowerConfig(lidSleepDisabled: seedValue, updatedAt: Date().timeIntervalSince1970)
        try JSONEncoder().encode(seedConfig).write(to: tmpConfig, options: .atomic)

        let overwriteConfig = initialLidSleepDisabled != nil
        let shell = buildInstallShell(
            srcBin: srcBin,
            tmpPlistPath: tmpPlist.path,
            tmpConfigPath: tmpConfig.path,
            overwriteConfig: overwriteConfig,
            initialLidSleepDisabled: initialLidSleepDisabled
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

        if let desired = initialLidSleepDisabled, PowerManager.isLidSleepDisabled != desired {
            try setLidSleepDisabled(desired)
        }
    }

    static func buildInstallShell(
        srcBin: String,
        tmpPlistPath: String,
        tmpConfigPath: String,
        overwriteConfig: Bool,
        initialLidSleepDisabled: Bool?
    ) -> String {
        var lines = [
            "set -e",
            "mkdir -p '/Library/PrivilegedHelperTools' \(Proc.q(defaultConfigDir)) '/Library/LaunchDaemons'",
            "/bin/launchctl bootout system/\(label) 2>/dev/null || true",
            "sleep 0.2",
            "cp \(Proc.q(srcBin)) \(Proc.q(binaryPath))",
            "xattr -c \(Proc.q(binaryPath)) 2>/dev/null || true",
            "chown root:wheel \(Proc.q(binaryPath))",
            "chmod 755 \(Proc.q(binaryPath))",
            "cp \(Proc.q(tmpPlistPath)) \(Proc.q(plistPath))",
            "chown root:wheel \(Proc.q(plistPath))",
            "chmod 644 \(Proc.q(plistPath))",
        ]
        if overwriteConfig {
            lines += [
                "cp \(Proc.q(tmpConfigPath)) \(Proc.q(defaultConfigPath))",
                "chown root:wheel \(Proc.q(defaultConfigPath))",
                "chmod 644 \(Proc.q(defaultConfigPath))",
            ]
        } else {
            lines.append("if [ ! -f \(Proc.q(defaultConfigPath)) ]; then cp \(Proc.q(tmpConfigPath)) \(Proc.q(defaultConfigPath)) && chown root:wheel \(Proc.q(defaultConfigPath)) && chmod 644 \(Proc.q(defaultConfigPath)); fi")
        }
        if let desired = initialLidSleepDisabled {
            lines.append("/usr/bin/pmset -a disablesleep \(desired ? "1" : "0")")
        }
        lines += [
            "/bin/launchctl enable system/\(label) 2>/dev/null || true",
            "/bin/launchctl bootstrap system \(Proc.q(plistPath))",
        ]
        return lines.joined(separator: "; ")
    }

    /// 卸载系统 LaunchDaemon 与免密后台服务（保留或清除持久化配置可选）
    public static func uninstall(via mode: PowerManager.AuthMode = .osascript) throws {
        if isReachable(), let resp = try? send(HelperRequest(action: "uninstall"), timeoutSeconds: 5), resp.ok {
            Thread.sleep(forTimeInterval: 0.3)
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

        var addr = makeSockAddr(path)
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

    private static var daemonStopFlag: sig_atomic_t = 0
    private static var stopPipeWriteFD: Int32 = -1
    private static var guardReassertCount: Int = 0
    private static var lastGuardReassertAt: TimeInterval? = nil

    static func requestDaemonStop() {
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

    private static func drainNonBlocking(_ fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 64)
        while Darwin.read(fd, &buf, buf.count) > 0 {}
    }

    /// 启动 Unix Socket 服务，开机自动套用持久化「合盖不休眠」，并通过内核 Darwin notify 事件实现 0 空闲定时唤醒的防覆盖守护
    public static func runDaemon(
        enforceBootConfig: Bool = true,
        guardInterval: TimeInterval = 0,
        powerNotifyNames: [String] = defaultPowerNotifyNames,
        onReady: (() -> Void)? = nil
    ) throws {
        signal(SIGPIPE, SIG_IGN)
        daemonStopFlag = 0
        guardReassertCount = 0
        lastGuardReassertAt = nil

        // 自唤醒管道：SIGTERM / SIGINT / requestDaemonStop() 写入 1 字节立即唤醒阻塞式 poll(-1)
        var stopFDs: [Int32] = [-1, -1]
        guard Darwin.pipe(&stopFDs) == 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon pipe() 失败 (errno \(errno))")
        }
        setNonBlocking(stopFDs[0])
        setNonBlocking(stopFDs[1])
        stopPipeWriteFD = stopFDs[1]
        defer {
            stopPipeWriteFD = -1
            Darwin.close(stopFDs[0])
            Darwin.close(stopFDs[1])
        }

        signal(SIGTERM) { _ in PrivilegedHelper.requestDaemonStop() }
        signal(SIGINT) { _ in PrivilegedHelper.requestDaemonStop() }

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

        var addr = makeSockAddr(path)
        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(serverFD, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRes == 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon bind(\(path)) 失败 (errno \(errno))")
        }

        if geteuid() == 0 {
            let adminGID = resolveAdminGID()
            _ = chown(path, 0, adminGID)
            _ = chmod(path, 0o660)
        } else {
            _ = chmod(path, 0o600)
        }

        guard Darwin.listen(serverFD, 16) == 0 else {
            throw PrivilegedHelperError.ipcFailed("daemon listen() 失败 (errno \(errno))")
        }

        // 注册内核级电源/偏好变更文件描述符（notify_cancel 会自动关闭其 fd）
        var notifyTokens: [Int32] = []
        var notifyFDs: [Int32] = []
        for name in powerNotifyNames {
            var nfd: Int32 = -1
            var token: Int32 = NOTIFY_TOKEN_INVALID
            let status = name.withCString { cName in
                notify_register_file_descriptor(cName, &nfd, 0, &token)
            }
            if status == NOTIFY_STATUS_OK && nfd >= 0 {
                setNonBlocking(nfd)
                notifyTokens.append(token)
                notifyFDs.append(nfd)
            }
        }
        defer {
            for token in notifyTokens {
                _ = notify_cancel(token)
            }
        }

        onReady?()

        // 纯事件驱动时 poll(-1) 无限期在内核中挂起（0 次空闲定时唤醒）；仅在显式指定 guardInterval 或内核 notify 不可用时启用定时回退
        let effectiveInterval: TimeInterval = (guardInterval > 0)
            ? guardInterval
            : (notifyFDs.isEmpty ? 10.0 : 0)
        let pollMs: Int32 = effectiveInterval > 0
            ? max(20, min(5000, Int32(effectiveInterval * 1000)))
            : -1
        var lastGuardUptime = ProcessInfo.processInfo.systemUptime

        while daemonStopFlag == 0 {
            var pfds: [pollfd] = [
                pollfd(fd: serverFD, events: Int16(POLLIN), revents: 0),
                pollfd(fd: stopFDs[0], events: Int16(POLLIN), revents: 0),
            ]
            for nfd in notifyFDs {
                pfds.append(pollfd(fd: nfd, events: Int16(POLLIN), revents: 0))
            }

            let pr = pfds.withUnsafeMutableBufferPointer { buf in
                Darwin.poll(buf.baseAddress, nfds_t(buf.count), pollMs)
            }
            if pr < 0 {
                if errno == EINTR { continue }
                break
            }

            if (pfds[1].revents & Int16(POLLIN)) != 0 {
                drainNonBlocking(stopFDs[0])
                if daemonStopFlag != 0 { break }
            }

            if (pfds[0].revents & Int16(POLLIN)) != 0 {
                let clientFD = Darwin.accept(serverFD, nil, nil)
                if clientFD >= 0 {
                    handleClient(fd: clientFD)
                }
            }

            var powerEventTriggered = false
            for idx in 2..<pfds.count {
                if (pfds[idx].revents & Int16(POLLIN)) != 0 {
                    drainNonBlocking(pfds[idx].fd)
                    powerEventTriggered = true
                }
            }
            if powerEventTriggered && daemonStopFlag == 0 {
                guardPersistedLidSleepIfNeeded()
                lastGuardUptime = ProcessInfo.processInfo.systemUptime
            } else if effectiveInterval > 0 && daemonStopFlag == 0 {
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastGuardUptime >= effectiveInterval {
                    lastGuardUptime = now
                    guardPersistedLidSleepIfNeeded()
                }
            }
        }
    }

    private static func enforcePersistedPowerOnBootAsync() {
        DispatchQueue.global(qos: .userInitiated).async {
            // 系统刚启动时 powerd 可能需要几秒才接受 pmset 设置，循环重试至确认生效
            for _ in 0..<15 {
                if daemonStopFlag != 0 { return }
                guard let cfg = readPersistedConfig(), cfg.lidSleepDisabled else { return }
                if queryPmsetLidSleepDisabled() { return }
                if case .success(true) = applyPmsetLidSleepDisabled(true) {
                    return
                }
                Thread.sleep(forTimeInterval: 1.0)
            }
        }
    }

    /// 持续防覆盖守护：仅在 power.json 明确为 lidSleepDisabled == true 时运行；
    /// 通过零子进程 IOKit 读取检测 SleepDisabled 是否被第三方应用或电源事件意外改为 0，若被覆盖则立即重设。
    static func guardPersistedLidSleepIfNeeded() {
        guard let cfg = readPersistedConfig(), cfg.lidSleepDisabled else { return }
        guard !queryPmsetLidSleepDisabled() else { return }
        let ts = ISO8601DateFormatter().string(from: Date())
        switch applyPmsetLidSleepDisabled(true) {
        case .success(true):
            guardReassertCount += 1
            lastGuardReassertAt = Date().timeIntervalSince1970
            fputs("[\(ts)] DisplayFocusHelper: detected external SleepDisabled=0 reset; re-applied SleepDisabled=1 (count=\(guardReassertCount))\n", stderr)
            fflush(stderr)
        case .success(false):
            fputs("[\(ts)] DisplayFocusHelper: re-applied SleepDisabled=1 after external reset, but readback stayed 0\n", stderr)
            fflush(stderr)
        case .failure(let err):
            fputs("[\(ts)] DisplayFocusHelper: failed to re-apply SleepDisabled=1 after external reset: \(err)\n", stderr)
            fflush(stderr)
        }
    }

    private static func handleClient(fd: Int32) {
        defer { Darwin.close(fd) }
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
            daemonStopFlag = 1
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.1) {
                try? FileManager.default.removeItem(atPath: plistPath)
                try? FileManager.default.removeItem(atPath: binaryPath)
                try? FileManager.default.removeItem(atPath: configPath)
                _ = Darwin.unlink(socketPath)
                if geteuid() == 0 {
                    _ = Proc.run("/bin/launchctl", ["bootout", "system/\(label)"])
                }
            }
        }
    }

    static func processRequest(_ req: HelperRequest) -> (HelperResponse, Bool) {
        switch req.action {
        case "ping":
            let persisted = readPersistedConfig()?.lidSleepDisabled
            let actual = queryPmsetLidSleepDisabled()
            return (HelperResponse(
                ok: true,
                version: protocolVersion,
                uid: geteuid(),
                persistedLidSleepDisabled: persisted,
                actualLidSleepDisabled: actual,
                reassertCount: guardReassertCount,
                lastReassertAt: lastGuardReassertAt
            ), false)

        case "set_lid_sleep_disabled":
            guard let disabled = req.disabled else {
                return (HelperResponse(ok: false, error: "缺少 disabled 参数"), false)
            }
            do {
                let cfg = PersistentPowerConfig(lidSleepDisabled: disabled, updatedAt: Date().timeIntervalSince1970)
                try writePersistedConfig(cfg)
            } catch {
                return (HelperResponse(ok: false, error: "写入持久化配置失败：\(error)"), false)
            }
            if !disabled {
                guardReassertCount = 0
                lastGuardReassertAt = nil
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
            let persisted = readPersistedConfig()?.lidSleepDisabled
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
                  let b64 = req.plistBase64, let data = Data(base64Encoded: b64) else {
                return (HelperResponse(ok: false, error: "HiDPI 参数无效"), false)
            }
            guard (try? PropertyListSerialization.propertyList(from: data, format: nil)) is [String: Any] else {
                return (HelperResponse(ok: false, error: "HiDPI Plist 格式无效"), false)
            }
            let dir = "\(hidpiBaseDir)/DisplayVendorID-\(vHex)"
            let file = "\(dir)/DisplayProductID-\(pHex)"
            do {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try data.write(to: URL(fileURLWithPath: file), options: .atomic)
                _ = chmod(file, 0o644)
                if geteuid() == 0 { _ = chown(file, 0, 0) }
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
            try? FileManager.default.removeItem(atPath: file)
            if let contents = try? FileManager.default.contentsOfDirectory(atPath: dir), contents.isEmpty {
                try? FileManager.default.removeItem(atPath: dir)
            }
            return (HelperResponse(ok: true, version: protocolVersion, uid: geteuid()), false)

        case "uninstall":
            return (HelperResponse(ok: true, version: protocolVersion, uid: geteuid()), true)

        default:
            return (HelperResponse(ok: false, error: "不支持的操作：\(req.action)"), false)
        }
    }

    // MARK: - 内部系统调用辅助

    private static func queryPmsetLidSleepDisabled() -> Bool {
        #if DISPLAYFOCUS_FIXTURES
        if let q = pmsetQueryOverride { return q() }
        #endif
        return PowerManager.isLidSleepDisabled
    }

    private static func applyPmsetLidSleepDisabled(_ disabled: Bool) -> Result<Bool, Error> {
        #if DISPLAYFOCUS_FIXTURES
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
        guard let pw = getpwuid(uid), let name = pw.pointee.pw_name else { return false }
        let baseGID = Int32(pw.pointee.pw_gid)
        if gid_t(baseGID) == adminGID { return true }
        var ngroups: Int32 = 64
        var groups = [Int32](repeating: 0, count: Int(ngroups))
        if getgrouplist(name, baseGID, &groups, &ngroups) == -1 && ngroups > 0 {
            groups = [Int32](repeating: 0, count: Int(ngroups))
            _ = getgrouplist(name, baseGID, &groups, &ngroups)
        }
        let count = max(0, min(Int(ngroups), groups.count))
        for i in 0..<count where gid_t(groups[i]) == adminGID {
            return true
        }
        return false
    }

    private static func makeSockAddr(_ path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: UInt8.self, capacity: 104) { dst in
                let n = min(bytes.count, 103)
                for i in 0..<n { dst[i] = bytes[i] }
                dst[n] = 0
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
