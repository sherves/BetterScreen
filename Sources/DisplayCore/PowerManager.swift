import Foundation
import IOKit
import IOKit.pwr_mgt
import IOKit.ps
import Darwin

public enum PowerError: Error, CustomStringConvertible {
    case cancelled
    case privileged(String)
    case verificationFailed(Bool)
    public var description: String {
        switch self {
        case .cancelled:
            return "已取消管理员授权"
        case .privileged(let msg):
            return "电源设置失败：\(msg)"
        case .verificationFailed(let expected):
            return expected
                ? "未能开启合盖不休眠（SleepDisabled 仍为 0）"
                : "未能恢复正常合盖休眠（SleepDisabled 仍为 1）"
        }
    }
}

public enum PowerSource: String, Sendable {
    case ac, battery, unknown
    public var zh: String {
        switch self {
        case .ac: return "外接电源"
        case .battery: return "电池供电"
        case .unknown: return "未知电源"
        }
    }
}

public struct BatteryStatus: Equatable, Sendable {
    public let hasBattery: Bool
    public let percent: Int?
    public let isCharging: Bool
    public let isPluggedIn: Bool

    public init(hasBattery: Bool, percent: Int?, isCharging: Bool, isPluggedIn: Bool) {
        self.hasBattery = hasBattery
        self.percent = percent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
    }
}

/// 管理系统合盖不休眠（pmset SleepDisabled）与电源状态查询
public enum PowerManager {
    public static let changedDistributed = Notification.Name("com.betterscreen.powerChanged")

    public enum AuthMode {
        case appleScript
        case osascript
        case sudoOrPrompt
    }

    public static func parseSleepDisabled(from output: String) -> Bool? {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("SleepDisabled") else { continue }
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { continue }
            switch parts[1].lowercased() {
            case "1", "true", "yes": return true
            case "0", "false", "no": return false
            default: continue
            }
        }
        return nil
    }

    public static func parsePowerSource(from output: String) -> PowerSource {
        if output.contains("AC Power") { return .ac }
        if output.contains("Battery Power") { return .battery }
        return .unknown
    }

    public static var isLidSleepDisabled: Bool {
        // Fast zero-subprocess IOKit readback from IOPMrootDomain; falls back to pmset -g if absent.
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            if let prop = IORegistryEntryCreateCFProperty(service, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                if let flag = prop as? Bool { return flag }
                if let num = prop as? NSNumber { return num.boolValue }
            }
        }
        let res = Proc.run("/usr/bin/pmset", ["-g"])
        return parseSleepDisabled(from: res.output) ?? false
    }

    public static var persistedLidSleepDisabled: Bool? {
        PrivilegedHelper.readPersistedConfig()?.lidSleepDisabled
    }

    public static var powerSource: PowerSource {
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let type = IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String? {
            if type == kIOPSACPowerValue { return .ac }
            if type == kIOPSBatteryPowerValue { return .battery }
        }
        let res = Proc.run("/usr/bin/pmset", ["-g", "ps"])
        return parsePowerSource(from: res.output)
    }

    /// 零子进程读取 IOKit 电池电量与充电状态（台式 Mac 返回 hasBattery = false）
    public static var batteryStatus: BatteryStatus {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryStatus(hasBattery: false, percent: nil, isCharging: false, isPluggedIn: powerSource == .ac)
        }
        let pluggedByType = (IOPSGetProvidingPowerSourceType(blob)?.takeRetainedValue() as String?) == kIOPSACPowerValue
        for item in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any] else { continue }
            let type = desc[kIOPSTypeKey as String] as? String
            guard type == kIOPSInternalBatteryType else { continue }
            let cur = (desc[kIOPSCurrentCapacityKey as String] as? NSNumber)?.doubleValue
            let maxCap = (desc[kIOPSMaxCapacityKey as String] as? NSNumber)?.doubleValue
            let pct: Int? = {
                guard let cur, let maxCap, maxCap > 0 else { return nil }
                return min(100, max(0, Int((cur / maxCap * 100.0).rounded())))
            }()
            let charging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
            let state = desc[kIOPSPowerSourceStateKey as String] as? String
            let plugged = pluggedByType || (state == kIOPSACPowerValue)
            return BatteryStatus(hasBattery: true, percent: pct, isCharging: charging, isPluggedIn: plugged)
        }
        return BatteryStatus(hasBattery: false, percent: nil, isCharging: false, isPluggedIn: pluggedByType)
    }

    /// 菜单栏启动或系统唤醒后调用：若管理员后台服务在线且持久化为永久开启，则免密确保 SleepDisabled 同步生效
    public static func syncPersistedIfNeeded() {
        guard PrivilegedHelper.isReachable() else { return }
        _ = try? PrivilegedHelper.syncLidSleep()
    }

    public static func setLidSleepDisabled(_ disabled: Bool, via mode: AuthMode = .sudoOrPrompt) throws {
        // 1. 优先通过已运行的 root 免密后台服务执行（零弹窗 + 写入持久化配置，重启自动保持）
        if PrivilegedHelper.isReachable() {
            do {
                try PrivilegedHelper.setLidSleepDisabled(disabled)
                postChanged()
                return
            } catch let err as PrivilegedHelperError {
                throw PowerError.privileged(err.description)
            }
        }

        // 2. 若本身已是 root，直接写入持久化配置并应用 pmset
        let value = disabled ? "1" : "0"
        if geteuid() == 0 {
            try? PrivilegedHelper.writePersistedConfig(
                PersistentPowerConfig(lidSleepDisabled: disabled, updatedAt: Date().timeIntervalSince1970))
            let res = Proc.run("/usr/bin/pmset", ["-a", "disablesleep", value])
            guard res.status == 0 else { throw PowerError.privileged(res.output) }
            guard isLidSleepDisabled == disabled else {
                throw PowerError.verificationFailed(disabled)
            }
            postChanged()
            return
        }

        // 3. 尚未安装后台服务时：通过一次管理员授权自动安装 root LaunchDaemon + 持久化并立即生效，后续永久免密
        if PrivilegedHelper.sourceBinaryPath() != nil {
            do {
                try PrivilegedHelper.install(initialLidSleepDisabled: disabled, via: mode)
                postChanged()
                return
            } catch let err as PrivilegedHelperError {
                if case .cancelled = err { throw PowerError.cancelled }
                throw PowerError.privileged(err.description)
            }
        }

        // 4. 兜底（无独立 helper 可执行文件时的单次提权）
        switch mode {
        case .appleScript:
            try runPrivilegedPmset(value, via: .appleScript)
        case .osascript:
            try runPrivilegedPmset(value, via: .osascript)
        case .sudoOrPrompt:
            if isatty(STDIN_FILENO) != 0 {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
                p.arguments = ["/usr/bin/pmset", "-a", "disablesleep", value]
                do {
                    try p.run()
                    p.waitUntilExit()
                } catch {
                    throw PowerError.privileged("\(error)")
                }
                guard p.terminationStatus == 0 else {
                    throw PowerError.privileged("sudo 退出码 \(p.terminationStatus)")
                }
            } else {
                try runPrivilegedPmset(value, via: .osascript)
            }
        }
        guard isLidSleepDisabled == disabled else {
            throw PowerError.verificationFailed(disabled)
        }
        postChanged()
    }

    private static func runPrivilegedPmset(_ value: String, via runner: HiDPIOverride.Runner) throws {
        let cmd = "/usr/bin/pmset -a disablesleep \(value)"
        do {
            try HiDPIOverride.runPrivileged(cmd, via: runner)
        } catch let err as ScaleError {
            switch err {
            case .cancelled: throw PowerError.cancelled
            case .privileged(let m): throw PowerError.privileged(m)
            default: throw PowerError.privileged("\(err)")
            }
        }
    }

    public static func postChanged() {
        DistributedNotificationCenter.default().postNotificationName(
            changedDistributed, object: nil, userInfo: nil, deliverImmediately: true)
    }
}

/// 无需管理员密码的防空闲息屏/防空闲休眠（基于 IOKit 电源断言）
public enum KeepAwakeManager {
    public final class AssertionToken {
        private let lock = NSLock()
        private var displayAssertion: IOPMAssertionID = 0
        private var systemAssertion: IOPMAssertionID = 0
        private var active = false

        init(reason: String) {
            var dID: IOPMAssertionID = 0
            let dErr = IOPMAssertionCreateWithName(
                "PreventUserIdleDisplaySleep" as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason as CFString,
                &dID
            )
            if dErr == kIOReturnSuccess { displayAssertion = dID }

            var sID: IOPMAssertionID = 0
            let sErr = IOPMAssertionCreateWithName(
                "PreventUserIdleSystemSleep" as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason as CFString,
                &sID
            )
            if sErr == kIOReturnSuccess { systemAssertion = sID }
            active = (displayAssertion != 0 || systemAssertion != 0)
        }

        public var isActive: Bool {
            lock.lock(); defer { lock.unlock() }
            return active
        }

        public func release() {
            lock.lock()
            let d = displayAssertion; displayAssertion = 0
            let s = systemAssertion; systemAssertion = 0
            active = false
            lock.unlock()
            if d != 0 { IOPMAssertionRelease(d) }
            if s != 0 { IOPMAssertionRelease(s) }
        }

        deinit { release() }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var sharedToken: AssertionToken?

    public static func acquire(reason: String) -> AssertionToken {
        AssertionToken(reason: reason)
    }

    public static var enabled: Bool {
        get { Store.keepAwakeEnabled }
        set { Store.keepAwakeEnabled = newValue }
    }

    public static var isHolding: Bool {
        lock.lock(); defer { lock.unlock() }
        return sharedToken?.isActive == true
    }

    public static func syncWithPreference() {
        let want = Store.keepAwakeEnabled
        lock.lock()
        if want {
            if sharedToken?.isActive != true {
                sharedToken = AssertionToken(reason: "BetterScreen KeepAwake")
            }
        } else {
            let old = sharedToken
            sharedToken = nil
            lock.unlock()
            old?.release()
            return
        }
        lock.unlock()
    }

    public static func setEnabled(_ on: Bool, applyLocally: Bool = true) {
        Store.keepAwakeEnabled = on
        if applyLocally { syncWithPreference() }
        PowerManager.postChanged()
    }
}
