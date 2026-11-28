import Foundation
import CoreGraphics
import Darwin

public struct HeadlessTicket: Codable, Equatable {
    public let token: String
    public let boot: String
    public var state: String          // "starting" | "active" | "exiting" | "stopped" | "failed" | "recoveryFailed"
    public var detail: String
    public var hostPID: Int32?
    public var virtualDisplayID: UInt32?
    public var virtualIdentity: String?
    public let spec: VirtualDisplaySpec
    public let disabledPhysicals: [DisplayRecord]
    public let beforeRecords: [DisplayRecord]
    public var createdAt: TimeInterval?
    public var updatedAt: TimeInterval?

    public init(token: String, boot: String, state: String, detail: String,
                hostPID: Int32? = nil, virtualDisplayID: UInt32? = nil, virtualIdentity: String? = nil,
                spec: VirtualDisplaySpec, disabledPhysicals: [DisplayRecord], beforeRecords: [DisplayRecord],
                createdAt: TimeInterval? = Date().timeIntervalSince1970,
                updatedAt: TimeInterval? = nil) {
        self.token = token
        self.boot = boot
        self.state = state
        self.detail = detail
        self.hostPID = hostPID
        self.virtualDisplayID = virtualDisplayID
        self.virtualIdentity = virtualIdentity
        self.spec = spec
        self.disabledPhysicals = disabledPhysicals
        self.beforeRecords = beforeRecords
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

/// 全黑真无头模式（远程操控模式）：
/// 1. 后台托管原生分辨率 CGVirtualDisplay 并保持唤醒，供 RustDesk 等远控抓屏；
/// 2. 以会话级（.forSession）停用所有物理显示器（内建屏 + 外接屏）；
/// 3. 票据绑定 kern.bootsessionuuid，且虚拟屏与 .forSession 停用均不跨重启，重启 Mac 100% 自动取消无头模式。
public enum HeadlessMode {
    public static let changedDistributed = Notification.Name("com.betterscreen.headlessChanged")
    private static let nativeSpecKey = "BetterScreen.nativeBuiltinSpec.v1"

    #if BETTERSCREEN_FIXTURES
    static var recoveryFolderOverride: URL?
    static var legacyRecoveryFolderOverride: URL?
    #endif

    static var folder: URL {
        #if BETTERSCREEN_FIXTURES
        if let override = recoveryFolderOverride { return override }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BetterScreen/Recovery")
    }
    private static var legacyFolder: URL? {
        #if BETTERSCREEN_FIXTURES
        if let override = legacyRecoveryFolderOverride { return override }
        if recoveryFolderOverride != nil { return nil }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/DisplayFocus/Recovery")
    }
    static var ticketURL: URL { folder.appendingPathComponent("headless.json") }
    static var lockURL: URL { folder.appendingPathComponent("headless.lock") }
    static func readyURL(token: String) -> URL { folder.appendingPathComponent("headless-\(token).ready") }

    /// 一次性迁移旧版 DisplayFocus/Recovery/headless.json（防符号链接穿越，保留活跃宿主以便优雅退出）
    public static func migrateLegacyIfNeeded() {
        DisplayManager.migrateLegacyBuiltinIDIfNeeded()
        guard let legacyDir = legacyFolder else { return }
        var dstStat = stat()
        if Darwin.lstat(ticketURL.path, &dstStat) == 0 { return }
        let legacyTicketURL = legacyDir.appendingPathComponent("headless.json")
        let legacyBase = legacyDir.deletingLastPathComponent()
        guard DisplaySafety.isRegularFileWithoutSymlink(parentDirs: [legacyBase, legacyDir], file: legacyTicketURL),
              let data = try? Data(contentsOf: legacyTicketURL),
              var ticket = try? JSONDecoder().decode(HeadlessTicket.self, from: data) else {
            return
        }
        let legacyReadyURL = legacyDir.appendingPathComponent("headless-\(ticket.token).ready")
        if ticket.hostPID == nil,
           DisplaySafety.isRegularFileWithoutSymlink(parentDirs: [legacyBase, legacyDir], file: legacyReadyURL),
           let text = try? String(contentsOf: legacyReadyURL, encoding: .utf8),
           let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1 {
            ticket.hostPID = pid
        }
        let legacyHostStillRunning = ticket.boot == DisplayTrial.bootIdentity &&
            ticket.state == "active" &&
            (ticket.hostPID.map { DisplaySafety.isManagedHelperProcess($0, allowLegacy: true) } ?? false)
        var migrated = false
        try? locked {
            var checkStat = stat()
            guard Darwin.lstat(ticketURL.path, &checkStat) != 0 else { return }
            if ticket.boot == DisplayTrial.bootIdentity {
                try writeTicket(ticket)
                if DisplayManager.builtinID == nil,
                   let panel = ticket.disabledPhysicals.first(where: \.builtin) ?? ticket.beforeRecords.first(where: \.builtin) {
                    DisplayManager.builtinID = panel.id
                }
            }
            migrated = true
        }
        if migrated && !legacyHostStillRunning {
            _ = Darwin.unlink(legacyTicketURL.path)
            if DisplaySafety.isRegularFileWithoutSymlink(parentDirs: [legacyBase, legacyDir], file: legacyReadyURL) {
                _ = Darwin.unlink(legacyReadyURL.path)
            }
        }
    }

    private static func cleanupLegacyFilesIfPresent(token: String?) {
        guard let legacyDir = legacyFolder else { return }
        let legacyBase = legacyDir.deletingLastPathComponent()
        let legacyTicketURL = legacyDir.appendingPathComponent("headless.json")
        if DisplaySafety.isRegularFileWithoutSymlink(parentDirs: [legacyBase, legacyDir], file: legacyTicketURL) {
            _ = Darwin.unlink(legacyTicketURL.path)
        }
        if let token {
            let legacyReadyURL = legacyDir.appendingPathComponent("headless-\(token).ready")
            if DisplaySafety.isRegularFileWithoutSymlink(parentDirs: [legacyBase, legacyDir], file: legacyReadyURL) {
                _ = Darwin.unlink(legacyReadyURL.path)
            }
        }
    }

    private static var helper: URL {
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        if exe.lastPathComponent == "betterscreen" || exe.lastPathComponent == "BetterScreenRecovery" { return exe }
        return exe.deletingLastPathComponent().appendingPathComponent("BetterScreenRecovery")
    }

    private static func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
    static func readTicket() throws -> HeadlessTicket {
        try JSONDecoder().decode(HeadlessTicket.self, from: Data(contentsOf: ticketURL))
    }
    static func writeTicket(_ t: HeadlessTicket) throws {
        try prepareFolder()
        try JSONEncoder().encode(t).write(to: ticketURL, options: .atomic)
    }
    private static func locked<T>(_ body: () throws -> T) throws -> T {
        try prepareFolder()
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw SafetyError.refused("无法建立无头模式锁") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw SafetyError.refused("无法锁定无头模式状态文件") }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    // MARK: - 状态查询（全部绑定当前 kern.bootsessionuuid，重启自动失效）

    public static var currentBootTicket: HeadlessTicket? {
        guard let t = try? readTicket(), t.boot == DisplayTrial.bootIdentity else { return nil }
        return t
    }

    public static var isActive: Bool {
        currentBootTicket?.state == "active"
    }

    public static var isStarting: Bool {
        currentBootTicket?.state == "starting"
    }

    static func ticketAge(_ t: HeadlessTicket, now: TimeInterval = Date().timeIntervalSince1970) -> TimeInterval {
        if let ts = t.updatedAt ?? t.createdAt {
            return max(0, now - ts)
        }
        if let mtime = (try? FileManager.default.attributesOfItem(atPath: ticketURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 {
            return max(0, now - mtime)
        }
        return .infinity
    }

    static func isTicketStaleStartingOrExiting(
        _ t: HeadlessTicket,
        hostAlive: Bool,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> Bool {
        guard t.state == "starting" || t.state == "exiting" else { return false }
        let age = ticketAge(t, now: now)
        return (!hostAlive && age > 15) || age > 30
    }

    public static var isStaleStartingOrExiting: Bool {
        guard let t = currentBootTicket, t.state == "starting" || t.state == "exiting" else { return false }
        return isTicketStaleStartingOrExiting(t, hostAlive: isHostAlive)
    }

    public static var hasRecoverableTicket: Bool {
        guard let t = currentBootTicket else { return false }
        return ["starting", "active", "exiting", "recoveryFailed"].contains(t.state)
    }

    public static var recoveryBuiltinRecord: DisplayRecord? {
        guard let t = currentBootTicket,
              ["starting", "active", "exiting", "recoveryFailed"].contains(t.state) else { return nil }
        return t.disabledPhysicals.first(where: \.builtin) ?? t.beforeRecords.first(where: \.builtin)
    }

    public static var isHostAlive: Bool {
        guard let t = currentBootTicket else { return false }
        let pid: Int32? = t.hostPID ?? {
            guard let text = try? String(contentsOf: readyURL(token: t.token), encoding: .utf8) else { return nil }
            return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }()
        guard let pid, pid > 1 else { return false }
        return DisplaySafety.isManagedHelperProcess(pid)
    }

    public static var statusSummary: String {
        guard let t = currentBootTicket else { return "未开启" }
        switch t.state {
        case "active":
            if isHostAlive {
                return "运行中（\(t.spec.label)）"
            }
            return "虚拟屏已退出，待恢复"
        case "starting":
            return isStaleStartingOrExiting ? "启动异常，待恢复" : "正在启动无头模式…"
        case "exiting":
            return isStaleStartingOrExiting ? "退出未完成，待恢复" : "正在退出无头模式…"
        case "recoveryFailed":
            return "恢复未确认：\(t.detail)"
        default:
            return "未开启"
        }
    }

    /// 清理上一次开机遗留的无头票据，确保重启后 100% 干净回到正常模式
    public static func cleanupStaleBootTickets() {
        guard let t = try? readTicket(), t.boot != DisplayTrial.bootIdentity else { return }
        try? FileManager.default.removeItem(at: ticketURL)
        try? FileManager.default.removeItem(at: readyURL(token: t.token))
    }

    // MARK: - 原生内建屏分辨率记录

    public static var savedNativeSpec: VirtualDisplaySpec? {
        get {
            guard let data = Store.defaults.data(forKey: nativeSpecKey) else { return nil }
            return try? JSONDecoder().decode(VirtualDisplaySpec.self, from: data)
        }
        set {
            if let v = newValue, let data = try? JSONEncoder().encode(v) {
                Store.defaults.set(data, forKey: nativeSpecKey)
            } else {
                Store.defaults.removeObject(forKey: nativeSpecKey)
            }
        }
    }

    public static func captureNativeSpecIfAvailable(records: [DisplayRecord]? = nil) {
        let recs = records ?? DisplaySafety.records()
        guard let builtin = recs.first(where: { $0.builtin && $0.usable }) else { return }
        let mm = CGDisplayScreenSize(builtin.id)
        savedNativeSpec = VirtualDisplaySpec.fromBuiltinRecord(builtin, sizeMM: mm)
    }

    public static func resolveDefaultSpec(records: [DisplayRecord]? = nil) -> VirtualDisplaySpec {
        let recs = records ?? DisplaySafety.records()
        if let builtin = recs.first(where: { $0.builtin && $0.usable }) {
            let spec = VirtualDisplaySpec.fromBuiltinRecord(builtin, sizeMM: CGDisplayScreenSize(builtin.id))
            savedNativeSpec = spec
            return spec
        }
        if let saved = DisplayTrial.recoveryBuiltinRecord {
            return VirtualDisplaySpec.fromBuiltinRecord(saved, sizeMM: nil)
        }
        if let stored = savedNativeSpec {
            return stored
        }
        return .defaultFallback
    }

    // MARK: - 进入全黑真无头模式

    @discardableResult
    public static func enter(spec customSpec: VirtualDisplaySpec? = nil) throws -> HeadlessTicket {
        guard VirtualDisplay.isAvailable else { throw VirtualDisplayError.apiUnavailable }
        guard DisplayManager.privateDisableAvailable else { throw DisplayError.privateAPIUnavailable }
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw SafetyError.refused("独立后台程序 BetterScreenRecovery 缺失，无法启动无头模式")
        }

        cleanupStaleBootTickets()
        if let existing = currentBootTicket, existing.state == "active", isHostAlive {
            return existing
        }

        let before = DisplaySafety.records()
        captureNativeSpecIfAvailable(records: before)
        let targetSpec = customSpec ?? resolveDefaultSpec(records: before)

        // 收集所有需要停用（以及退出时需要恢复）的物理显示器：内建屏 + 全部已连接外接屏
        var physicals = before.filter { !$0.isVirtual && $0.synthetic != true && ($0.builtin || $0.active || $0.online) }
        if !physicals.contains(where: \.builtin), let trialBuiltin = DisplayTrial.recoveryBuiltinRecord {
            physicals.insert(trialBuiltin, at: 0)
        }
        guard !physicals.isEmpty else {
            throw SafetyError.refused("未检测到可管理的物理显示器")
        }

        let token = UUID().uuidString
        let nowTS = Date().timeIntervalSince1970
        let initial = HeadlessTicket(
            token: token,
            boot: DisplayTrial.bootIdentity,
            state: "starting",
            detail: "正在创建虚拟显示器并关闭物理屏幕",
            spec: targetSpec,
            disabledPhysicals: physicals,
            beforeRecords: before,
            createdAt: nowTS,
            updatedAt: nowTS
        )
        try locked { try writeTicket(initial) }

        let readyFile = readyURL(token: token)
        try? FileManager.default.removeItem(at: readyFile)

        let proc = Process()
        proc.executableURL = helper
        proc.arguments = ["headless-host", token]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        var disabledIDs: [UInt32] = []
        var launchedPID: Int32?
        var handedOffToHeadless = false

        do {
            try proc.run()
            launchedPID = proc.processIdentifier
            var ready = false
            for _ in 0..<160 { // 8 seconds
                if FileManager.default.fileExists(atPath: readyFile.path) {
                    ready = true
                    break
                }
                if !proc.isRunning { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            guard ready else {
                throw VirtualDisplayError.creationFailed("无头虚拟屏后台进程未能就绪（可能被系统拒绝）")
            }

            let ticketWithVD = try locked { try readTicket() }
            guard ticketWithVD.token == token, let vdID = ticketWithVD.virtualDisplayID, vdID != 0 else {
                throw VirtualDisplayError.creationFailed("未能读回虚拟显示器 ID")
            }
            launchedPID = ticketWithVD.hostPID ?? launchedPID

            // 1. 将虚拟显示器设为主屏（会话级）
            try DisplayManager.makeMainAny(vdID)
            for _ in 0..<20 {
                if CGDisplayIsMain(vdID) != 0 { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard CGDisplayIsOnline(vdID) != 0 && CGDisplayIsActive(vdID) != 0 else {
                throw VirtualDisplayError.notOnline(vdID)
            }

            // 2. 记录物理内屏 ID 以便退出时精确唤醒
            if let b = physicals.first(where: \.builtin) {
                DisplayManager.builtinID = b.id
            }

            // 虚拟屏已确认在线并设为主屏后再移交「自动仅外屏」监控，避免前置步骤失败时提前杀死旧 watchdog
            handedOffToHeadless = DisplayTrial.handoffToHeadless()

            // 3. 会话级（permanent: false）停用全部物理显示器（内建 + 外接），实现全黑真无头
            //    重启 Mac 时 .forSession 配置自动失效，屏幕必然恢复
            for phys in physicals where phys.id != vdID {
                if CGDisplayIsActive(phys.id) == 0 && CGDisplayIsOnline(phys.id) == 0 {
                    continue
                }
                try DisplayManager.configureEnabled(phys.id, false, permanent: false)
                disabledIDs.append(phys.id)
            }

            // 4. 等待所有物理显示器变为非活动，并确认虚拟屏依然在线为主屏
            for _ in 0..<20 {
                let anyPhysActive = disabledIDs.contains { CGDisplayIsActive($0) != 0 }
                if !anyPhysActive { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard CGDisplayIsOnline(vdID) != 0 && CGDisplayIsActive(vdID) != 0 else {
                throw SafetyError.refused("停用物理屏幕后虚拟显示器异常离线，已回滚")
            }

            let actualMode = DisplayManager.currentMode(vdID)?.label ?? targetSpec.label
            let finalTicket = try locked { () -> HeadlessTicket in
                var t = try readTicket()
                t.state = "active"
                t.detail = "全黑无头模式运行中（虚拟屏 \(actualMode)）；执行 headless off 或重启即可恢复"
                t.updatedAt = Date().timeIntervalSince1970
                try writeTicket(t)
                return t
            }
            DisplayManager.builtinState = .disabled
            postChanged()
            return finalTicket
        } catch {
            // 回滚：先恢复已经停用的物理屏（含已移交的内建屏），再终止虚拟屏后台进程
            for pid in disabledIDs.reversed() {
                try? DisplayManager.configureEnabled(pid, true, permanent: false)
            }
            if handedOffToHeadless {
                try? DisplayManager.enableBuiltin()
            }
            if let host = launchedPID, DisplaySafety.isManagedHelperProcess(host) {
                _ = kill(host, SIGTERM)
            }
            try? locked {
                if var t = try? readTicket(), t.token == token {
                    t.state = "failed"
                    t.detail = "开启无头模式失败：\(error)"
                    t.updatedAt = Date().timeIntervalSince1970
                    try writeTicket(t)
                }
            }
            try? FileManager.default.removeItem(at: readyFile)
            postChanged()
            throw error
        }
    }

    // MARK: - 退出无头模式（无需重启即可立即恢复所有物理屏幕）

    private static func restorePhysicalDisplays(
        for ticket: HeadlessTicket?,
        virtualID: UInt32?
    ) -> (restoreError: Error?, anyPhysicalUsable: Bool) {
        var restoreError: Error?
        let hasBuiltinTarget = ticket?.disabledPhysicals.contains(where: \.builtin)
            ?? (DisplaySafety.records().contains(where: \.builtin) || DisplayManager.builtinID != nil)
        if hasBuiltinTarget {
            do {
                try DisplayManager.enableBuiltin()
            } catch {
                restoreError = error
            }
        }

        // 恢复曾被停用的外接物理显示器（若线缆仍在连接）
        let externals = ticket?.disabledPhysicals.filter { !$0.builtin } ?? []
        if !externals.isEmpty {
            let currentRecords = DisplaySafety.records()
            let builtinIDs = Set(currentRecords.filter(\.builtin).map(\.id))
            for ext in externals {
                let candidateID = DisplaySafety.displayID(forUUIDString: ext.identity) ?? ext.id
                guard candidateID != 0, candidateID != UInt32.max,
                      candidateID != virtualID, !builtinIDs.contains(candidateID) else { continue }
                try? DisplayManager.configureEnabled(candidateID, true, permanent: false)
            }
            // 无内建屏的台式 Mac（或内建屏恢复失败时）等待外接屏完成 DP/HDMI 链路协商（最多 6 秒）
            if !hasBuiltinTarget || restoreError != nil {
                for _ in 0..<30 {
                    let recs = DisplaySafety.records()
                    if recs.contains(where: { !$0.isVirtual && $0.synthetic != true && $0.usable }) {
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.2)
                }
            } else {
                Thread.sleep(forTimeInterval: 0.4)
            }
        }

        let afterRestore = DisplaySafety.records()
        let anyPhysicalUsable = afterRestore.contains { !$0.isVirtual && $0.synthetic != true && $0.usable }
        if restoreError == nil && !hasBuiltinTarget && !externals.isEmpty && !anyPhysicalUsable {
            restoreError = SafetyError.refused("6秒内未确认外接物理显示器恢复")
        }
        return (restoreError, anyPhysicalUsable)
    }

    public static func exit() throws {
        migrateLegacyIfNeeded()
        let ticket = currentBootTicket
        let virtualID = ticket?.virtualDisplayID
        let hostPID: Int32? = ticket.flatMap { t in
            if let p = t.hostPID, p > 1 { return p }
            if let text = try? String(contentsOf: readyURL(token: t.token), encoding: .utf8),
               let p = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), p > 1 { return p }
            return nil
        }

        // 第一步：在虚拟屏仍然存活时，先恢复全部物理显示器，避免出现零显示器空窗
        let outcome = restorePhysicalDisplays(for: ticket, virtualID: virtualID)

        // 若恢复失败且当前也没有其他可用物理屏幕，则拒绝销毁虚拟屏，防止失联
        if let err = outcome.restoreError, !outcome.anyPhysicalUsable && !DisplaySafety.isLidClosed {
            try? locked {
                if var t = try? readTicket(), t.boot == DisplayTrial.bootIdentity {
                    t.state = "recoveryFailed"
                    t.detail = "退出无头模式时未能确认物理屏幕恢复：\(err)"
                    t.updatedAt = Date().timeIntervalSince1970
                    try writeTicket(t)
                }
            }
            postChanged()
            throw err
        }

        // 第二步：物理屏幕确认回来后，安全关闭虚拟屏后台进程（含旧版 DisplayFocusRecovery 宿主）
        if let t = ticket {
            try? locked {
                if var cur = try? readTicket(), cur.token == t.token {
                    cur.state = "exiting"
                    cur.detail = "正在关闭虚拟显示器"
                    cur.updatedAt = Date().timeIntervalSince1970
                    try writeTicket(cur)
                }
            }
            cleanupLegacyFilesIfPresent(token: t.token)
            if let pid = hostPID, DisplaySafety.isManagedHelperProcess(pid, allowLegacy: true) {
                _ = kill(pid, SIGTERM)
                for _ in 0..<30 {
                    if !DisplaySafety.isManagedHelperProcess(pid, allowLegacy: true) { break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
                if DisplaySafety.isManagedHelperProcess(pid, allowLegacy: true) {
                    _ = kill(pid, SIGKILL)
                    Thread.sleep(forTimeInterval: 0.2)
                }
            }
            try? FileManager.default.removeItem(at: readyURL(token: t.token))
            try? locked {
                if var cur = try? readTicket(), cur.token == t.token {
                    cur.state = "stopped"
                    cur.detail = "已退出无头模式，物理屏幕已恢复"
                    cur.updatedAt = Date().timeIntervalSince1970
                    try writeTicket(cur)
                }
            }
        }
        postChanged()
    }

    // MARK: - 独立虚拟屏宿主进程（BetterScreenRecovery headless-host <token>）

    private static var hostStopRequested: sig_atomic_t = 0

    public static func runHost(token: String) throws {
        // 脱离终端会话并忽略 SIGHUP，确保关闭终端或断开 SSH 后虚拟屏持续存活
        _ = setsid()
        signal(SIGHUP, SIG_IGN)
        hostStopRequested = 0
        signal(SIGTERM) { _ in HeadlessMode.hostStopRequested = 1 }
        signal(SIGINT) { _ in HeadlessMode.hostStopRequested = 1 }

        let initial = try locked { () -> HeadlessTicket in
            let t = try readTicket()
            guard t.boot == DisplayTrial.bootIdentity, t.token == token,
                  ["starting", "active"].contains(t.state) else {
                throw SafetyError.refused("无头模式票据不匹配或已失效")
            }
            return t
        }

        // 无头模式期间自动持系统防空闲息屏/休眠断言，避免 RustDesk 画面休眠断流
        let awakeToken = KeepAwakeManager.acquire(reason: "BetterScreen Headless")
        defer { awakeToken.release() }

        let virtualDisplay = try VirtualDisplay(spec: initial.spec)
        let vdID = virtualDisplay.displayID
        let vdIdentity = DisplaySafety.identity(vdID)
        let pid = getpid()

        try locked {
            var t = try readTicket()
            guard t.boot == DisplayTrial.bootIdentity, t.token == token else {
                throw SafetyError.refused("无头模式票据在启动期间已变更")
            }
            t.hostPID = pid
            t.virtualDisplayID = vdID
            t.virtualIdentity = vdIdentity
            t.updatedAt = Date().timeIntervalSince1970
            try writeTicket(t)
        }

        let readyFile = readyURL(token: token)
        try Data(String(pid).utf8).write(to: readyFile, options: .atomic)
        defer { try? FileManager.default.removeItem(at: readyFile) }

        withExtendedLifetime(virtualDisplay) {
            while hostStopRequested == 0 {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.3))
                if hostStopRequested != 0 { break }
                guard let t = try? locked({ try readTicket() }),
                      t.boot == DisplayTrial.bootIdentity,
                      t.token == token,
                      ["starting", "active"].contains(t.state) else {
                    break
                }
            }
            // 若在纯 CLI 场景下收到 SIGTERM/SIGINT 且票据仍处于 active（而非 HeadlessMode.exit 设置的 exiting），
            // 必须在释放 virtualDisplay 之前先恢复物理屏幕，避免留下全黑失联状态。
            if let cur = try? locked({ try readTicket() }),
               cur.boot == DisplayTrial.bootIdentity,
               cur.token == token,
               cur.state == "active" {
                let outcome = restorePhysicalDisplays(for: cur, virtualID: vdID)
                try? locked {
                    if var latest = try? readTicket(),
                       latest.boot == DisplayTrial.bootIdentity,
                       latest.token == token,
                       latest.state == "active" {
                        if let err = outcome.restoreError, !outcome.anyPhysicalUsable && !DisplaySafety.isLidClosed {
                            latest.state = "recoveryFailed"
                            latest.detail = "虚拟屏宿主进程退出时未能确认物理屏幕恢复：\(err)"
                        } else {
                            latest.state = "stopped"
                            latest.detail = "虚拟屏宿主进程收到退出信号，已恢复物理屏幕"
                        }
                        latest.updatedAt = Date().timeIntervalSince1970
                        try writeTicket(latest)
                    }
                }
                postChanged()
            }
        }
    }

    public static func postChanged() {
        DistributedNotificationCenter.default().postNotificationName(
            changedDistributed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}
