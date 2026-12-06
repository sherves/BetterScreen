import SwiftUI
import AppKit
import DisplayCore

// MARK: - 护眼明暗色板（无纯白 #FFFFFF / 无纯黑 #000000，WCAG AAA/AA+ 低视力友好）

/// 不可变护眼主题色板：显式注入 SwiftUI Environment，彻底绕过 MenuBarExtra(.window) 中
/// `.preferredColorScheme` 不触发动态 NSColor provider 的 macOS 已知缺陷。
struct ThemePalette: Equatable, Sendable {
    let isDark: Bool

    // 界面层级与边框
    let windowBg: Color
    let cardFill: Color
    let cardStroke: Color
    let strongStroke: Color
    let divider: Color
    let subtleFill: Color
    let subtleHover: Color

    // 品牌与语义强调
    let accent: Color
    let accentHover: Color
    let accentText: Color
    let accentSoft: Color
    let accentBorder: Color
    let sage: Color
    let sand: Color
    let warning: Color
    let warningSoft: Color
    let warningBorder: Color

    // 文字层次
    let ink: Color
    let mutedInk: Color

    // 主屏预览 Hero 卡片（护眼适配）
    let heroTop: Color
    let heroBottom: Color
    let heroGlow: Color
    let heroInk: Color
    let heroMuted: Color
    let heroStroke: Color

    /// 对应当前色板的 AppKit NSAppearance
    var nsAppearance: NSAppearance? {
        NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    private static func srgb(_ hex: UInt32, alpha: Double = 1.0) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    /// 日间护眼默认主题（米白暖纸）
    static let day = day(for: .warmCream)

    /// 夜间护眼默认主题（静谧深蓝，精确匹配用户深蓝参考色 #3C3F4E）
    static let night = night(for: .midnightBlue)

    static func day(for preset: DayThemePreset) -> ThemePalette {
        switch preset {
        case .warmCream:
            return ThemePalette(
                isDark: false,
                windowBg:      srgb(0xEFEAE0), // #EFEAE0
                cardFill:      srgb(0xF7F4EC), // #F7F4EC
                cardStroke:    srgb(0xC4BBA9), // #C4BBA9
                strongStroke:  srgb(0x9A8F7C), // #9A8F7C
                divider:       srgb(0xD5CDBE), // #D5CDBE
                subtleFill:    srgb(0xE4DDD0), // #E4DDD0
                subtleHover:   srgb(0xD8CFBF), // #D8CFBF
                accent:        srgb(0xA64424), // #A64424
                accentHover:   srgb(0x8B361B), // #8B361B
                accentText:    srgb(0xFAF8F4), // #FAF8F4
                accentSoft:    srgb(0xA64424, alpha: 0.13),
                accentBorder:  srgb(0xA64424, alpha: 0.36),
                sage:          srgb(0x266141), // #266141
                sand:          srgb(0x855416), // #855416
                warning:       srgb(0x9A4810), // #9A4810
                warningSoft:   srgb(0x9A4810, alpha: 0.12),
                warningBorder: srgb(0x9A4810, alpha: 0.36),
                ink:           srgb(0x1E1B18), // #1E1B18 (14.30:1 on windowBg, 15.59:1 on cardFill)
                mutedInk:      srgb(0x504940), // #504940 (7.40:1 on windowBg, 8.07:1 on cardFill)
                heroTop:       srgb(0x2C2723), // #2C2723
                heroBottom:    srgb(0x1E1B18), // #1E1B18
                heroGlow:      srgb(0xE59672), // #E59672
                heroInk:       srgb(0xF5F1E9), // #F5F1E9
                heroMuted:     srgb(0xCFC7BC), // #CFC7BC
                heroStroke:    srgb(0x463E38)  // #463E38
            )
        case .sageGreen:
            return ThemePalette(
                isDark: false,
                windowBg:      srgb(0xE9EFE6), // #E9EFE6
                cardFill:      srgb(0xF3F6F0), // #F3F6F0
                cardStroke:    srgb(0xB5C5B0), // #B5C5B0
                strongStroke:  srgb(0x869C80), // #869C80
                divider:       srgb(0xC6D3C1), // #C6D3C1
                subtleFill:    srgb(0xDCE5D7), // #DCE5D7
                subtleHover:   srgb(0xCEDBC7), // #CEDBC7
                accent:        srgb(0x9E3E1F), // #9E3E1F
                accentHover:   srgb(0x863218), // #863218
                accentText:    srgb(0xF5F7F2), // #F5F7F2
                accentSoft:    srgb(0x9E3E1F, alpha: 0.13),
                accentBorder:  srgb(0x9E3E1F, alpha: 0.36),
                sage:          srgb(0x225F3F), // #225F3F
                sand:          srgb(0x7E5015), // #7E5015
                warning:       srgb(0x94450E), // #94450E
                warningSoft:   srgb(0x94450E, alpha: 0.12),
                warningBorder: srgb(0x94450E, alpha: 0.36),
                ink:           srgb(0x18221B), // #18221B (13.99:1 on windowBg, 15.00:1 on cardFill)
                mutedInk:      srgb(0x3F4F44), // #3F4F44 (7.44:1 on windowBg, 7.98:1 on cardFill)
                heroTop:       srgb(0x25342B), // #25342B
                heroBottom:    srgb(0x1B2620), // #1B2620
                heroGlow:      srgb(0xE59672), // #E59672
                heroInk:       srgb(0xF1F4EC), // #F1F4EC
                heroMuted:     srgb(0xC5D3C8), // #C5D3C8
                heroStroke:    srgb(0x3B5043)  // #3B5043
            )
        case .mistBlue:
            return ThemePalette(
                isDark: false,
                windowBg:      srgb(0xE7EDF4), // #E7EDF4
                cardFill:      srgb(0xF2F6FA), // #F2F6FA
                cardStroke:    srgb(0xAEBFD2), // #AEBFD2
                strongStroke:  srgb(0x7D95B0), // #7D95B0
                divider:       srgb(0xC4D2E1), // #C4D2E1
                subtleFill:    srgb(0xD8E2EE), // #D8E2EE
                subtleHover:   srgb(0xC8D6E6), // #C8D6E6
                accent:        srgb(0x255799), // #255799
                accentHover:   srgb(0x1C457C), // #1C457C
                accentText:    srgb(0xF4F7FB), // #F4F7FB
                accentSoft:    srgb(0x255799, alpha: 0.13),
                accentBorder:  srgb(0x255799, alpha: 0.36),
                sage:          srgb(0x1F6247), // #1F6247
                sand:          srgb(0x825317), // #825317
                warning:       srgb(0x96480E), // #96480E
                warningSoft:   srgb(0x96480E, alpha: 0.12),
                warningBorder: srgb(0x96480E, alpha: 0.36),
                ink:           srgb(0x17202A), // #17202A (13.96:1 on windowBg, 15.15:1 on cardFill)
                mutedInk:      srgb(0x415164), // #415164 (7.48:1 on cardFill)
                heroTop:       srgb(0x222D3D), // #222D3D
                heroBottom:    srgb(0x18202C), // #18202C
                heroGlow:      srgb(0x8CB8FF), // #8CB8FF
                heroInk:       srgb(0xEFF4FA), // #EFF4FA
                heroMuted:     srgb(0xBFCBE0), // #BFCBE0
                heroStroke:    srgb(0x384961)  // #384961
            )
        case .softApricot:
            return ThemePalette(
                isDark: false,
                windowBg:      srgb(0xF2E9DB), // #F2E9DB
                cardFill:      srgb(0xFAF3E8), // #FAF3E8
                cardStroke:    srgb(0xCAB89D), // #CAB89D
                strongStroke:  srgb(0x9F8A6E), // #9F8A6E
                divider:       srgb(0xDACBB4), // #DACBB4
                subtleFill:    srgb(0xE8DAC4), // #E8DAC4
                subtleHover:   srgb(0xDDCBB0), // #DDCBB0
                accent:        srgb(0x9C451C), // #9C451C
                accentHover:   srgb(0x823815), // #823815
                accentText:    srgb(0xFCF7F0), // #FCF7F0
                accentSoft:    srgb(0x9C451C, alpha: 0.13),
                accentBorder:  srgb(0x9C451C, alpha: 0.36),
                sage:          srgb(0x29623D), // #29623D
                sand:          srgb(0x825112), // #825112
                warning:       srgb(0x99460A), // #99460A
                warningSoft:   srgb(0x99460A, alpha: 0.12),
                warningBorder: srgb(0x99460A, alpha: 0.36),
                ink:           srgb(0x231C15), // #231C15 (13.98:1 on windowBg, 15.26:1 on cardFill)
                mutedInk:      srgb(0x56493B), // #56493B (7.90:1 on cardFill)
                heroTop:       srgb(0x31271E), // #31271E
                heroBottom:    srgb(0x231B15), // #231B15
                heroGlow:      srgb(0xE8A16B), // #E8A16B
                heroInk:       srgb(0xF8F2E8), // #F8F2E8
                heroMuted:     srgb(0xD4C6B4), // #D4C6B4
                heroStroke:    srgb(0x4C3D30)  // #4C3D30
            )
        }
    }

    static func night(for preset: NightThemePreset) -> ThemePalette {
        switch preset {
        case .midnightBlue:
            return ThemePalette(
                isDark: true,
                windowBg:      srgb(0x323544), // #323544
                cardFill:      srgb(0x3C3F4E), // #3C3F4E (user deep-blue swatch)
                cardStroke:    srgb(0x5E647B), // #5E647B
                strongStroke:  srgb(0x7D84A0), // #7D84A0
                divider:       srgb(0x4D5165), // #4D5165
                subtleFill:    srgb(0x4A4E61), // #4A4E61
                subtleHover:   srgb(0x565B71), // #565B71
                accent:        srgb(0xA3C9FF), // #A3C9FF
                accentHover:   srgb(0xB8D6FF), // #B8D6FF
                accentText:    srgb(0x161924), // #161924 (10.31:1 on accent)
                accentSoft:    srgb(0xA3C9FF, alpha: 0.16),
                accentBorder:  srgb(0xA3C9FF, alpha: 0.44),
                sage:          srgb(0x96E0B7), // #96E0B7
                sand:          srgb(0xF0CB8E), // #F0CB8E
                warning:       srgb(0xF7C07D), // #F7C07D
                warningSoft:   srgb(0xF7C07D, alpha: 0.15),
                warningBorder: srgb(0xF7C07D, alpha: 0.42),
                ink:           srgb(0xF3F5FB), // #F3F5FB (11.15:1 on windowBg, 9.57:1 on cardFill)
                mutedInk:      srgb(0xC7CDE0), // #C7CDE0 (7.66:1 on windowBg, 6.58:1 on cardFill)
                heroTop:       srgb(0x272A38), // #272A38
                heroBottom:    srgb(0x1F222E), // #1F222E
                heroGlow:      srgb(0xA3C9FF), // #A3C9FF
                heroInk:       srgb(0xF3F5FB), // #F3F5FB
                heroMuted:     srgb(0xC0C7DC), // #C0C7DC
                heroStroke:    srgb(0x4B5066)  // #4B5066
            )
        case .mossCharcoal:
            return ThemePalette(
                isDark: true,
                windowBg:      srgb(0x1C221E), // #1C221E
                cardFill:      srgb(0x252D28), // #252D28
                cardStroke:    srgb(0x47564C), // #47564C
                strongStroke:  srgb(0x65786C), // #65786C
                divider:       srgb(0x3A463E), // #3A463E
                subtleFill:    srgb(0x313C35), // #313C35
                subtleHover:   srgb(0x3D4B42), // #3D4B42
                accent:        srgb(0xE59571), // #E59571
                accentHover:   srgb(0xEEA888), // #EEA888
                accentText:    srgb(0x171D19), // #171D19 (7.23:1 on accent)
                accentSoft:    srgb(0xE59571, alpha: 0.18),
                accentBorder:  srgb(0xE59571, alpha: 0.46),
                sage:          srgb(0x80C79C), // #80C79C
                sand:          srgb(0xE0B576), // #E0B576
                warning:       srgb(0xECA95E), // #ECA95E
                warningSoft:   srgb(0xECA95E, alpha: 0.16),
                warningBorder: srgb(0xECA95E, alpha: 0.44),
                ink:           srgb(0xEAECE5), // #EAECE5 (13.59:1 on windowBg, 11.87:1 on cardFill)
                mutedInk:      srgb(0xB3C0B7), // #B3C0B7 (8.59:1 on windowBg, 7.50:1 on cardFill)
                heroTop:       srgb(0x2C3831), // #2C3831
                heroBottom:    srgb(0x212A24), // #212A24
                heroGlow:      srgb(0xE59571), // #E59571
                heroInk:       srgb(0xEDF0E8), // #EDF0E8
                heroMuted:     srgb(0xBDCBC1), // #BDCBC1
                heroStroke:    srgb(0x46584D)  // #46584D
            )
        case .warmEspresso:
            return ThemePalette(
                isDark: true,
                windowBg:      srgb(0x221E1B), // #221E1B
                cardFill:      srgb(0x2D2723), // #2D2723
                cardStroke:    srgb(0x594E46), // #594E46
                strongStroke:  srgb(0x7A6B60), // #7A6B60
                divider:       srgb(0x443B34), // #443B34
                subtleFill:    srgb(0x3B342E), // #3B342E
                subtleHover:   srgb(0x483F38), // #483F38
                accent:        srgb(0xE69A72), // #E69A72
                accentHover:   srgb(0xF0AD89), // #F0AD89
                accentText:    srgb(0x1E1814), // #1E1814 (7.72:1 on accent)
                accentSoft:    srgb(0xE69A72, alpha: 0.17),
                accentBorder:  srgb(0xE69A72, alpha: 0.45),
                sage:          srgb(0x88C99D), // #88C99D
                sand:          srgb(0xE5B976), // #E5B976
                warning:       srgb(0xF0AC5C), // #F0AC5C
                warningSoft:   srgb(0xF0AC5C, alpha: 0.15),
                warningBorder: srgb(0xF0AC5C, alpha: 0.42),
                ink:           srgb(0xF1ECE4), // #F1ECE4 (14.07:1 on windowBg, 12.52:1 on cardFill)
                mutedInk:      srgb(0xC4B8AA), // #C4B8AA (7.56:1 on cardFill)
                heroTop:       srgb(0x362E28), // #362E28
                heroBottom:    srgb(0x27211D), // #27211D
                heroGlow:      srgb(0xE69A72), // #E69A72
                heroInk:       srgb(0xF3EFE8), // #F3EFE8
                heroMuted:     srgb(0xCFC3B5), // #CFC3B5
                heroStroke:    srgb(0x544940)  // #544940
            )
        case .slateGraphite:
            return ThemePalette(
                isDark: true,
                windowBg:      srgb(0x222427), // #222427
                cardFill:      srgb(0x2C2F33), // #2C2F33
                cardStroke:    srgb(0x555B63), // #555B63
                strongStroke:  srgb(0x737B86), // #737B86
                divider:       srgb(0x43484F), // #43484F
                subtleFill:    srgb(0x393D42), // #393D42
                subtleHover:   srgb(0x464B52), // #464B52
                accent:        srgb(0xE59876), // #E59876
                accentHover:   srgb(0xEFAC8E), // #EFAC8E
                accentText:    srgb(0x1A1C1F), // #1A1C1F (7.39:1 on accent)
                accentSoft:    srgb(0xE59876, alpha: 0.17),
                accentBorder:  srgb(0xE59876, alpha: 0.45),
                sage:          srgb(0x83CCA0), // #83CCA0
                sand:          srgb(0xE4B976), // #E4B976
                warning:       srgb(0xF0AD60), // #F0AD60
                warningSoft:   srgb(0xF0AD60, alpha: 0.15),
                warningBorder: srgb(0xF0AD60, alpha: 0.42),
                ink:           srgb(0xEFF1F4), // #EFF1F4 (13.75:1 on windowBg, 11.89:1 on cardFill)
                mutedInk:      srgb(0xBDC3CC), // #BDC3CC (7.58:1 on cardFill)
                heroTop:       srgb(0x33373D), // #33373D
                heroBottom:    srgb(0x25282D), // #25282D
                heroGlow:      srgb(0xE59876), // #E59876
                heroInk:       srgb(0xF2F4F7), // #F2F4F7
                heroMuted:     srgb(0xC3C9D2), // #C3C9D2
                heroStroke:    srgb(0x4D535C)  // #4D535C
            )
        }
    }

    static func resolved(for colorScheme: ColorScheme) -> ThemePalette {
        colorScheme == .dark ? .night : .day
    }

    static func resolved(
        appearance: AppAppearance,
        dayPreset: DayThemePreset = .warmCream,
        nightPreset: NightThemePreset = .midnightBlue,
        systemColorScheme: ColorScheme
    ) -> ThemePalette {
        switch appearance {
        case .system: return systemColorScheme == .dark ? night(for: nightPreset) : day(for: dayPreset)
        case .light: return day(for: dayPreset)
        case .dark: return night(for: nightPreset)
        }
    }
}

private struct ThemePaletteKey: EnvironmentKey {
    static let defaultValue: ThemePalette = .day
}

extension EnvironmentValues {
    var theme: ThemePalette {
        get { self[ThemePaletteKey.self] }
        set { self[ThemePaletteKey.self] = newValue }
    }
}

extension AppAppearance {
    /// SwiftUI `.preferredColorScheme` 值（`.system` 返回 nil 以跟随系统）
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// AppKit `NSAppearance`（用于同步 MenuBarExtra 宿主窗口与独立 NSPanel 的原生控件明暗）
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    func resolvedPalette(
        dayPreset: DayThemePreset = .warmCream,
        nightPreset: NightThemePreset = .midnightBlue,
        systemColorScheme: ColorScheme
    ) -> ThemePalette {
        ThemePalette.resolved(
            appearance: self,
            dayPreset: dayPreset,
            nightPreset: nightPreset,
            systemColorScheme: systemColorScheme
        )
    }
}

/// 静态动态 NSColor 主题与统一尺寸规范（与默认主题 `warmCream` / `midnightBlue` 保持同步）
enum Theme {
    private static func adaptive(light: UInt32, dark: UInt32, alpha: CGFloat = 1.0) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: alpha
            )
        })
    }

    // 统一几何与排版尺寸
    static let popoverWidth: CGFloat = 448
    static let scrollMaxHeight: CGFloat = 500
    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 11
    static let borderWidth: CGFloat = 1.25

    // 界面层级
    static let windowBg     = adaptive(light: 0xEFEAE0, dark: 0x323544)
    static let cardFill     = adaptive(light: 0xF7F4EC, dark: 0x3C3F4E)
    static let cardStroke   = adaptive(light: 0xC4BBA9, dark: 0x5E647B)
    static let strongStroke = adaptive(light: 0x9A8F7C, dark: 0x7D84A0)
    static let divider      = adaptive(light: 0xD5CDBE, dark: 0x4D5165)
    static let subtleFill   = adaptive(light: 0xE4DDD0, dark: 0x4A4E61)
    static let subtleHover  = adaptive(light: 0xD8CFBF, dark: 0x565B71)

    // 品牌与语义强调
    static let accent       = adaptive(light: 0xA64424, dark: 0xA3C9FF)
    static let accentHover  = adaptive(light: 0x8B361B, dark: 0xB8D6FF)
    static let accentText   = adaptive(light: 0xFAF8F4, dark: 0x161924)
    static let sand         = adaptive(light: 0x855416, dark: 0xF0CB8E)
    static let sage         = adaptive(light: 0x266141, dark: 0x96E0B7)
    static let warning      = adaptive(light: 0x9A4810, dark: 0xF7C07D)

    // 文字层次
    static let ink          = adaptive(light: 0x1E1B18, dark: 0xF3F5FB)
    static let mutedInk     = adaptive(light: 0x504940, dark: 0xC7CDE0)

    // 主屏预览 Hero 卡片
    static let heroTop      = adaptive(light: 0x2C2723, dark: 0x272A38)
    static let heroBottom   = adaptive(light: 0x1E1B18, dark: 0x1F222E)
    static let heroGlow     = adaptive(light: 0xE59672, dark: 0xA3C9FF)
    static let heroInk      = adaptive(light: 0xF5F1E9, dark: 0xF3F5FB)
    static let heroMuted    = adaptive(light: 0xCFC7BC, dark: 0xC0C7DC)
    static let heroStroke   = adaptive(light: 0x463E38, dark: 0x4B5066)
}

// MARK: - 布局与对齐基础组件

/// 圆角卡片，可带标题 / 副标题 / 右侧说明
struct Card<Content: View>: View {
    @Environment(\.theme) private var theme
    var title: String?
    var subtitle: String?
    var icon: String?
    var trailing: String?
    let content: Content

    init(_ title: String? = nil, subtitle: String? = nil, icon: String? = nil, trailing: String? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title; self.subtitle = subtitle; self.icon = icon; self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(alignment: .center, spacing: 9) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(theme.mutedInk)
                            .frame(width: 20, height: 20)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(theme.ink)
                        if let subtitle {
                            Text(subtitle)
                                .font(.system(size: 12.5))
                                .foregroundColor(theme.mutedInk)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    if let trailing {
                        Text(trailing)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(theme.mutedInk)
                            .lineLimit(1)
                    }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(theme.cardStroke, lineWidth: Theme.borderWidth)
        )
    }
}

/// 统一高度与清晰边界的圆角选择按钮。vertical = 图标在上、文字在下（场景按钮）
struct PillButton: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let title: String
    var icon: String? = nil
    var selected = false
    var vertical = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        let radius: CGFloat = vertical ? 12 : Theme.controlRadius
        let fillColor: Color = {
            if !enabled {
                return theme.windowBg
            }
            if selected {
                return isHovered ? theme.accentHover : theme.accent
            }
            return isHovered ? theme.subtleHover : theme.subtleFill
        }()
        let strokeColor: Color = {
            if !enabled {
                return theme.cardStroke
            }
            if selected {
                return theme.accent
            }
            return isHovered ? theme.strongStroke : theme.cardStroke
        }()
        let foregroundColor: Color = {
            if !enabled {
                return theme.mutedInk.opacity(0.85)
            }
            return selected ? theme.accentText : theme.ink
        }()

        Button(action: action) {
            Group {
                if vertical {
                    VStack(spacing: 6) {
                        if let icon {
                            Image(systemName: icon)
                                .font(.system(size: 16, weight: selected ? .bold : .semibold))
                        }
                        Text(title)
                            .font(.system(size: 13, weight: selected ? .bold : .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.92)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                } else {
                    HStack(spacing: 6) {
                        if let icon {
                            Image(systemName: icon)
                                .font(.system(size: 13, weight: selected ? .bold : .semibold))
                        }
                        Text(title)
                            .font(.system(size: 13, weight: selected ? .bold : .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.92)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .padding(.horizontal, 10)
                }
            }
            .foregroundColor(foregroundColor)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: Theme.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(selected && enabled ? [.isSelected] : [])
    }
}

/// 严格等宽网格排列的胶囊按钮
struct PillGrid<Item: Hashable, Cell: View>: View {
    let items: [Item]
    var columns = 4
    var spacing: CGFloat = 8
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: max(1, columns)),
            spacing: spacing
        ) {
            ForEach(items, id: \.self) { cell($0) }
        }
    }
}

/// 严格 50% / 50% 等宽对齐的双按钮行（同步计算高度，适配 Popover 与 NSPanel）
struct ActionPair<Leading: View, Trailing: View>: View {
    var spacing: CGFloat = 10
    let leading: Leading
    let trailing: Trailing

    init(
        spacing: CGFloat = 10,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.spacing = spacing
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: spacing) {
            leading.frame(minWidth: 0, maxWidth: .infinity)
            trailing.frame(minWidth: 0, maxWidth: .infinity)
        }
    }
}

/// 严格等宽的多列按钮行（适合 1~4 个同级按钮水平对齐）
struct AlignedButtonRow<Content: View>: View {
    var columns: Int
    var spacing: CGFloat = 10
    let content: Content

    init(columns: Int = 2, spacing: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.columns = max(1, columns)
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns),
            spacing: spacing
        ) {
            content
        }
    }
}

/// 与 RoundIconButton 像素级一致的圆形图标外观，可供 Menu 等原生控件复用
struct RoundIconLabel: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false
    let systemName: String
    var size: CGFloat = 32
    var highlighted = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: max(12, size * 0.44), weight: .semibold))
            .foregroundColor(highlighted ? theme.accentText : theme.ink)
            .frame(width: size, height: size)
            .background(
                Circle().fill(
                    highlighted
                        ? (isHovered ? theme.accentHover : theme.accent)
                        : (isHovered ? theme.subtleHover : theme.subtleFill)
                )
            )
            .overlay(
                Circle().strokeBorder(
                    highlighted ? theme.accent : (isHovered ? theme.strongStroke : theme.cardStroke),
                    lineWidth: Theme.borderWidth
                )
            )
            .contentShape(Circle())
            .onHover { isHovered = $0 }
    }
}

/// 圆形图标按钮（默认 32pt，带清晰描边与悬停反馈）
struct RoundIconButton: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let systemName: String
    var size: CGFloat = 32
    var help: String = ""
    var highlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: max(12, size * 0.44), weight: .semibold))
                .foregroundColor(highlighted ? theme.accentText : theme.ink)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(
                        highlighted
                            ? (isHovered ? theme.accentHover : theme.accent)
                            : (isHovered ? theme.subtleHover : theme.subtleFill)
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        highlighted ? theme.accent : (isHovered ? theme.strongStroke : theme.cardStroke),
                        lineWidth: Theme.borderWidth
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(help.isEmpty ? systemName : help)
        .help(help)
    }
}

/// 卡片内的滑杆：对齐标题 + 说明 + 右侧大数值 + 30pt −/+/滑杆
struct ValueSlider: View {
    @Environment(\.theme) private var theme

    let title: String
    var caption: String? = nil
    var icon: String? = nil
    let valueText: String
    let value: Int
    var range: ClosedRange<Int> = 0...100
    var stepButton = 5
    var leftLabel: String? = nil
    var rightLabel: String? = nil
    let onChange: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 9) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(theme.mutedInk)
                        .frame(width: 20, height: 20)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(theme.ink)
                    if let caption {
                        Text(caption)
                            .font(.system(size: 12.5))
                            .foregroundColor(theme.mutedInk)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Text(valueText)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundColor(theme.ink)
                    .monospacedDigit()
            }
            HStack(spacing: 10) {
                RoundIconButton(systemName: "minus", size: 30, help: "减少\(title)") {
                    onChange(max(range.lowerBound, value - stepButton))
                }
                if let leftLabel {
                    Text(leftLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.mutedInk)
                        .fixedSize()
                }
                Slider(
                    value: Binding(get: { Double(value) }, set: { onChange(Int($0.rounded())) }),
                    in: Double(range.lowerBound)...Double(range.upperBound)
                )
                .tint(theme.accent)
                .controlSize(.regular)
                if let rightLabel {
                    Text(rightLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.mutedInk)
                        .fixedSize()
                }
                RoundIconButton(systemName: "plus", size: 30, help: "增加\(title)") {
                    onChange(min(range.upperBound, value + stepButton))
                }
            }
        }
    }
}

/// 整行宽按钮（minHeight 40pt，清晰描边与悬停反馈）
struct WideButton: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let title: String
    var icon: String? = nil
    var prominent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        let fillColor: Color = {
            if !enabled {
                return theme.windowBg
            }
            if prominent {
                return isHovered ? theme.accentHover : theme.accent
            }
            return isHovered ? theme.subtleHover : theme.subtleFill
        }()
        let strokeColor: Color = {
            if !enabled {
                return theme.cardStroke
            }
            if prominent {
                return theme.accent
            }
            return isHovered ? theme.strongStroke : theme.cardStroke
        }()
        let foregroundColor: Color = {
            if !enabled {
                return theme.mutedInk.opacity(0.85)
            }
            return prominent ? theme.accentText : theme.ink
        }()

        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.92)
            }
            .foregroundColor(foregroundColor)
            .frame(maxWidth: .infinity, minHeight: 40)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: Theme.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { isHovered = $0 }
    }
}

/// 带色板缩略预览的护眼主题选择按钮
struct ThemeSwatchButton: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let title: String
    let preview: ThemePalette
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let fillColor: Color = {
            if selected { return theme.accentSoft }
            return isHovered ? theme.subtleHover : theme.subtleFill
        }()
        let borderColor: Color = {
            if selected { return theme.accent }
            return isHovered ? theme.strongStroke : theme.cardStroke
        }()

        Button(action: action) {
            HStack(spacing: 9) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(preview.cardFill)
                        .frame(width: 24, height: 24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(preview.strongStroke, lineWidth: 1.25)
                        )
                    Circle()
                        .fill(preview.accent)
                        .frame(width: 8, height: 8)
                        .padding(3)
                }
                Text(title)
                    .font(.system(size: 13, weight: selected ? .bold : .semibold))
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Spacer(minLength: 4)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(theme.accent)
                    .opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: selected ? 1.75 : Theme.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// 清晰易读的状态标签（>= 12pt，带柔和底色与描边）
struct TagLabel: View {
    @Environment(\.theme) private var theme
    let text: String
    var color: Color? = nil

    var body: some View {
        let resolved = color ?? theme.mutedInk
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundColor(resolved)
            .background(Capsule().fill(resolved.opacity(0.13)))
            .overlay(Capsule().strokeBorder(resolved.opacity(theme.isDark ? 0.36 : 0.30), lineWidth: 1))
    }
}

/// 卡片内统一的水平分割线
struct SectionDivider: View {
    @Environment(\.theme) private var theme
    var verticalPadding: CGFloat = 2

    var body: some View {
        Rectangle()
            .fill(theme.divider)
            .frame(height: 1)
            .padding(.vertical, verticalPadding)
    }
}

/// 对齐的键值信息行（低视力友好 13pt）
struct InfoRow: View {
    @Environment(\.theme) private var theme
    let label: String
    let value: String
    var valueColor: Color? = nil
    var monospacedValue = false

    init(_ label: String, _ value: String, valueColor: Color? = nil, monospacedValue: Bool = false) {
        self.label = label
        self.value = value
        self.valueColor = valueColor
        self.monospacedValue = monospacedValue
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(theme.mutedInk)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text(value)
                .font(
                    monospacedValue
                        ? .system(size: 13, weight: .semibold, design: .rounded)
                        : .system(size: 13, weight: .semibold)
                )
                .foregroundColor(valueColor ?? theme.ink)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// 测量内容高度，让标签页内容在不超过上限时自适应高度
struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct AutoHeightScroll<Content: View>: View {
    var maxHeight: CGFloat
    let content: Content
    @State private var height: CGFloat = 320

    init(maxHeight: CGFloat = Theme.scrollMaxHeight, @ViewBuilder content: () -> Content) {
        self.maxHeight = maxHeight; self.content = content()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content.background(
                GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) }
            )
        }
        .frame(height: min(max(height, 40), maxHeight))
        .onPreferenceChange(HeightKey.self) { h in
            if abs(height - h) > 0.5 { height = h }
        }
    }
}

/// Shared identity for the panel and the bundled Finder icon.
struct BrandIcon: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "BrandIcon", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: "display").resizable().scaledToFit().padding(8).foregroundColor(theme.accent)
            }
        }
        .accessibilityHidden(true)
    }
}
