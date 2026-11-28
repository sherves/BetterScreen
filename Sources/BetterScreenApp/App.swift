import SwiftUI
import AppKit

@main
struct BetterScreenApp: App {
    // 不在 App 根层级使用 @StateObject，避免 Model 后台状态变更触发 MenuBarExtra.label 反复重绘状态栏图标
    private let model = Model.shared
    private static let cachedMenuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 22, height: 22)
        image.isTemplate = true
        return image
    }()
    init() { NSApplication.shared.setActivationPolicy(.accessory) } // 仅菜单栏，无 Dock 图标
    var body: some Scene {
        MenuBarExtra { MenuView(m: model) } label: {
            if let image = Self.cachedMenuIcon {
                Image(nsImage: image)
            } else {
                Image(systemName: "display").accessibilityLabel("BetterScreen")
            }
        }
            .menuBarExtraStyle(.window)
    }
}
