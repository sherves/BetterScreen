// RustDesk 的身份与观测（源码依据 1.5.3，tag 1.5.3；只支持自建 ID / 中继服务器，见 docs/remotes/rustdesk）。
// 判在场：本机 IPC 问已授权的远程桌面连接数（RustDeskWire），只算远程桌面，不算文件传输、还没输密码的；每拍问一次，实测约 0.2ms。
// 推流屏：被控端日志里开推、停推、每路推哪块屏的几行（RustDeskStreams）。
// 控制端：日志只记对方地址（connection.rs），设备名只发给连接管理进程（--cm），读不到
import SnugCore

package enum RustDeskRemote {
    package static let bundleID = "com.carriez.rustdesk"
    package static let verifiedVersion = "1.5.3"
    /// 注入鼠标事件的进程：没装服务时是界面进程兼任被控端，装了服务是 `RustDesk --server`，同一个可执行文件。
    /// 鼠标事件只从 enigo 发（libs/enigo/src/macos/macos_impl.rs 的 post_event），界面自己不发，按进程名认就够
    package static let injectorProcess = "RustDesk"
    /// 画面区域（1.5.3 源码 flutter/lib/models/model.dart 的 CanvasModel.getSize，docs/remotes/rustdesk「画面区域」）：
    /// 整块屏扣掉左右安全区，竖拿再扣顶上的。比 2:1 长的直板手机竖拿扣完仍比 2:1 长、照样夹到 2:1，等于不扣；横拿左右各约 62 点（带灵动岛的 iPhone）；
    /// iPad 藏起状态栏后顶上不让。底部工具栏盖在画面上、不参与计算
    package static let viewport = RemoteViewport(phoneLandscape: .init(horizontal: 2 * 62))
    /// 随时认屏：被控端轮询显示器变化（display_service.rs）。连上先推主屏：登录时取主屏的序号（connection.rs）
    package static let identity = RemoteIdentity(logName: "RustDesk", displayName: "RustDesk", bundleIDs: [bundleID],
                                                injector: InjectedEventSource(executableName: injectorProcess), viewport: viewport,
                                                normalizer: RustDeskTouch.self, screenDiscovery: .anytime, opensOnMainScreen: true)

    /// connections：已授权的远程桌面连接数，读不到为 nil（不算在场）；streamed：日志里此刻在推的屏（见 RustDeskStreams）。
    /// 没人连着时推流屏不报：日志里残留的推流（被控端崩溃没打停推）说明不了现在
    package static func observation(connections: Int?, streamed: DisplayID?) -> RemoteObservation {
        let present = (connections ?? 0) > 0
        let shown = present ? streamed : nil
        let evidence = (connections.map { "桌面连接=\($0)" } ?? "桌面连接=读不到") + (shown.map { " 推流=#\($0)" } ?? "")
        return RemoteObservation(present: present, controllers: [], streamedDisplay: shown, evidence: evidence)
    }
}
