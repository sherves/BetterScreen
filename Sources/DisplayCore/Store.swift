import Foundation
import CoreGraphics

/// 应用护眼外观主题模式
public enum AppAppearance: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "日间护眼"
        case .dark: return "夜间护眼"
        }
    }

    public var shortTitle: String {
        switch self {
        case .system: return "系统"
        case .light: return "日间"
        case .dark: return "夜间"
        }
    }

    public var subtitle: String {
        switch self {
        case .system: return "随 macOS 明暗自动切换护眼主题"
        case .light: return "柔和护眼浅色底色 · 无纯白眩光"
        case .dark: return "柔和护眼深色底色 · 减少纯黑光晕"
        }
    }

    public var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    public var next: AppAppearance {
        switch self {
        case .system: return .light
        case .light: return .dark
        case .dark: return .system
        }
    }
}

/// 日间护眼配色方案（默认米白暖纸，无纯白 #FFFFFF）
public enum DayThemePreset: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case warmCream
    case sageGreen
    case mistBlue
    case softApricot

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .warmCream: return "米白暖纸"
        case .sageGreen: return "豆沙护眼绿"
        case .mistBlue: return "淡雾晴蓝"
        case .softApricot: return "暖杏羊皮纸"
        }
    }

    public var subtitle: String {
        switch self {
        case .warmCream: return "温和米白底色 · 无纯白眩光"
        case .sageGreen: return "柔和豆沙浅绿 · 久看不累"
        case .mistBlue: return "清爽淡雾灰蓝 · 柔和清晰"
        case .softApricot: return "低蓝光暖杏纸感 · 舒适护眼"
        }
    }
}

/// 夜间护眼配色方案（默认静谧深蓝，无纯黑 #000000）
public enum NightThemePreset: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case midnightBlue
    case mossCharcoal
    case warmEspresso
    case slateGraphite

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .midnightBlue: return "静谧深蓝"
        case .mossCharcoal: return "深苔藓绿"
        case .warmEspresso: return "暖褐暗棕"
        case .slateGraphite: return "静墨岩灰"
        }
    }

    public var subtitle: String {
        switch self {
        case .midnightBlue: return "柔和深蓝底色 · 减少纯黑光晕"
        case .mossCharcoal: return "深苔藓暖炭 · 柔绿低蓝光"
        case .warmEspresso: return "深咖啡暖棕 · 极低蓝光护眼"
        case .slateGraphite: return "中性暖深灰 · 柔和无散光"
        }
    }
}

/// App 与 CLI 共享的偏好设置域
public enum Store {
    public static let suite = "com.betterscreen.app"
    #if BETTERSCREEN_FIXTURES
    static var defaultsOverride: UserDefaults?
    static var legacyDefaultsOverride: UserDefaults?
    #endif
    public static var defaults: UserDefaults {
        #if BETTERSCREEN_FIXTURES
        if let override = defaultsOverride { return override }
        #endif
        return sharedDefaults
    }
    static var legacyDefaults: UserDefaults? {
        #if BETTERSCREEN_FIXTURES
        if let override = legacyDefaultsOverride { return override }
        if defaultsOverride != nil { return nil }
        #endif
        return UserDefaults(suiteName: "com.holmes.displayfocus")
    }
    nonisolated(unsafe) private static let sharedDefaults: UserDefaults = Bundle.main.bundleIdentifier == suite ? .standard : (UserDefaults(suiteName: suite) ?? .standard)

    public static var autoEnabled: Bool {
        get { (defaults.object(forKey: "BetterScreen.autoMode") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "BetterScreen.autoMode") }
    }

    public static var keepAwakeEnabled: Bool {
        get { (defaults.object(forKey: "BetterScreen.keepAwake") as? Bool) ?? false }
        set { defaults.set(newValue, forKey: "BetterScreen.keepAwake") }
    }

    public static var autoCheckUpdates: Bool {
        get { (defaults.object(forKey: "BetterScreen.autoCheckUpdates") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "BetterScreen.autoCheckUpdates") }
    }

    public static var remoteEnhanceEnabled: Bool {
        get { (defaults.object(forKey: "BetterScreen.remoteEnhanceEnabled.v1") as? Bool) ?? true }
        set { defaults.set(newValue, forKey: "BetterScreen.remoteEnhanceEnabled.v1") }
    }

    public static var lastUpdateCheckAt: TimeInterval? {
        get {
            guard let num = defaults.object(forKey: "BetterScreen.lastUpdateCheckAt") as? NSNumber else { return nil }
            let value = num.doubleValue
            return value.isFinite && value > 0 ? value : nil
        }
        set {
            if let value = newValue, value.isFinite, value > 0 {
                defaults.set(value, forKey: "BetterScreen.lastUpdateCheckAt")
            } else {
                defaults.removeObject(forKey: "BetterScreen.lastUpdateCheckAt")
            }
        }
    }

    private static let hotKeyKey = "BetterScreen.headlessHotKey.v1"
    private static let hotKeyDisabledKey = "BetterScreen.headlessHotKeyDisabled.v1"
    private static let hotKeyDelayKey = "BetterScreen.headlessHotKeyDelay.v1"
    private static let appearanceModeKey = "BetterScreen.appearanceMode.v1"
    private static let dayThemePresetKey = "BetterScreen.dayThemePreset.v1"
    private static let nightThemePresetKey = "BetterScreen.nightThemePreset.v1"
    private static let headlessLowBatteryKey = "BetterScreen.headlessAutoExitLowBattery.v1"
    private static let headlessLowBatteryThresholdKey = "BetterScreen.headlessLowBatteryThreshold.v1"
    private static let headlessWakeExitKey = "BetterScreen.headlessAutoExitWake.v1"
    private static let headlessLidOpenExitKey = "BetterScreen.headlessAutoExitLidOpen.v1"

    /// 护眼外观主题模式（默认跟随系统）
    public static var appearanceMode: AppAppearance {
        get {
            guard let raw = defaults.string(forKey: appearanceModeKey),
                  let mode = AppAppearance(rawValue: raw) else {
                return .system
            }
            return mode
        }
        set {
            defaults.set(newValue.rawValue, forKey: appearanceModeKey)
        }
    }

    /// 日间护眼配色方案（默认米白暖纸）
    public static var dayThemePreset: DayThemePreset {
        get {
            guard let raw = defaults.string(forKey: dayThemePresetKey),
                  let preset = DayThemePreset(rawValue: raw) else {
                return .warmCream
            }
            return preset
        }
        set {
            defaults.set(newValue.rawValue, forKey: dayThemePresetKey)
        }
    }

    /// 夜间护眼配色方案（默认静谧深蓝）
    public static var nightThemePreset: NightThemePreset {
        get {
            guard let raw = defaults.string(forKey: nightThemePresetKey),
                  let preset = NightThemePreset(rawValue: raw) else {
                return .midnightBlue
            }
            return preset
        }
        set {
            defaults.set(newValue.rawValue, forKey: nightThemePresetKey)
        }
    }

    /// 无头模式低电量自动退出并亮屏（防止未插电耗尽休眠后失联，默认开启）
    public static var headlessAutoExitOnLowBattery: Bool {
        get { (defaults.object(forKey: headlessLowBatteryKey) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: headlessLowBatteryKey) }
    }

    /// 低电量自动退出无头模式电量阈值（默认 10%，限制 5%...30%）
    public static var headlessLowBatteryThreshold: Int {
        get {
            guard let num = defaults.object(forKey: headlessLowBatteryThresholdKey) as? NSNumber else { return 10 }
            return min(30, max(5, num.intValue))
        }
        set {
            defaults.set(min(30, max(5, newValue)), forKey: headlessLowBatteryThresholdKey)
        }
    }

    /// 系统休眠/耗尽唤醒后自动退出无头模式并恢复屏幕（锁屏/断网可用，默认开启）
    public static var headlessAutoExitOnWake: Bool {
        get { (defaults.object(forKey: headlessWakeExitKey) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: headlessWakeExitKey) }
    }

    /// 合盖后再次开盖立即退出无头模式并恢复物理屏幕（离线物理急救，默认开启）
    public static var headlessAutoExitOnLidOpen: Bool {
        get { (defaults.object(forKey: headlessLidOpenExitKey) as? Bool) ?? true }
        set { defaults.set(newValue, forKey: headlessLidOpenExitKey) }
    }

    /// 全局无头模式快捷键；默认 ⌃⌥⌘H，用户显式停用后返回 nil
    public static var headlessHotKey: HotKeyShortcut? {
        get {
            if defaults.bool(forKey: hotKeyDisabledKey) { return nil }
            if let data = defaults.data(forKey: hotKeyKey),
               let sc = try? JSONDecoder().decode(HotKeyShortcut.self, from: data),
               sc.isValid {
                return sc
            }
            return .defaultHeadless
        }
        set {
            if let sc = newValue, sc.isValid, let data = try? JSONEncoder().encode(sc) {
                defaults.set(false, forKey: hotKeyDisabledKey)
                defaults.set(data, forKey: hotKeyKey)
            } else {
                defaults.set(true, forKey: hotKeyDisabledKey)
                defaults.removeObject(forKey: hotKeyKey)
            }
        }
    }

    /// 快捷键确认弹窗倒计时秒数（默认 5 秒，超时自动生效）
    public static var headlessHotKeyCountdown: Int {
        get {
            let v = defaults.integer(forKey: hotKeyDelayKey)
            return (1...30).contains(v) ? v : 5
        }
        set {
            defaults.set(min(max(newValue, 1), 30), forKey: hotKeyDelayKey)
        }
    }
}

/// 按 厂商/型号/序列号 记住每台外接屏最后选择的模式
public struct ModeSpec: Codable, Hashable, Sendable {
    public var width: Int, height: Int, hiDPI: Bool, hz: Double
    public var label: String { "\(width)×\(height)\(hiDPI ? " (HiDPI)" : "") @ \(ModeInfo.hzText(hz))" }
}

public enum ModeMemory {
    private static let key = "BetterScreen.savedModes"

    public static func displayKey(_ id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }
    private static func all() -> [String: ModeSpec] {
        guard let d = Store.defaults.data(forKey: key),
              let v = try? JSONDecoder().decode([String: ModeSpec].self, from: d) else { return [:] }
        return v
    }
    private static func write(_ v: [String: ModeSpec]) {
        if let d = try? JSONEncoder().encode(v) { Store.defaults.set(d, forKey: key) }
    }
    public static func save(display id: CGDirectDisplayID, mode m: ModeInfo) {
        var v = all(); v[displayKey(id)] = ModeSpec(width: m.width, height: m.height, hiDPI: m.isHiDPI, hz: m.refreshRate); write(v)
    }
    public static func saved(for id: CGDirectDisplayID) -> ModeSpec? { all()[displayKey(id)] }
    public static func forget(_ id: CGDirectDisplayID) { var v = all(); v[displayKey(id)] = nil; write(v) }

    /// 恢复记住的模式；返回是否实际切换。按宽/高/HiDPI/刷新率匹配，不依赖 modeID
    @discardableResult
    public static func restore(_ id: CGDirectDisplayID) throws -> ModeSpec? {
        guard let spec = saved(for: id) else { return nil }
        if let cur = DisplayManager.currentMode(id), cur.width == spec.width, cur.height == spec.height,
           cur.isHiDPI == spec.hiDPI, abs(cur.refreshRate - spec.hz) < 1.0 { return nil }
        let cands = DisplayManager.modes(id).filter { $0.width == spec.width && $0.height == spec.height && $0.isHiDPI == spec.hiDPI }
        guard let best = cands.min(by: { abs($0.refreshRate - spec.hz) < abs($1.refreshRate - spec.hz) }),
              abs(best.refreshRate - spec.hz) < 1.0 else { throw DisplayError.rateUnavailable(spec.hz, cands.map(\.refreshRate)) }
        try DisplayManager.setMode(display: id, modeID: best.id, remember: false)
        return spec
    }
}
