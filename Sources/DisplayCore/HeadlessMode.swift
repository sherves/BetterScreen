import Foundation
import CoreGraphics
import Darwin
import IOKit
import IOKit.pwr_mgt
import notify

public struct HeadlessTicket: Codable, Equatable {
    public let token: String
    public let boot: String
    public var state: String          // "starting" | "active" | "exiting" | "stopped" | "failed" | "recoveryFailed"
    public var detail: String
    public var hostPID: Int32?
    public var virtualDisplayID: UInt32?
    public var virtualIdentity: String?
    public let spec: VirtualDisplaySpec
    public var disabledPhysicals: [DisplayRecord]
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
        guard FileManager.default.fileExists(atPath: ticketURL.path) else { return }
        try? locked {
            guard let t = try? readTicket(), t.boot != DisplayTrial.bootIdentity else { return }
            try? FileManager.default.removeItem(at: ticketURL)
            try? FileManager.default.removeItem(at: readyURL(token: t.token))
        }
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

    private static func resolvePhysicalTargetRecord(
        for phys: DisplayRecord,
        in records: [DisplayRecord],
        excludingVD vdID: UInt32?
    ) -> DisplayRecord? {
        if phys.builtin {
            if let byID = records.first(where: { $0.builtin && $0.identity == phys.identity && !$0.isVirtual && $0.synthetic != true && $0.id != vdID }) {
                return byID
            }
            return records.first(where: { $0.builtin && !$0.isVirtual && $0.synthetic != true && $0.id != vdID })
        }
        if let uuidID = DisplaySafety.displayID(forUUIDString: phys.identity),
           let rec = records.first(where: { $0.id == uuidID && !$0.isVirtual && $0.synthetic != true && $0.id != vdID }) {
            return rec
        }
        if let rec = records.first(where: { $0.identity == phys.identity && !$0.isVirtual && $0.synthetic != true && $0.id != vdID }) {
            return rec
        }
        if phys.hasUUID != true {
            return records.first(where: { $0.id == phys.id && !$0.isVirtual && $0.synthetic != true && $0.id != vdID })
        }
        return nil
    }

    // MARK: - 进入全黑真无头模式

    @discardableResult
    public static func enter(spec customSpec: VirtualDisplaySpec? = nil) throws -> HeadlessTicket {
        guard VirtualDisplay.isAvailable else { throw VirtualDisplayError.apiUnavailable }
        guard DisplayManager.privateDisableAvailable else { throw DisplayError.privateAPIUnavailable }
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw SafetyError.refused("独立后台程序 BetterScreenRecovery 缺失，无法启动无头模式")
        }

        enum EnterPreflight {
            case alreadyActive(HeadlessTicket)
            case start(token: String, targetSpec: VirtualDisplaySpec, physicals: [DisplayRecord])
        }

        let preflight: EnterPreflight = try locked {
            if let old = try? readTicket(), old.boot != DisplayTrial.bootIdentity {
                try? FileManager.default.removeItem(at: ticketURL)
                try? FileManager.default.removeItem(at: readyURL(token: old.token))
            }
            if let existing = try? readTicket(), existing.boot == DisplayTrial.bootIdentity {
                let alive = existing.hostPID.map { DisplaySafety.isManagedHelperProcess($0) } ?? isHostAlive
                if existing.state == "active" && alive {
                    return .alreadyActive(existing)
                }
                if ["starting", "exiting"].contains(existing.state) &&
                    !isTicketStaleStartingOrExiting(existing, hostAlive: alive) {
                    throw SafetyError.refused("无头模式正在切换中，请稍后再试")
                }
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
            try writeTicket(initial)
            return .start(token: token, targetSpec: targetSpec, physicals: physicals)
        }

        guard case .start(let token, let targetSpec, let physicals) = preflight else {
            if case .alreadyActive(let existing) = preflight { return existing }
            throw SafetyError.refused("无效的无头模式启动状态")
        }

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
        var vdOnlineConfirmed = false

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
            guard ticketWithVD.boot == DisplayTrial.bootIdentity,
                  ticketWithVD.token == token,
                  let vdID = ticketWithVD.virtualDisplayID, vdID != 0 else {
                throw VirtualDisplayError.creationFailed("未能读回虚拟显示器 ID")
            }
            launchedPID = ticketWithVD.hostPID ?? launchedPID

            // 1. 将虚拟显示器设为主屏（会话级）
            try DisplayManager.makeMainAny(vdID)
            for _ in 0..<20 {
                if CGDisplayIsMain(vdID) != 0 { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard CGDisplayIsOnline(vdID) != 0 && CGDisplayIsActive(vdID) != 0 && CGDisplayIsMain(vdID) != 0 else {
                throw VirtualDisplayError.notOnline(vdID)
            }
            vdOnlineConfirmed = true

            // 2. 停用前实时重解析物理显示器并写回票据日志，防止 ID 复用误关 Snug/其他虚拟屏
            let latestRecords = DisplaySafety.records()
            var targetPhysicals: [DisplayRecord] = []
            for phys in physicals {
                if let resolved = resolvePhysicalTargetRecord(for: phys, in: latestRecords, excludingVD: vdID) {
                    if !targetPhysicals.contains(where: { $0.id == resolved.id }) {
                        targetPhysicals.append(resolved)
                    }
                } else if phys.builtin {
                    targetPhysicals.append(phys)
                }
            }
            guard !targetPhysicals.isEmpty else {
                throw SafetyError.refused("停用前未能确认可管理的物理显示器")
            }
            if let b = targetPhysicals.first(where: \.builtin) {
                DisplayManager.builtinID = b.id
            }
            try locked {
                var t = try readTicket()
                guard t.boot == DisplayTrial.bootIdentity, t.token == token else {
                    throw SafetyError.refused("无头模式票据在启动期间被修改")
                }
                t.disabledPhysicals = targetPhysicals
                t.updatedAt = Date().timeIntervalSince1970
                try writeTicket(t)
            }

            // 虚拟屏已确认在线并设为主屏后再移交「自动仅外屏」监控，避免前置步骤失败时提前杀死旧 watchdog
            handedOffToHeadless = DisplayTrial.handoffToHeadless()

            // 3. 会话级（permanent: false）停用全部物理显示器（内建 + 外接），实现全黑真无头
            //    重启 Mac 时 .forSession 配置自动失效，屏幕必然恢复
            for phys in targetPhysicals where phys.id != vdID {
                guard !phys.isVirtual, phys.synthetic != true,
                      !VirtualDisplay.isManaged(vendor: CGDisplayVendorNumber(phys.id), model: CGDisplayModelNumber(phys.id)) else {
                    continue
                }
                if CGDisplayIsActive(phys.id) == 0 && CGDisplayIsOnline(phys.id) == 0 {
                    continue
                }
                try DisplayManager.configureEnabled(phys.id, false, permanent: false)
                disabledIDs.append(phys.id)
            }

            // 4. 等待所有物理显示器变为非活动，并确认虚拟屏依然在线为主屏
            var anyPhysActive = false
            for _ in 0..<20 {
                anyPhysActive = disabledIDs.contains { CGDisplayIsActive($0) != 0 }
                if !anyPhysActive { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            guard !anyPhysActive else {
                throw SafetyError.refused("部分物理显示器未能停用，已回滚")
            }
            guard CGDisplayIsOnline(vdID) != 0 && CGDisplayIsActive(vdID) != 0 && CGDisplayIsMain(vdID) != 0 else {
                throw SafetyError.refused("停用物理屏幕后虚拟显示器未保持在线主屏，已回滚")
            }

            let actualMode = DisplayManager.currentMode(vdID)?.label ?? targetSpec.label
            let finalTicket = try locked { () -> HeadlessTicket in
                var t = try readTicket()
                guard t.boot == DisplayTrial.bootIdentity, t.token == token else {
                    throw SafetyError.refused("无头模式状态已被并发修改，已回滚")
                }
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
            // 回滚：先恢复已经停用的物理屏（含已移交的内建屏），确认可用物理屏后再决定是否终止虚拟屏宿主进程
            var rollbackErrors = false
            for pid in disabledIDs.reversed() {
                if (try? DisplayManager.configureEnabled(pid, true, permanent: false)) == nil {
                    rollbackErrors = true
                }
            }
            if handedOffToHeadless {
                if (try? DisplayManager.enableBuiltin()) == nil {
                    rollbackErrors = true
                }
            }
            let anyPhysUsableAfterRollback = DisplaySafety.records().contains { !$0.isVirtual && $0.synthetic != true && $0.usable }
            let keepVirtualForSafety = vdOnlineConfirmed && (!disabledIDs.isEmpty || handedOffToHeadless) &&
                rollbackErrors && !anyPhysUsableAfterRollback && !DisplaySafety.isLidClosed

            if !keepVirtualForSafety, let host = launchedPID, DisplaySafety.isManagedHelperProcess(host) {
                _ = kill(host, SIGTERM)
            }
            try? locked {
                if var t = try? readTicket(), t.token == token {
                    t.state = keepVirtualForSafety ? "recoveryFailed" : "failed"
                    t.detail = keepVirtualForSafety
                        ? "开启无头模式回滚物理屏幕失败，保留虚拟屏防黑屏：\(error)"
                        : "开启无头模式失败：\(error)"
                    t.updatedAt = Date().timeIntervalSince1970
                    try writeTicket(t)
                }
            }
            if !keepVirtualForSafety {
                try? FileManager.default.removeItem(at: readyFile)
            }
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
                let candidateID: UInt32? = {
                    if let uuidID = DisplaySafety.displayID(forUUIDString: ext.identity) {
                        if let rec = currentRecords.first(where: { $0.id == uuidID }) {
                            return (!rec.isVirtual && rec.synthetic != true) ? rec.id : nil
                        }
                        let v = CGDisplayVendorNumber(uuidID), m = CGDisplayModelNumber(uuidID)
                        let isSynth = (v == 1970170734 && m == 1986622068)
                        return (!VirtualDisplay.isManaged(vendor: v, model: m) && !isSynth) ? uuidID : nil
                    }
                    if let rec = currentRecords.first(where: { $0.identity == ext.identity && !$0.isVirtual && $0.synthetic != true }) {
                        return rec.id
                    }
                    if ext.hasUUID != true,
                       let rec = currentRecords.first(where: { $0.id == ext.id && !$0.isVirtual && $0.synthetic != true }) {
                        return rec.id
                    }
                    return nil
                }()
                guard let candidateID, candidateID != 0, candidateID != UInt32.max,
                      candidateID != virtualID, !builtinIDs.contains(candidateID),
                      !VirtualDisplay.isManaged(vendor: CGDisplayVendorNumber(candidateID), model: CGDisplayModelNumber(candidateID)) else { continue }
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

    static func shouldKeepHostAlive(state: String) -> Bool {
        ["starting", "active", "recoveryFailed"].contains(state)
    }

    static func shouldAttemptHostRecoveryOnSignal(state: String) -> Bool {
        state == "active" || state == "recoveryFailed"
    }

    public enum HeadlessFailsafeReason: Equatable, Sendable {
        case systemWake
        case lidOpened
        case lowBattery(percent: Int)

        public var detailMessage: String {
            switch self {
            case .systemWake:
                return "系统休眠唤醒，已自动退出无头模式并恢复物理屏幕"
            case .lidOpened:
                return "检测到开盖，已自动退出无头模式并恢复物理屏幕"
            case .lowBattery(let percent):
                return "电池电量低（\(percent)%），已自动退出无头模式并恢复物理屏幕以防耗尽黑屏"
            }
        }
    }

    static func evaluateFailsafe(
        battery: BatteryStatus?,
        autoExitOnLowBattery: Bool,
        lowBatteryThreshold: Int,
        systemWoke: Bool,
        autoExitOnWake: Bool,
        wasLidClosed: Bool,
        isLidClosed: Bool,
        autoExitOnLidOpen: Bool
    ) -> HeadlessFailsafeReason? {
        if autoExitOnWake && systemWoke {
            return .systemWake
        }
        if autoExitOnLidOpen && wasLidClosed && !isLidClosed {
            return .lidOpened
        }
        if autoExitOnLowBattery,
           let b = battery,
           b.hasBattery,
           !b.isPluggedIn,
           !b.isCharging,
           let pct = b.percent,
           pct <= lowBatteryThreshold {
            return .lowBattery(percent: pct)
        }
        return nil
    }

    private final class HeadlessSystemPowerWatcher {
        private static let msgCanSystemSleep: UInt32 = 0xE0000270
        private static let msgSystemWillSleep: UInt32 = 0xE0000280
        private static let msgSystemHasPoweredOn: UInt32 = 0xE0000300

        private let lock = NSLock()
        private var pendingWake = false
        private(set) var rootPort: io_connect_t = 0
        private var notifyPort: IONotificationPortRef?
        private var notifierObject: io_object_t = 0
        private var runLoopSource: CFRunLoopSource?

        init?() {
            let refCon = Unmanaged.passUnretained(self).toOpaque()
            let port = IORegisterForSystemPower(refCon, &notifyPort, { refCon, _, messageType, messageArgument in
                guard let refCon else { return }
                let watcher = Unmanaged<HeadlessSystemPowerWatcher>.fromOpaque(refCon).takeUnretainedValue()
                switch messageType {
                case HeadlessSystemPowerWatcher.msgCanSystemSleep,
                     HeadlessSystemPowerWatcher.msgSystemWillSleep:
                    if watcher.rootPort != 0 {
                        IOAllowPowerChange(watcher.rootPort, Int(bitPattern: messageArgument))
                    }
                case HeadlessSystemPowerWatcher.msgSystemHasPoweredOn:
                    watcher.noteWake()
                default:
                    break
                }
            }, &notifierObject)
            guard port != 0, let notifyPort else {
                if let np = notifyPort { IONotificationPortDestroy(np) }
                return nil
            }
            rootPort = port
            if let source = IONotificationPortGetRunLoopSource(notifyPort)?.takeUnretainedValue() {
                runLoopSource = source
                CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
            }
        }

        func noteWake() {
            lock.lock()
            pendingWake = true
            lock.unlock()
        }

        func consumeWake() -> Bool {
            lock.lock()
            let flag = pendingWake
            pendingWake = false
            lock.unlock()
            return flag
        }

        func stop() {
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .defaultMode)
                runLoopSource = nil
            }
            if notifierObject != 0 {
                IODeregisterForSystemPower(&notifierObject)
                notifierObject = 0
            }
            if let np = notifyPort {
                IONotificationPortDestroy(np)
                notifyPort = nil
            }
            if rootPort != 0 {
                IOServiceClose(rootPort)
                rootPort = 0
            }
        }
    }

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
                  Self.shouldKeepHostAlive(state: t.state) else {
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

        let powerWatcher = HeadlessSystemPowerWatcher()
        defer { powerWatcher?.stop() }

        var lidNotifyToken: Int32 = NOTIFY_TOKEN_INVALID
        let lidNotifyOK = notify_register_check("com.apple.system.powermanagement.clamshellstate", &lidNotifyToken) == NOTIFY_STATUS_OK
        defer { if lidNotifyOK { notify_cancel(lidNotifyToken) } }

        var wasLidClosed = DisplaySafety.isLidClosed
        var nowLidClosed = wasLidClosed
        var lastBatteryCheck = ProcessInfo.processInfo.systemUptime - 10
        var lastLidPoll = ProcessInfo.processInfo.systemUptime
        var lastWall = Date().timeIntervalSince1970
        var lastUptime = ProcessInfo.processInfo.systemUptime
        var pendingFailsafe: HeadlessFailsafeReason? = nil
        var nextFailsafeRetryAt: TimeInterval = 0

        withExtendedLifetime(virtualDisplay) {
            while true {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.3))
                if hostStopRequested != 0 {
                    // 若在纯 CLI/信号场景下收到 SIGTERM/SIGINT 且票据仍处于 active/recoveryFailed（而非 exit 设置的 exiting/stopped），
                    // 必须在释放 virtualDisplay 之前先恢复物理屏幕，且仅在确认可用物理屏幕或合盖时才退出。
                    if let cur = try? locked({ try readTicket() }),
                       cur.boot == DisplayTrial.bootIdentity,
                       cur.token == token,
                       Self.shouldAttemptHostRecoveryOnSignal(state: cur.state) {
                        let outcome = restorePhysicalDisplays(for: cur, virtualID: vdID)
                        let confirmed = outcome.anyPhysicalUsable || DisplaySafety.isLidClosed
                        try? locked {
                            if var latest = try? readTicket(),
                               latest.boot == DisplayTrial.bootIdentity,
                               latest.token == token,
                               Self.shouldAttemptHostRecoveryOnSignal(state: latest.state) {
                                if confirmed {
                                    latest.state = "stopped"
                                    latest.detail = "虚拟屏宿主进程收到退出信号，已恢复物理屏幕"
                                } else {
                                    latest.state = "recoveryFailed"
                                    let errMsg = outcome.restoreError.map { "\($0)" } ?? "未检测到可用物理显示器"
                                    latest.detail = "虚拟屏宿主进程退出时未能确认物理屏幕恢复：\(errMsg)"
                                }
                                latest.updatedAt = Date().timeIntervalSince1970
                                try writeTicket(latest)
                            }
                        }
                        postChanged()
                        if !confirmed {
                            hostStopRequested = 0
                            continue
                        }
                    }
                    break
                }

                // 离线防锁死三层保护（直接守护物理屏幕，在锁屏页/无 WiFi 下照常生效）
                let nowUptime = ProcessInfo.processInfo.systemUptime
                let nowWall = Date().timeIntervalSince1970
                let wallDelta = nowWall - lastWall
                let upDelta = nowUptime - lastUptime
                lastWall = nowWall
                lastUptime = nowUptime

                var woke = powerWatcher?.consumeWake() ?? false
                if wallDelta > 30 && upDelta >= 0 && upDelta < 5 {
                    woke = true
                }

                var lidCheckFlag: Int32 = 0
                if (lidNotifyOK && notify_check(lidNotifyToken, &lidCheckFlag) == NOTIFY_STATUS_OK && lidCheckFlag != 0)
                    || (nowUptime - lastLidPoll >= 1.0) {
                    lastLidPoll = nowUptime
                    nowLidClosed = DisplaySafety.isLidClosed
                }

                let checkLowBattery = Store.headlessAutoExitOnLowBattery
                let battery: BatteryStatus? = (checkLowBattery && nowUptime - lastBatteryCheck >= 10)
                    ? {
                        lastBatteryCheck = nowUptime
                        return PowerManager.batteryStatus
                    }()
                    : nil

                if let triggered = evaluateFailsafe(
                    battery: battery,
                    autoExitOnLowBattery: checkLowBattery,
                    lowBatteryThreshold: Store.headlessLowBatteryThreshold,
                    systemWoke: woke,
                    autoExitOnWake: Store.headlessAutoExitOnWake,
                    wasLidClosed: wasLidClosed,
                    isLidClosed: nowLidClosed,
                    autoExitOnLidOpen: Store.headlessAutoExitOnLidOpen
                ) {
                    if pendingFailsafe == nil {
                        pendingFailsafe = triggered
                        nextFailsafeRetryAt = triggered == .systemWake ? (nowUptime + 0.8) : nowUptime
                    }
                }
                wasLidClosed = nowLidClosed

                if let reason = pendingFailsafe, nowUptime >= nextFailsafeRetryAt {
                    if let cur = try? locked({ try readTicket() }),
                       cur.boot == DisplayTrial.bootIdentity,
                       cur.token == token,
                       Self.shouldAttemptHostRecoveryOnSignal(state: cur.state) {
                        let outcome = restorePhysicalDisplays(for: cur, virtualID: vdID)
                        let confirmed = outcome.anyPhysicalUsable || (reason != .lidOpened && DisplaySafety.isLidClosed)
                        try? locked {
                            if var latest = try? readTicket(),
                               latest.boot == DisplayTrial.bootIdentity,
                               latest.token == token,
                               Self.shouldAttemptHostRecoveryOnSignal(state: latest.state) {
                                if confirmed {
                                    latest.state = "stopped"
                                    latest.detail = reason.detailMessage
                                } else {
                                    latest.state = "recoveryFailed"
                                    let errMsg = outcome.restoreError.map { "\($0)" } ?? "未检测到可用物理显示器"
                                    latest.detail = "\(reason.detailMessage)（待确认恢复：\(errMsg)）"
                                }
                                latest.updatedAt = Date().timeIntervalSince1970
                                try writeTicket(latest)
                            }
                        }
                        postChanged()
                        if confirmed {
                            try? FileManager.default.removeItem(at: readyFile)
                            break
                        }
                        nextFailsafeRetryAt = ProcessInfo.processInfo.systemUptime + 3.0
                    } else {
                        break
                    }
                }

                guard let t = try? locked({ try readTicket() }),
                      t.boot == DisplayTrial.bootIdentity,
                      t.token == token,
                      Self.shouldKeepHostAlive(state: t.state) else {
                    break
                }
            }
        }
    }

    public static func postChanged() {
        DistributedNotificationCenter.default().postNotificationName(
            changedDistributed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}
