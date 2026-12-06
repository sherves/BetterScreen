import SwiftUI
import AppKit

/// 视觉主题：温暖编辑风自适应明暗色板（暖羊皮纸浅色 / 暖浓缩炭黑深色 + 陶土红主强调）
enum Theme {
    private static func adaptive(
        light: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    static let cardRadius: CGFloat = 16

    // 界面层级
    static let windowBg = adaptive(
        light: (0.961, 0.949, 0.922, 1.0), // #F5F2EB
        dark:  (0.110, 0.106, 0.094, 1.0)  // #1C1B18
    )
    static let cardFill = adaptive(
        light: (0.992, 0.988, 0.976, 1.0), // #FDFCF9
        dark:  (0.149, 0.145, 0.133, 1.0)  // #262522
    )
    static let cardStroke = adaptive(
        light: (0.122, 0.118, 0.106, 0.085), // #1F1E1B @ 0.085
        dark:  (0.961, 0.941, 0.902, 0.090)  // #F5F0E6 @ 0.09
    )
    static let subtleFill = adaptive(
        light: (0.918, 0.894, 0.843, 0.78), // #EAE4D7 @ 0.78
        dark:  (0.200, 0.192, 0.173, 1.00)  // #33312C @ 1.0
    )

    // 品牌与语义强调
    static let accent = adaptive(
        light: (0.788, 0.392, 0.259, 1.0), // #C96442
        dark:  (0.851, 0.467, 0.341, 1.0)  // #D97757
    )
    static let accentText = Color(.sRGB, red: 1.000, green: 0.992, blue: 0.976, opacity: 1.0) // #FFFDF9
    static let sand = adaptive(
        light: (0.722, 0.525, 0.294, 1.0), // #B8864B
        dark:  (0.831, 0.639, 0.451, 1.0)  // #D4A373
    )
    static let sage = adaptive(
        light: (0.290, 0.486, 0.349, 1.0), // #4A7C59
        dark:  (0.463, 0.659, 0.522, 1.0)  // #76A885
    )
    static let warning = adaptive(
        light: (0.769, 0.459, 0.153, 1.0), // #C47527
        dark:  (0.886, 0.608, 0.310, 1.0)  // #E29B4F
    )

    // 文字层次
    static let ink = adaptive(
        light: (0.122, 0.118, 0.106, 1.0), // #1F1E1B
        dark:  (0.957, 0.945, 0.918, 1.0)  // #F4F1EA
    )
    static let mutedInk = adaptive(
        light: (0.420, 0.396, 0.361, 1.0), // #6B655C
        dark:  (0.659, 0.635, 0.596, 1.0)  // #A8A298
    )

    // 主屏预览 Hero 卡片
    static let heroTop    = Color(.sRGB, red: 0.180, green: 0.157, blue: 0.141, opacity: 1.0) // #2E2824
    static let heroBottom = Color(.sRGB, red: 0.106, green: 0.094, blue: 0.082, opacity: 1.0) // #1B1815
    static let heroGlow   = Color(.sRGB, red: 0.851, green: 0.467, blue: 0.341, opacity: 1.0) // #D97757
    static let heroInk    = Color(.sRGB, red: 0.980, green: 0.969, blue: 0.949, opacity: 1.0) // #FAF7F2
}

/// 圆角卡片，可带标题 / 副标题 / 右侧说明
struct Card<Content: View>: View {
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
                HStack(alignment: .center, spacing: 8) {
                    if let icon {
                        Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.mutedInk)
                            .frame(width: 18)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                        if let subtitle {
                            Text(subtitle).font(.system(size: 11)).foregroundColor(Theme.mutedInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 4)
                    if let trailing {
                        Text(trailing).font(.system(size: 11)).foregroundColor(Theme.mutedInk)
                    }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardFill))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
    }
}

/// 胶囊 / 圆角选择按钮。vertical = 图标在上、文字在下（场景按钮）
struct PillButton: View {
    let title: String
    var icon: String? = nil
    var selected = false
    var vertical = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if vertical {
                    VStack(spacing: 5) {
                        if let icon { Image(systemName: icon).font(.system(size: 15, weight: .medium)) }
                        Text(title).font(.system(size: 12, weight: selected ? .semibold : .medium))
                    }
                    .padding(.vertical, 10)
                } else {
                    HStack(spacing: 4) {
                        if let icon { Image(systemName: icon).font(.system(size: 11, weight: selected ? .semibold : .medium)) }
                        Text(title).font(.system(size: 12, weight: selected ? .semibold : .medium)).lineLimit(1)
                    }
                    .padding(.vertical, 7)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .foregroundColor(selected ? Theme.accentText : Theme.ink)
            .background(
                RoundedRectangle(cornerRadius: vertical ? 12 : 10, style: .continuous)
                    .fill(selected ? Theme.accent : Theme.subtleFill)
            )
            .contentShape(RoundedRectangle(cornerRadius: vertical ? 12 : 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
    }
}

/// 等宽网格排列的胶囊按钮
struct PillGrid<Item: Hashable, Cell: View>: View {
    let items: [Item]
    var columns = 4
    @ViewBuilder let cell: (Item) -> Cell
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(items, id: \.self) { cell($0) }
        }
    }
}

/// 小圆形图标按钮（− / + / 刷新 / 退出）
struct RoundIconButton: View {
    let systemName: String
    var size: CGFloat = 26
    var help: String = ""
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundColor(Theme.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.subtleFill))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(help.isEmpty ? systemName : help)
        .help(help)
    }
}

/// 卡片内的滑杆：标题 + 说明 + 右侧大数值 + − 滑杆 +
struct ValueSlider: View {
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
            HStack(alignment: .center, spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundColor(Theme.mutedInk).frame(width: 18)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                    if let caption {
                        Text(caption).font(.system(size: 11)).foregroundColor(Theme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Text(valueText).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundColor(Theme.ink).monospacedDigit()
            }
            HStack(spacing: 8) {
                RoundIconButton(systemName: "minus", size: 24, help: "减少\(title)") { onChange(max(range.lowerBound, value - stepButton)) }
                if let leftLabel { Text(leftLabel).font(.system(size: 11)).foregroundColor(Theme.mutedInk) }
                Slider(value: Binding(get: { Double(value) }, set: { onChange(Int($0.rounded())) }),
                       in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                    .tint(Theme.accent)
                    .controlSize(.small)
                if let rightLabel { Text(rightLabel).font(.system(size: 11)).foregroundColor(Theme.mutedInk) }
                RoundIconButton(systemName: "plus", size: 24, help: "增加\(title)") { onChange(min(range.upperBound, value + stepButton)) }
            }
        }
    }
}

/// 宽按钮（恢复软件调整等）
struct WideButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(Theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.subtleFill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 小标签（清晰 / 普通）
struct TagLabel: View {
    let text: String
    var color: Color = Theme.mutedInk
    var body: some View {
        Text(text).font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .foregroundColor(color)
            .background(Capsule().fill(color.opacity(0.15)))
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
    @State private var height: CGFloat = 300
    init(maxHeight: CGFloat, @ViewBuilder content: () -> Content) {
        self.maxHeight = maxHeight; self.content = content()
    }
    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            content.background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
        }
        .frame(height: min(max(height, 40), maxHeight))
        .onPreferenceChange(HeightKey.self) { h in
            if abs(height - h) > 0.5 { height = h }
        }
    }
}

/// Shared identity for the panel and the bundled Finder icon.
struct BrandIcon: View {
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: "BrandIcon", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: "display").resizable().scaledToFit().padding(8).foregroundColor(Theme.accent)
            }
        }
        .accessibilityHidden(true)
    }
}
