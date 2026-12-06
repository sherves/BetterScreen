// 一行说明末尾的「为什么？」：结论留在页面上，理由收进点开的气泡（设置页的屏幕列表、提前准备虚拟屏）；
// 屏幕详情的模式下面是「有什么不同？」，点开是两种模式的对照。
// 气泡一个短标题，每条理由一行（SF Symbol + 粗体短标题 + 一句话），最后可带一句代价或建议
import SwiftUI

/// 蓝色链接（默认「为什么？」），点开是气泡
struct HelpLink<Content: View>: View {
    var title = "为什么？"
    @ViewBuilder let content: () -> Content
    @State private var presented = false

    var body: some View {
        Button(title) { presented = true }
            .buttonStyle(.link)
            .popover(isPresented: $presented, arrowEdge: .bottom, content: content)
    }
}

struct HelpReason {
    let symbol: String
    let title: String
    let detail: String
}

struct HelpPopover: View {
    let title: String
    let reasons: [HelpReason]
    var footnote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: MacTokens.Space.m) {
            Text(title).font(.headline)
            ForEach(reasons, id: \.title) { reason in
                HStack(alignment: .firstTextBaseline, spacing: MacTokens.Space.s) {
                    Image(systemName: reason.symbol).foregroundStyle(MacTokens.Color.accent).frame(width: 20)
                    VStack(alignment: .leading, spacing: MacTokens.Space.xxs) {
                        Text(reason.title).fontWeight(.medium)
                        Text(reason.detail).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if let footnote {
                Divider()
                Text(footnote).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(MacTokens.Space.l)
        .frame(width: MacTokens.Size.helpPopoverWidth, alignment: .leading)
    }
}
