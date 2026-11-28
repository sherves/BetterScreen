import Foundation
import CoreGraphics
import ColorSync
import IOKit
import Darwin

/// Snapshot and verification use actual WindowServer state, never the saved UI flag.
public struct DisplayRecord: Codable, Equatable {
    public let identity: String
    public let id: UInt32
    public let builtin: Bool
    public let active: Bool
    public let online: Bool
    public let asleep: Bool
    public let main: Bool
    public let mirror: UInt32
    public let x: Int32, y: Int32
    public let width: Int, height: Int, pixelWidth: Int, pixelHeight: Int
    public let hz: Double
    public var synthetic: Bool? = nil // older tickets/profiles omit this field
    public var vendor: UInt32? = nil
    public var model: UInt32? = nil
    public var serial: UInt32? = nil
    public var hasUUID: Bool? = nil

    /// BetterScreen 自己创建的 CGVirtualDisplay 虚拟屏（不能被自动仅外屏误判为物理外接屏）
    public var isVirtual: Bool { VirtualDisplay.isManaged(vendor: vendor, model: model) }
    public var usable: Bool { synthetic != true && online && active && !asleep && width > 1 && height > 1 && pixelWidth > 1 && pixelHeight > 1 }
    public func sameMode(as other: DisplayRecord) -> Bool {
        width == other.width && height == other.height && pixelWidth == other.pixelWidth &&
        pixelHeight == other.pixelHeight && abs(hz - other.hz) < 0.5
    }
}

public enum SafetyError: Error, CustomStringConvertible {
    case refused(String)
    public var description: String { switch self { case .refused(let text): return text } }
}

public enum DisplaySafety {
    typealias ListFn = @convention(c) (UInt32, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> CGError
    private static let listFn: ListFn? = {
        for path in ["/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
                     "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"] {
            guard let h = dlopen(path, RTLD_NOW) else { continue }
            for symbol in ["CGSGetDisplayList", "SLSGetDisplayList"] {
                if let s = dlsym(h, symbol) { return unsafeBitCast(s, to: ListFn.self) }
            }
        }
        return nil
    }()

    public static var isLidClosed: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        guard let prop = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return false
        }
        if let flag = prop as? Bool { return flag }
        if let num = prop as? NSNumber { return num.boolValue }
        return false
    }

    static func executablePath(pid: Int32) -> String? {
        guard pid > 1 else { return nil }
        var buf = [CChar](repeating: 0, count: 4096) // PROC_PIDPATHINFO_MAXSIZE (4 * MAXPATHLEN)
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        guard len > 0 else { return nil }
        buf[buf.count - 1] = 0
        return String(cString: buf)
    }

    /// Verify PID is alive AND its executable is a BetterScreen helper/CLI binary, preventing PID-reuse hazards.
    static func isManagedHelperProcess(_ pid: Int32, allowLegacy: Bool = false) -> Bool {
        guard pid > 1, kill(pid, 0) == 0, let path = executablePath(pid: pid) else { return false }
        if path.hasSuffix("/BetterScreenRecovery") || path.hasSuffix("/betterscreen") {
            return true
        }
        if allowLegacy && (path.hasSuffix("/DisplayFocusRecovery") || path.hasSuffix("/displayfocus")) {
            return true
        }
        #if BETTERSCREEN_FIXTURES
        if path.hasSuffix("/display-safety-checks") {
            return true
        }
        #endif
        return false
    }

    static func isRegularFileWithoutSymlink(parentDirs: [URL], file: URL) -> Bool {
        var st = stat()
        for dir in parentDirs {
            guard Darwin.lstat(dir.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return false }
        }
        guard Darwin.lstat(file.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return false }
        return true
    }

    public static func allIDs() -> [UInt32] {
        var ids = [UInt32](repeating: 0, count: 64), count: UInt32 = 0
        if let fn = listFn, fn(64, &ids, &count) == .success { return Array(ids.prefix(Int(count))) }
        return DisplayManager.onlineDisplayIDs()
    }
    static func uuidString(_ id: UInt32) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        let text = CFUUIDCreateString(nil, uuid) as String
        return text == "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF" ? nil : text
    }
    public static func identity(_ id: UInt32) -> String {
        if let text = uuidString(id) { return text }
        return "\(CGDisplayIsBuiltin(id) != 0)-\(ModeMemory.displayKey(id))"
    }
    /// On Apple Silicon, disabling the built-in display makes CGDisplayCreateUUIDFromDisplayID return nil
    /// while CGDisplayVendorNumber/ModelNumber/IsBuiltin remain intact on the offline display ID.
    static func matchesExpectedPanel(_ candidate: DisplayRecord, expectedIdentity: String, expectedPanel: DisplayRecord?) -> Bool {
        if candidate.identity == expectedIdentity { return true }
        guard candidate.hasUUID == false, candidate.synthetic != true,
              !candidate.online, !candidate.active,
              let expected = expectedPanel,
              let ev = expected.vendor, let em = expected.model,
              let cv = candidate.vendor, let cm = candidate.model,
              cv == ev, cm == em else { return false }
        let cs = candidate.serial ?? 0
        let es = expected.serial ?? 0
        return cs == 0 || es == 0 || cs == es
    }
    public static func records() -> [DisplayRecord] {
        var result: [DisplayRecord] = []
        let expectedPanel = DisplayTrial.recoveryBuiltinRecord ?? HeadlessMode.recoveryBuiltinRecord
        let expectedBuiltinID = expectedPanel?.identity ?? DisplayTrial.recoveryBuiltinIdentity
        for id in allIDs() {
            let vendor = CGDisplayVendorNumber(id), model = CGDisplayModelNumber(id), serial = CGDisplaySerialNumber(id)
            // CGS also exposes inactive 1x1 placeholders with all-ones IDs/UUIDs; these are not physical outputs.
            if (vendor == 0 && model == 0) || vendor == UInt32.max || model == UInt32.max { continue }
            let mode = CGDisplayCopyDisplayMode(id)
            let bounds = CGDisplayBounds(id)
            let rawBuiltin = CGDisplayIsBuiltin(id) != 0
            let online = CGDisplayIsOnline(id) != 0
            let active = CGDisplayIsActive(id) != 0
            let uuid = uuidString(id)
            let stableIdentity = uuid ?? "\(rawBuiltin)-\(ModeMemory.displayKey(id))"
            // Headless fallback temporarily labels every output builtin. Do not reclassify the
            // saved external as the panel or accept anonymous virtual 1x1 placeholders.
            if stableIdentity.hasPrefix("true-1970170734-") || stableIdentity.hasPrefix("false-1970170734-") { continue }
            let isSynthetic = vendor == 1970170734 && model == 1986622068
            let isBuiltin: Bool
            if let expectedID = expectedBuiltinID {
                let offlineAppleSiliconMatch = (uuid == nil) && rawBuiltin && !online && !active && !isSynthetic &&
                    expectedPanel?.vendor == vendor && expectedPanel?.model == model &&
                    (serial == 0 || (expectedPanel?.serial ?? 0) == 0 || serial == expectedPanel?.serial)
                isBuiltin = (stableIdentity == expectedID) || offlineAppleSiliconMatch
            } else {
                isBuiltin = rawBuiltin
            }
            let record = DisplayRecord(identity: stableIdentity, id: id,
                builtin: isBuiltin, active: active,
                online: online, asleep: CGDisplayIsAsleep(id) != 0,
                main: CGDisplayIsMain(id) != 0, mirror: CGDisplayMirrorsDisplay(id),
                x: Int32(bounds.origin.x), y: Int32(bounds.origin.y),
                width: mode?.width ?? 0, height: mode?.height ?? 0,
                pixelWidth: mode?.pixelWidth ?? 0, pixelHeight: mode?.pixelHeight ?? 0,
                hz: mode?.refreshRate ?? 0, synthetic: isSynthetic,
                vendor: vendor, model: model, serial: serial, hasUUID: uuid != nil)
            result.append(record)
        }
        return result
    }
    static func displayID(forUUIDString text: String) -> UInt32? {
        guard let uuid = CFUUIDCreateFromString(nil, text as CFString) else { return nil }
        let id = CGDisplayGetDisplayIDFromUUID(uuid)
        return (id != 0 && id != UInt32.max) ? id : nil
    }
    /// When the last active external monitor is unplugged while the built-in panel is disabled on Apple Silicon,
    /// WindowServer enters headless fallback (spawning a synthetic 0x756e6b6e/0x76697274 virtual display) and
    /// temporarily omits the built-in display ID from CGSGetDisplayList. Calling CGSConfigureDisplayEnabled(id, true)
    /// directly on the saved physical panel ID exits headless fallback and brings the panel back online.
    static func headlessRecoveryCandidateIDs(
        records: [DisplayRecord],
        expectedIdentity: String?,
        expectedPanel: DisplayRecord?,
        savedBuiltinID: UInt32? = nil,
        uuidLookup: (String) -> UInt32? = DisplaySafety.displayID(forUUIDString:)
    ) -> [UInt32] {
        guard !records.contains(where: { $0.builtin }) else { return [] }
        let occupiedIDs = Set(records.map(\.id))
        var candidates: [UInt32] = []
        func appendIfSafe(_ id: UInt32?) {
            guard let id, id != 0, id != UInt32.max, !occupiedIDs.contains(id), !candidates.contains(id) else { return }
            candidates.append(id)
        }
        if let identity = expectedIdentity { appendIfSafe(uuidLookup(identity)) }
        appendIfSafe(expectedPanel?.id)
        if records.allSatisfy({ $0.synthetic == true || $0.isVirtual || !$0.usable }) {
            appendIfSafe(savedBuiltinID)
        }
        return candidates
    }
    static func recoveryPanel(_ records: [DisplayRecord], expectedIdentity: String?, expectedPanel: DisplayRecord? = nil) throws -> DisplayRecord {
        let candidates: [DisplayRecord]
        if let identity = expectedIdentity {
            let exact = records.filter { $0.identity == identity }
            if !exact.isEmpty {
                candidates = exact
            } else {
                candidates = records.filter { $0.builtin && matchesExpectedPanel($0, expectedIdentity: identity, expectedPanel: expectedPanel) }
            }
        } else {
            candidates = records.filter { $0.builtin && $0.synthetic != true }
        }
        guard candidates.count == 1 else { throw SafetyError.refused("内屏身份缺失或不唯一，不使用主屏/第一项作为恢复目标") }
        return candidates[0]
    }
    /// Refuse mirrored/ambiguous/offline outputs rather than treating an online ghost as a recovery screen.
    static func targets(_ records: [DisplayRecord]) throws -> (DisplayRecord, DisplayRecord) {
        guard let builtin = records.first(where: { $0.builtin && $0.usable }) else {
            throw SafetyError.refused("未找到正在工作的内屏，请先恢复内屏后再试")
        }
        let external = records.filter { !$0.builtin && !$0.isVirtual && $0.usable && $0.mirror == 0 }
        guard let keep = external.first(where: { $0.main }) ?? external.first else {
            throw SafetyError.refused("没有已识别且正在工作的外屏；已接线但未识别也不能关闭内屏")
        }
        guard records.allSatisfy({ $0.mirror == 0 }) else {
            throw SafetyError.refused("当前存在镜像关系；请先恢复扩展桌面，不自动切换镜像")
        }
        guard Set(records.map(\.identity)).count == records.count else {
            throw SafetyError.refused("显示器身份重复，无法安全选择关闭及恢复对象")
        }
        return (builtin, keep)
    }
    static func validateExternal(_ before: [DisplayRecord], external: String, now: [DisplayRecord]) throws {
        guard let original = before.first(where: { $0.identity == external }),
              let current = now.first(where: { $0.identity == external }), current.usable, current.main,
              current.mirror == 0, current.sameMode(as: original) else {
            throw SafetyError.refused("外屏不再是可用主屏，或分辨率/刷新率发生变化，正在恢复原配置")
        }
        for old in before where old.usable && !old.builtin {
            guard let cur = now.first(where: { $0.identity == old.identity }), cur.usable,
                  cur.mirror == 0, cur.sameMode(as: old) else {
                throw SafetyError.refused("外接输出状态变化，正在恢复原配置")
            }
        }
    }
    static func validateDisabled(_ before: [DisplayRecord], builtin: String, external: String, now: [DisplayRecord]) throws {
        try validateExternal(before, external: external, now: now)
        let expectedPanel = before.first(where: { $0.identity == builtin })
        if now.contains(where: { matchesExpectedPanel($0, expectedIdentity: builtin, expectedPanel: expectedPanel) && $0.active }) {
            throw SafetyError.refused("驱动未停用内屏：请求已返回，但内屏仍在活动；不会改用镜像")
        }
    }
}

/// A separate CLI process owns the recovery deadline, so closing/crashing the menu app cannot cancel it.
/// It cannot recover a hung kernel/WindowServer. A successful readback is not proof of physical scan-out.
public enum DisplayTrial {
    struct Ticket: Codable {
        let token: String
        let boot: String
        let before: [DisplayRecord]
        let builtin: String
        let external: String
        let deadline: TimeInterval // monotonic uptime, shared across processes
        var changed: Bool
        var state: String
        var detail: String
        var automatic: Bool? = nil // optional so older recovery tickets remain readable
    }
    #if BETTERSCREEN_FIXTURES
    static var recoveryFolderOverride: URL?
    static var legacyRecoveryFolderOverride: URL?
    #endif
    private static var folder: URL {
        #if BETTERSCREEN_FIXTURES
        if let override = recoveryFolderOverride { return override }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/BetterScreen/Recovery")
    }
    private static var legacyFolder: URL? {
        #if BETTERSCREEN_FIXTURES
        if let override = legacyRecoveryFolderOverride { return override }
        if recoveryFolderOverride != nil { return nil }
        #endif
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/DisplayFocus/Recovery")
    }
    private static var ticketURL: URL { folder.appendingPathComponent("trial.json") }
    private static var lockURL: URL { folder.appendingPathComponent("trial.lock") }

    /// 一次性迁移旧版 DisplayFocus/Recovery/trial.json 及 disabledBuiltinID，防止热升级时正在停用内屏而失联黑屏
    public static func migrateLegacyIfNeeded() {
        DisplayManager.migrateLegacyBuiltinIDIfNeeded()
        guard let legacyDir = legacyFolder else { return }
        var dstStat = stat()
        if Darwin.lstat(ticketURL.path, &dstStat) == 0 { return }
        let legacyTrial = legacyDir.appendingPathComponent("trial.json")
        let legacyBase = legacyDir.deletingLastPathComponent()
        guard DisplaySafety.isRegularFileWithoutSymlink(parentDirs: [legacyBase, legacyDir], file: legacyTrial),
              let data = try? Data(contentsOf: legacyTrial),
              let ticket = try? JSONDecoder().decode(Ticket.self, from: data) else {
            return
        }
        var migrated = false
        try? locked {
            var checkStat = stat()
            guard Darwin.lstat(ticketURL.path, &checkStat) != 0 else { return }
            if ticket.boot == bootIdentity {
                try write(ticket)
                if DisplayManager.builtinID == nil,
                   let panel = ticket.before.first(where: { $0.builtin && $0.identity == ticket.builtin }) {
                    DisplayManager.builtinID = panel.id
                }
            }
            migrated = true
        }
        if migrated {
            _ = Darwin.unlink(legacyTrial.path)
        }
    }
    public static var isPending: Bool {
        guard let t = try? read() else { return false }
        return t.boot == bootIdentity && t.state == "armed" && t.automatic != true
    }
    static var transactionPending: Bool {
        guard let t = try? read() else { return false }
        return t.boot == bootIdentity && t.state == "armed"
    }
    public static var secondsLeft: Int {
        guard let t = try? read(), t.boot == bootIdentity, t.state == "armed", t.automatic != true else { return 0 }
        return max(0, Int(ceil(t.deadline - ProcessInfo.processInfo.systemUptime)))
    }
    public static var isMonitoring: Bool {
        guard let t = try? read() else { return false }
        return t.boot == bootIdentity && t.state == "monitoring" && guardianAlive
    }
    static var hasManagedTicket: Bool {
        guard let t = try? read() else { return false }
        return t.boot == bootIdentity && ["armed", "monitoring"].contains(t.state)
    }
    static func isRecoverableTicket(
        _ t: Ticket,
        boot: String = bootIdentity,
        headlessRecoverable: Bool = HeadlessMode.hasRecoverableTicket,
        records: () -> [DisplayRecord] = DisplaySafety.records
    ) -> Bool {
        guard t.boot == boot else { return false }
        if ["armed", "monitoring", "recoveryFailed"].contains(t.state) { return true }
        if t.state == "handedOff", !headlessRecoverable {
            return !records().contains { $0.builtin && $0.active }
        }
        return false
    }
    static var hasRecoverableTicket: Bool {
        guard let t = try? read() else { return false }
        return isRecoverableTicket(t)
    }
    static var isOrphanedHandoff: Bool {
        guard let t = try? read(), t.boot == bootIdentity, t.state == "handedOff" else { return false }
        return !HeadlessMode.hasRecoverableTicket
    }
    static var guardianAlive: Bool {
        guard let t = try? read(), t.boot == bootIdentity,
              let text = try? String(contentsOf: folder.appendingPathComponent(t.token + ".ready"), encoding: .utf8),
              let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1 else { return false }
        return DisplaySafety.isManagedHelperProcess(pid)
    }
    public static var lastDetail: String { (try? read())?.detail ?? "" }
    static var recoveryBuiltinRecord: DisplayRecord? {
        guard let t = try? read(), t.boot == bootIdentity else { return nil }
        return t.before.first(where: { $0.builtin && $0.identity == t.builtin })
    }
    static var recoveryBuiltinIdentity: String? {
        recoveryBuiltinRecord?.identity
    }

    private static func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }
    private static func read() throws -> Ticket { try JSONDecoder().decode(Ticket.self, from: Data(contentsOf: ticketURL)) }
    private static func write(_ t: Ticket) throws {
        try JSONEncoder().encode(t).write(to: ticketURL, options: .atomic)
    }
    private static func locked<T>(_ body: () throws -> T) throws -> T {
        try prepareFolder()
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw SafetyError.refused("无法建立切屏恢复锁") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw SafetyError.refused("无法锁定切屏恢复记录") }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
    private static var helper: URL {
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        if exe.lastPathComponent == "betterscreen" || exe.lastPathComponent == "BetterScreenRecovery" { return exe }
        return exe.deletingLastPathComponent().appendingPathComponent("BetterScreenRecovery")
    }
    @discardableResult
    public static func begin(automatic: Bool = false) throws -> String {
        let before = DisplaySafety.records()
        let (builtin, external) = try DisplaySafety.targets(before)
        if automatic && !AutomaticDisplayPolicy.allows(before) {
            throw SafetyError.refused("当前没有可用的内屏和外接显示器")
        }
        guard DisplayManager.privateDisableAvailable else { throw DisplayError.privateAPIUnavailable }
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw SafetyError.refused("独立恢复程序缺失，拒绝关闭内屏；请使用完整安装包")
        }
        let token = UUID().uuidString
        try locked {
            if let old = try? read(), old.boot == bootIdentity, old.state == "armed" { throw SafetyError.refused("已有切屏测试正在进行，请先保留或恢复") }
            try write(Ticket(token: token, boot: bootIdentity, before: before, builtin: builtin.identity, external: external.identity,
                deadline: ProcessInfo.processInfo.systemUptime + 25, changed: false, state: "armed", detail: "等待确认：未确认将自动恢复", automatic: automatic))
        }
        let ready = folder.appendingPathComponent("\(token).ready")
        let process = Process()
        process.executableURL = helper
        process.arguments = ["recovery-watchdog", token]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            for _ in 0..<40 {
                if FileManager.default.fileExists(atPath: ready.path) { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            guard FileManager.default.fileExists(atPath: ready.path), process.isRunning else {
                throw SafetyError.refused("独立恢复程序未就绪，未执行关闭操作")
            }
            try locked {
                var t = try read()
                guard t.boot == bootIdentity, t.token == token, t.state == "armed", t.deadline > ProcessInfo.processInfo.systemUptime else {
                    throw SafetyError.refused("切屏保护已过期，请重试")
                }
                let fresh = DisplaySafety.records()
                let (freshBuiltin, freshExternal) = try DisplaySafety.targets(fresh)
                guard freshBuiltin.identity == builtin.identity, freshExternal.identity == external.identity,
                      freshExternal.sameMode(as: external) else { throw SafetyError.refused("显示器连接或模式已变化，已取消") }
                t.changed = true
                try write(t) // persisted BEFORE touching WindowServer
                // Establish the external as main without touching its mode or refresh rate, then verify it BEFORE disabling.
                try DisplayManager.makeMain(freshExternal.id)
                for _ in 0..<10 {
                    if CGDisplayIsMain(freshExternal.id) != 0 { break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
                try DisplaySafety.validateExternal(before, external: external.identity, now: DisplaySafety.records())
                DisplayManager.builtinID = freshBuiltin.id
                try DisplayManager.configureEnabled(freshBuiltin.id, false)
                for _ in 0..<15 {
                    if CGDisplayIsActive(freshBuiltin.id) == 0 { break }
                    Thread.sleep(forTimeInterval: 0.1)
                }
                try DisplaySafety.validateDisabled(before, builtin: builtin.identity, external: external.identity, now: DisplaySafety.records())
            }
            return token
        } catch {
            // Even an API error may follow a partially applied change.
            try? revert(token: token)
            throw error
        }
    }
    public static func confirm() throws {
        try locked {
            var t = try read()
            // Legacy manual CLI trials may acknowledge a recently restored test;
            // normal automatic operation never asks for human confirmation.
            if canRememberRestoredTest(t, boot: bootIdentity, uptime: ProcessInfo.processInfo.systemUptime) {
                let now = DisplaySafety.records()
                let targets = try DisplaySafety.targets(now)
                guard targets.0.identity == t.builtin, targets.1.identity == t.external,
                      let ext = t.before.first(where: { $0.identity == t.external }), targets.1.sameMode(as: ext) else {
                    throw SafetyError.refused("测试后的外屏配置已变化，请重新测试")
                }
                t.detail = "手动测试已结束；自动模式将自动执行仅外屏"
                try write(t)
                return
            }
            guard t.boot == bootIdentity, t.state == "armed", ProcessInfo.processInfo.systemUptime < t.deadline else {
                throw SafetyError.refused("确认已超时或配置已恢复，请重新测试")
            }
            try DisplaySafety.validateDisabled(t.before, builtin: t.builtin, external: t.external, now: DisplaySafety.records())
            t.state = "monitoring"; t.detail = "已保留仅外屏；外屏断开时恢复内屏"
            try write(t)
            DisplayManager.builtinState = .disabled
            Store.defaults.set(bootIdentity + ":" + t.external, forKey: "BetterScreen.confirmedDisable")
        }
    }
    static func canRememberRestoredTest(_ t: Ticket, boot: String, uptime: TimeInterval) -> Bool {
        t.boot == boot && t.state == "restored" && t.changed && t.automatic != true &&
            t.detail == "已恢复切换前的显示配置" && uptime >= t.deadline && uptime - t.deadline <= 300
    }
    public static var automaticAllowed: Bool {
        AutomaticDisplayPolicy.allows(DisplaySafety.records())
    }
    /// Automatic readback is deliberately not recorded as a new human confirmation.
    public static func confirmAutomatically() throws {
        try locked {
            var t = try read()
            guard t.boot == bootIdentity, t.state == "armed", t.automatic == true,
                  Store.autoEnabled, AutomaticDisplayPolicy.allows(t.before),
                  ProcessInfo.processInfo.systemUptime < t.deadline else {
                throw SafetyError.refused("显示器配置已变化，重新连接内屏")
            }
            try DisplaySafety.validateDisabled(t.before, builtin: t.builtin, external: t.external, now: DisplaySafety.records())
            t.state = "monitoring"; t.detail = "已自动仅外屏，外屏断开时恢复内屏"
            try write(t)
            DisplayManager.builtinState = .disabled
        }
    }
    static let bootIdentity: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return UUID().uuidString }
        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &value, &size, nil, 0) == 0 else { return UUID().uuidString }
        return String(cString: value)
    }()
    /// 进入无头模式时安全解除当前「自动仅外屏」的失联监控，避免停用外接屏时误触发恢复内屏
    @discardableResult
    static func handoffToHeadless() -> Bool {
        var handedOff = false
        try? locked {
            guard var t = try? read(), t.boot == bootIdentity,
                  ["armed", "monitoring"].contains(t.state) else { return }
            t.state = "handedOff"
            t.detail = "已移交无头模式管理"
            try write(t)
            handedOff = true
        }
        return handedOff
    }
    public static func revert(token: String? = nil) throws {
        try locked {
            guard var t = try? read(), t.boot == bootIdentity, token == nil || t.token == token else { return }
            let canRecoverHandoff = token == nil && t.state == "handedOff" && !HeadlessMode.hasRecoverableTicket
            guard t.state == "armed" || t.state == "monitoring" ||
                  (token == nil && (t.state == "confirmed" || t.state == "recoveryFailed")) ||
                  canRecoverHandoff else { return }
            let monitoring = t.state == "monitoring" || t.state == "recoveryFailed" || t.state == "handedOff"
            if t.automatic == true && !monitoring {
                AutomaticDisplayPolicy.pause("自动关闭暂未完成")
            }
            // Clear any previous authorization before recovery, preventing automatic retry loops.
            if t.changed { Store.defaults.removeObject(forKey: "BetterScreen.confirmedDisable") }
            do {
                if t.changed {
                    // After confirmation, users may have moved windows or changed modes. Restore only
                    // the builtin on external loss, without replaying the old external layout/mode.
                    if monitoring { try DisplayManager.enableBuiltin() }
                    else { try DisplayManager.restoreSnapshot(t.before) }
                }
                t.state = "restored"; t.detail = "已恢复切换前的显示配置"
            } catch {
                if t.changed { AutomaticDisplayPolicy.pause("恢复内屏暂未完成") }
                t.state = "recoveryFailed"; t.detail = "自动恢复未能确认：\(error)"
                try write(t)
                throw error
            }
            try write(t)
        }
    }
    static func shouldRecover(deadline: TimeInterval, uptime: TimeInterval,
                              before: [DisplayRecord], external: String, now: [DisplayRecord]) -> Bool {
        guard uptime < deadline, let old = before.first(where: { $0.identity == external }),
              let current = now.first(where: { $0.identity == external }), current.usable,
              current.mirror == 0, current.sameMode(as: old) else { return true }
        return false
    }
    static func monitoringShouldRecover(external: String, now: [DisplayRecord]) -> Bool {
        let matches = now.filter { $0.identity == external }
        return matches.count != 1 || !matches[0].usable || matches[0].mirror != 0
    }
    /// Only the bundled helper calls this. No display mutation occurs before the deadline or a detected failure.
    public static func watchdog(token: String) throws {
        try locked {
            let t = try read()
            guard t.boot == bootIdentity, t.token == token, ["armed", "monitoring"].contains(t.state) else { throw SafetyError.refused("恢复票据不匹配") }
        }
        let ready = folder.appendingPathComponent("\(token).ready")
        try Data(String(ProcessInfo.processInfo.processIdentifier).utf8).write(to: ready)
        defer { try? FileManager.default.removeItem(at: ready) }
        while true {
            let t = try locked { try read() }
            guard t.boot == bootIdentity, t.token == token, ["armed", "monitoring"].contains(t.state) else { return }
            if t.state == "monitoring" {
                if monitoringShouldRecover(external: t.external, now: DisplaySafety.records()) {
                    try revert(token: token); return
                }
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            if shouldRecover(deadline: t.deadline, uptime: ProcessInfo.processInfo.systemUptime,
                             before: t.before, external: t.external, now: DisplaySafety.records()) {
                try revert(token: token); return
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }
}
