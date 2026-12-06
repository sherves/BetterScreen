// 设置页、「关于 Snug」、欢迎页共用的行标题：系统设置那样的彩色方块图标（SF Symbols）+ 标题 + 一行短说明（末尾可带「为什么？」）；
// 页面顶部的大图标块（设置页的远程状态、屏幕详情）；以及权限那几行的标题、状态和「授权…」按钮
import PermissionFlow
import SwiftUI

struct SettingLabel<Help: View>: View {
    let title: String
    var detail: String?
    /// 说明是要用户注意的问题：橙色、带警示图标，和正常状态区分开
    var warning = false
    let symbol: String
    let tint: Color
    /// 说明末尾的链接（HelpLink）；没有的是 EmptyView
    let help: Help

    /// 说明末尾带「为什么？」的
    init(_ title: String, detail: String, tile: TileToken, @ViewBuilder help: () -> Help) {
        self.title = title
        self.detail = detail
        symbol = tile.symbol
        tint = tile.color
        self.help = help()
    }

    var body: some View {
        HStack(spacing: MacTokens.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: MacTokens.Size.iconTile, height: MacTokens.Size.iconTile)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: MacTokens.Radius.iconTile, style: .continuous))
            VStack(alignment: .leading, spacing: MacTokens.Space.xxs) {
                Text(title).font(.body.weight(.medium))
                if let detail, warning {
                    Label(detail, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(MacTokens.Color.warning)
                } else if let detail {
                    HStack(alignment: .firstTextBaseline, spacing: MacTokens.Space.xs) {
                        Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        help
                    }
                    .font(.callout)
                }
            }
        }
    }
}

extension SettingLabel where Help == EmptyView {
    init(_ title: String, detail: String? = nil, warning: Bool = false, symbol: String, tint: Color) {
        self.title = title
        self.detail = detail
        self.warning = warning
        self.symbol = symbol
        self.tint = tint
        help = EmptyView()
    }

    /// 图标块取设计令牌（mac.iconTile）
    init(_ title: String, detail: String? = nil, warning: Bool = false, tile: TileToken) {
        self.init(title, detail: detail, warning: warning, symbol: tile.symbol, tint: tile.color)
    }

    /// 辅助功能权限那一行（欢迎页、设置页）
    static var accessibility: SettingLabel {
        SettingLabel(PermissionName.accessibility, detail: "用于移动窗口与转换手势", tile: MacTokens.IconTile.accessibility)
    }

    /// 录屏权限那一行（设置的通用页）
    static var screenRecording: SettingLabel {
        SettingLabel(PermissionName.screenRecording, detail: "只有截图要用", tile: MacTokens.IconTile.screenRecording)
    }
}

/// 页面顶部的大图标块：和行标题的小方块同一种样子，大一号（设置页的远程状态、屏幕详情的头部）
struct StatusTile: View {
    let tile: TileToken

    init(_ tile: TileToken) {
        self.tile = tile
    }

    var body: some View {
        Image(systemName: tile.symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: MacTokens.Size.statusTile, height: MacTokens.Size.statusTile)
            .background(tile.color.gradient, in: RoundedRectangle(cornerRadius: MacTokens.Radius.statusTile, style: .continuous))
    }
}

/// 权限的状态：已授权带一个小对勾，未授权只写字。「授权…」放在各页的主按钮位置，不在这一行重复
struct PermissionStatus: View {
    let granted: Bool

    var body: some View {
        if granted {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.small)
                Text("已授权").foregroundStyle(.secondary)
            }
        } else {
            Text("未授权").foregroundStyle(.secondary)
        }
    }
}

/// 「授权…」：PermissionFlow 打开系统设置对应的隐私页，旁边浮出一个小窗口，把 Snug 拖进列表即可
struct AuthorizeButton: View {
    let pane: PermissionFlowPane

    var body: some View {
        let app = Bundle.main.bundleURL
        PermissionFlowButton(
            pane: pane,
            suggestedAppURLs: [app],
            configuration: .init(requiredAppURLs: [app], promptForAccessibilityTrust: false, localeIdentifier: "zh-Hans")
        ) { _ in
            Text("授权…")
        }
    }
}

/// 自签名版本更新后，若系统设置仍显示旧记录导致开关已开但未生效，提供一键清理旧记录入口
struct ResetAccessibilityButton: View {
    var onCompleted: ((Bool) -> Void)? = nil
    @State private var busy = false

    var body: some View {
        Button(busy ? "正在重置…" : "重置旧记录") {
            guard !busy else { return }
            busy = true
            SnugHost.shared.resetAccessibilityRecord(openSettings: false) { ok, _ in
                busy = false
                onCompleted?(ok)
            }
        }
        .disabled(busy)
    }
}
