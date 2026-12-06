import Foundation
import CoreGraphics
import ObjectiveC
import Darwin

public struct VirtualDisplaySpec: Codable, Equatable, Sendable {
    public let logicalWidth: Int
    public let logicalHeight: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let hiDPI: Bool
    public let refreshRate: Double
    public let widthMM: Double
    public let heightMM: Double

    public init(logicalWidth: Int, logicalHeight: Int, pixelWidth: Int, pixelHeight: Int,
                hiDPI: Bool, refreshRate: Double = 60, widthMM: Double = 301.2, heightMM: Double = 195.6) {
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.hiDPI = hiDPI
        self.refreshRate = refreshRate
        self.widthMM = widthMM
        self.heightMM = heightMM
    }

    /// 14" MacBook Pro Liquid Retina XDR fallback (native 3024×1964 / logical 1512×982 HiDPI)
    public static let defaultFallback = VirtualDisplaySpec(
        logicalWidth: 1512, logicalHeight: 982,
        pixelWidth: 3024, pixelHeight: 1964,
        hiDPI: true, refreshRate: 60,
        widthMM: 301.2, heightMM: 195.6
    )

    public var label: String {
        var s = "\(logicalWidth)×\(logicalHeight)"
        if hiDPI { s += " (HiDPI \(pixelWidth)×\(pixelHeight))" }
        s += " @ " + ModeInfo.hzText(refreshRate)
        return s
    }

    public var maxPixelsWide: UInt32 {
        let needed = hiDPI ? max(pixelWidth, logicalWidth * 2) : max(pixelWidth, logicalWidth)
        return UInt32(max(needed, 3840))
    }

    public var maxPixelsHigh: UInt32 {
        let needed = hiDPI ? max(pixelHeight, logicalHeight * 2) : max(pixelHeight, logicalHeight)
        return UInt32(max(needed, 2400))
    }

    public static func fromBuiltinRecord(_ r: DisplayRecord, sizeMM: CGSize? = nil) -> VirtualDisplaySpec {
        let lw = max(r.width, 640)
        let lh = max(r.height, 480)
        let hiDPI = r.pixelWidth > r.width || r.pixelHeight > r.height
        let pw = hiDPI ? max(r.pixelWidth, lw * 2) : max(r.pixelWidth, lw)
        let ph = hiDPI ? max(r.pixelHeight, lh * 2) : max(r.pixelHeight, lh)
        let mmW: Double
        let mmH: Double
        if let s = sizeMM, s.width > 50, s.height > 50 {
            mmW = Double(s.width)
            mmH = Double(s.height)
        } else {
            mmW = (Double(lw) * 25.4 / 127.0).rounded()
            mmH = (Double(lh) * 25.4 / 127.0).rounded()
        }
        return VirtualDisplaySpec(
            logicalWidth: lw, logicalHeight: lh,
            pixelWidth: pw, pixelHeight: ph,
            hiDPI: hiDPI, refreshRate: 60,
            widthMM: mmW, heightMM: mmH
        )
    }

    /// 解析如 "1920x1080"、"2560x1440@60"、"1512×982"
    public static func parseCustom(_ text: String, hiDPI: Bool = true) -> VirtualDisplaySpec? {
        let cleaned = text.lowercased().replacingOccurrences(of: "hz", with: "")
        let parts = cleaned.split(separator: "@")
        guard let sizePart = parts.first else { return nil }
        let wh = sizePart.split(whereSeparator: { $0 == "x" || $0 == "×" })
        guard wh.count == 2, let w = Int(wh[0]), let h = Int(wh[1]),
              w >= 640, h >= 480, w <= 5120, h <= 3200 else { return nil }
        let hz = parts.count > 1 ? (Double(parts[1]) ?? 60) : 60
        let safeHz = (hz >= 24 && hz <= 120) ? hz : 60
        let pw = hiDPI ? w * 2 : w
        let ph = hiDPI ? h * 2 : h
        let mmW = (Double(w) * 25.4 / 110.0).rounded()
        let mmH = (Double(h) * 25.4 / 110.0).rounded()
        return VirtualDisplaySpec(
            logicalWidth: w, logicalHeight: h,
            pixelWidth: pw, pixelHeight: ph,
            hiDPI: hiDPI, refreshRate: safeHz,
            widthMM: mmW, heightMM: mmH
        )
    }

    /// 供 CGVirtualDisplaySettings 使用的逻辑分辨率候选列表（主分辨率排第一，全部不超过 maxPixels）
    public func candidateLogicalModes() -> [(width: Int, height: Int, hz: Double)] {
        let scale = hiDPI ? 2 : 1
        let maxW = Int(maxPixelsWide) / scale
        let maxH = Int(maxPixelsHigh) / scale
        var raw: [(Int, Int, Double)] = [(logicalWidth, logicalHeight, refreshRate)]
        let extras: [(Int, Int)] = [
            (1800, 1169), (1512, 982), (1352, 878), (1280, 800),
            (1920, 1080), (1680, 1050), (1440, 900), (1280, 720),
        ]
        for (w, h) in extras {
            if w <= maxW && h <= maxH {
                raw.append((w, h, 60))
            }
        }
        var seen = Set<String>()
        var result: [(width: Int, height: Int, hz: Double)] = []
        for item in raw {
            let key = "\(item.0)x\(item.1)@\(Int(item.2.rounded()))"
            if seen.insert(key).inserted {
                result.append((item.0, item.1, item.2))
            }
        }
        return result
    }
}

public enum VirtualDisplayError: Error, CustomStringConvertible {
    case apiUnavailable
    case creationFailed(String)
    case notOnline(UInt32)
    public var description: String {
        switch self {
        case .apiUnavailable: return "当前系统不支持 CoreGraphics CGVirtualDisplay 私有接口"
        case .creationFailed(let msg): return "创建虚拟显示器失败：\(msg)"
        case .notOnline(let id): return "虚拟显示器（ID \(id)）未在规定时间内上线"
        }
    }
}

/// 基于 macOS CoreGraphics 私有 CGVirtualDisplay API 的纯软件虚拟屏。
/// 虚拟屏仅在本对象存活期间存在于 WindowServer 中；进程退出或重启自动消失。
public final class VirtualDisplay {
    public static let vendorID: UInt32 = 0xB501
    public static let productID: UInt32 = 0x0001
    public static let serialNumber: UInt32 = 0x42530001
    public static let displayName = "BetterScreen Virtual Display"
    private static let legacyVendorID: UInt32 = 0xDF01
    public static let snugVendorID: UInt32 = 0x534E
    public static let snugPortraitProductID: UInt32 = 0x00F0
    public static let snugLandscapeProductID: UInt32 = 0x00F1

    public static func isSnugVirtual(vendor: UInt32?, model: UInt32?) -> Bool {
        vendor == snugVendorID && (model == snugPortraitProductID || model == snugLandscapeProductID)
    }

    public static func isManaged(vendor: UInt32?, model: UInt32?) -> Bool {
        ((vendor == vendorID || vendor == legacyVendorID) && model == productID) ||
        isSnugVirtual(vendor: vendor, model: model)
    }

    public static var isAvailable: Bool {
        NSClassFromString("CGVirtualDisplay") != nil &&
        NSClassFromString("CGVirtualDisplayDescriptor") != nil &&
        NSClassFromString("CGVirtualDisplaySettings") != nil &&
        NSClassFromString("CGVirtualDisplayMode") != nil
    }

    public let displayID: CGDirectDisplayID
    public let spec: VirtualDisplaySpec
    private let rawDisplay: AnyObject
    private let queue: DispatchQueue

    // Typed objc_msgSend trampolines for ARM64/x86_64 ABI safety (never pass primitives via NSObject.perform).
    private static let msgSendPtr: UnsafeMutableRawPointer? = {
        guard let h = dlopen("/usr/lib/libobjc.A.dylib", RTLD_NOW) else { return nil }
        return dlsym(h, "objc_msgSend")
    }()

    private typealias AllocFn = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
    private typealias InitFn = @convention(c) (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
    private typealias InitWithObjFn = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> UnsafeMutableRawPointer?
    private typealias InitModeFn = @convention(c) (UnsafeMutableRawPointer, Selector, UInt32, UInt32, Double) -> UnsafeMutableRawPointer?
    private typealias SetObjFn = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private typealias SetUInt32Fn = @convention(c) (AnyObject, Selector, UInt32) -> Void
    private typealias SetSizeFn = @convention(c) (AnyObject, Selector, CGSize) -> Void
    private typealias SetPointFn = @convention(c) (AnyObject, Selector, CGPoint) -> Void
    private typealias ApplySettingsFn = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
    private typealias GetUInt32Fn = @convention(c) (AnyObject, Selector) -> UInt32

    private static func allocInit(_ cls: AnyClass) -> AnyObject? {
        guard let base = msgSendPtr else { return nil }
        let allocFn = unsafeBitCast(base, to: AllocFn.self)
        let initFn = unsafeBitCast(base, to: InitFn.self)
        guard let raw = allocFn(cls, NSSelectorFromString("alloc")),
              let initialized = initFn(raw, NSSelectorFromString("init")) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(initialized).takeRetainedValue()
    }

    private static func makeMode(cls: AnyClass, width: UInt32, height: UInt32, hz: Double) -> AnyObject? {
        guard let base = msgSendPtr else { return nil }
        let allocFn = unsafeBitCast(base, to: AllocFn.self)
        let initFn = unsafeBitCast(base, to: InitModeFn.self)
        guard let raw = allocFn(cls, NSSelectorFromString("alloc")),
              let initialized = initFn(raw, NSSelectorFromString("initWithWidth:height:refreshRate:"), width, height, hz) else {
            return nil
        }
        return Unmanaged<AnyObject>.fromOpaque(initialized).takeRetainedValue()
    }

    private static func makeSettings(settingsCls: AnyClass, modeCls: AnyClass, hiDPI: Bool,
                                     modes: [(width: Int, height: Int, hz: Double)]) -> AnyObject? {
        guard let base = msgSendPtr, let settings = allocInit(settingsCls) else { return nil }
        let setUInt32 = unsafeBitCast(base, to: SetUInt32Fn.self)
        let setObj = unsafeBitCast(base, to: SetObjFn.self)
        setUInt32(settings, NSSelectorFromString("setHiDPI:"), hiDPI ? 1 : 0)
        let modeObjs: [AnyObject] = modes.compactMap { m in
            makeMode(cls: modeCls, width: UInt32(m.width), height: UInt32(m.height), hz: m.hz)
        }
        guard !modeObjs.isEmpty else { return nil }
        setObj(settings, NSSelectorFromString("setModes:"), modeObjs as NSArray)
        return settings
    }

    public init(spec: VirtualDisplaySpec) throws {
        guard Self.isAvailable, let base = Self.msgSendPtr,
              let descCls = NSClassFromString("CGVirtualDisplayDescriptor"),
              let settingsCls = NSClassFromString("CGVirtualDisplaySettings"),
              let modeCls = NSClassFromString("CGVirtualDisplayMode"),
              let displayCls = NSClassFromString("CGVirtualDisplay") else {
            throw VirtualDisplayError.apiUnavailable
        }

        guard let descriptor = Self.allocInit(descCls) else {
            throw VirtualDisplayError.creationFailed("无法初始化 CGVirtualDisplayDescriptor")
        }

        let q = DispatchQueue(label: "com.betterscreen.app.virtualdisplay")
        let setObj = unsafeBitCast(base, to: SetObjFn.self)
        let setUInt32 = unsafeBitCast(base, to: SetUInt32Fn.self)
        let setSize = unsafeBitCast(base, to: SetSizeFn.self)
        let setPoint = unsafeBitCast(base, to: SetPointFn.self)
        let allocFn = unsafeBitCast(base, to: AllocFn.self)
        let initWithDesc = unsafeBitCast(base, to: InitWithObjFn.self)
        let applySettings = unsafeBitCast(base, to: ApplySettingsFn.self)
        let getUInt32 = unsafeBitCast(base, to: GetUInt32Fn.self)

        setObj(descriptor, NSSelectorFromString("setName:"), Self.displayName as NSString)
        setUInt32(descriptor, NSSelectorFromString("setVendorID:"), Self.vendorID)
        setUInt32(descriptor, NSSelectorFromString("setProductID:"), Self.productID)
        setUInt32(descriptor, NSSelectorFromString("setSerialNum:"), Self.serialNumber)
        setUInt32(descriptor, NSSelectorFromString("setMaxPixelsWide:"), spec.maxPixelsWide)
        setUInt32(descriptor, NSSelectorFromString("setMaxPixelsHigh:"), spec.maxPixelsHigh)
        setSize(descriptor, NSSelectorFromString("setSizeInMillimeters:"), CGSize(width: spec.widthMM, height: spec.heightMM))
        // Display P3 primaries matching Apple Liquid Retina XDR
        setPoint(descriptor, NSSelectorFromString("setRedPrimary:"), CGPoint(x: 0.680, y: 0.320))
        setPoint(descriptor, NSSelectorFromString("setGreenPrimary:"), CGPoint(x: 0.265, y: 0.690))
        setPoint(descriptor, NSSelectorFromString("setBluePrimary:"), CGPoint(x: 0.150, y: 0.060))
        setPoint(descriptor, NSSelectorFromString("setWhitePoint:"), CGPoint(x: 0.3127, y: 0.3290))
        setObj(descriptor, NSSelectorFromString("setQueue:"), q)

        guard let rawAlloc = allocFn(displayCls, NSSelectorFromString("alloc")),
              let rawInit = initWithDesc(rawAlloc, NSSelectorFromString("initWithDescriptor:"), descriptor) else {
            throw VirtualDisplayError.creationFailed("CGVirtualDisplay initWithDescriptor 返回 nil")
        }
        let displayObj = Unmanaged<AnyObject>.fromOpaque(rawInit).takeRetainedValue()
        let id = getUInt32(displayObj, NSSelectorFromString("displayID"))
        guard id != 0, id != UInt32.max else {
            throw VirtualDisplayError.creationFailed("无效的虚拟显示器 ID (\(id))")
        }

        let logicalModes = spec.candidateLogicalModes()
        guard let initialSettings = Self.makeSettings(settingsCls: settingsCls, modeCls: modeCls,
                                                      hiDPI: spec.hiDPI, modes: logicalModes),
              applySettings(displayObj, NSSelectorFromString("applySettings:"), initialSettings) else {
            throw VirtualDisplayError.creationFailed("applySettings 返回 false")
        }

        // Wait for WindowServer to bring the virtual display online & active
        var online = false
        for _ in 0..<40 {
            if CGDisplayIsOnline(id) != 0 && CGDisplayIsActive(id) != 0 {
                online = true
                break
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard online else {
            throw VirtualDisplayError.notOnline(id)
        }

        // Self-verify HiDPI backing resolution: some macOS versions interpret CGVirtualDisplayMode
        // as logical points while others expect backing pixels. Check actual modes and adapt if needed.
        if !Self.hasTargetMode(id: id, spec: spec) && spec.hiDPI {
            let pixelModes = logicalModes.map { (width: $0.width * 2, height: $0.height * 2, hz: $0.hz) }
            if let fallbackSettings = Self.makeSettings(settingsCls: settingsCls, modeCls: modeCls,
                                                        hiDPI: true, modes: pixelModes) {
                _ = applySettings(displayObj, NSSelectorFromString("applySettings:"), fallbackSettings)
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
        Self.selectTargetModeIfNeeded(id: id, spec: spec)

        self.displayID = id
        self.spec = spec
        self.rawDisplay = displayObj
        self.queue = q
    }

    private static func matchingMode(id: CGDirectDisplayID, spec: VirtualDisplaySpec) -> CGDisplayMode? {
        let all = DisplayManager.rawModes(id)
        // Prefer exact logical + pixel match
        if let exact = all.first(where: {
            $0.width == spec.logicalWidth && $0.height == spec.logicalHeight &&
            (spec.hiDPI ? ($0.pixelWidth > $0.width) : ($0.pixelWidth == $0.width))
        }) {
            return exact
        }
        // Secondary: exact logical width/height
        return all.first(where: { $0.width == spec.logicalWidth && $0.height == spec.logicalHeight })
    }

    private static func hasTargetMode(id: CGDirectDisplayID, spec: VirtualDisplaySpec) -> Bool {
        let all = DisplayManager.rawModes(id)
        return all.contains {
            $0.width == spec.logicalWidth && $0.height == spec.logicalHeight &&
            (!spec.hiDPI || $0.pixelWidth > $0.width)
        }
    }

    private static func selectTargetModeIfNeeded(id: CGDirectDisplayID, spec: VirtualDisplaySpec) {
        if let cur = CGDisplayCopyDisplayMode(id),
           cur.width == spec.logicalWidth, cur.height == spec.logicalHeight,
           (!spec.hiDPI || cur.pixelWidth > cur.width) {
            return
        }
        guard let target = matchingMode(id: id, spec: spec) else { return }
        try? DisplayManager.configure("设置虚拟屏原生分辨率", permanent: false) { cfg in
            CGConfigureDisplayWithDisplayMode(cfg, id, target, nil)
        }
    }
}
