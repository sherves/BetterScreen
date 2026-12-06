import Foundation
import RemoteRustDesk
import SnugCore
import Testing

@Suite("RustDesk 身份与观测")
struct RustDeskRemoteTests {
    @Test("身份：注入按进程名 RustDesk 认（界面和被控端同一个可执行文件，界面不发鼠标事件）；随时认屏，连上先推主屏")
    func identity() {
        let identity = RustDeskRemote.identity
        #expect(identity.bundleIDs == [RustDeskRemote.bundleID])
        #expect(identity.injector.matches(executablePath: "/Applications/RustDesk.app/Contents/MacOS/RustDesk"))
        #expect(!identity.injector.matches(executablePath: "/Applications/RustDesk.app/Contents/MacOS/service"))
        #expect(ObjectIdentifier(identity.normalizer) == ObjectIdentifier(RustDeskTouch.self))
        #expect(identity.screenDiscovery == .anytime)
        #expect(identity.opensOnMainScreen)
    }

    @Test("有已授权的桌面连接才算在场；读不到不算；控制端认不出，报空")
    func presence() {
        #expect(RustDeskRemote.observation(connections: 2, streamed: nil).present)
        #expect(!RustDeskRemote.observation(connections: 0, streamed: nil).present)
        let unreadable = RustDeskRemote.observation(connections: nil, streamed: nil)
        #expect(!unreadable.present)
        #expect(unreadable.evidence == "桌面连接=读不到")
        #expect(RustDeskRemote.observation(connections: 1, streamed: nil).controllers.isEmpty)
    }

    @Test("推流屏只在有人连着时报：没连着时日志里残留的推流说明不了现在")
    func streamedOnlyWhilePresent() {
        let watching = RustDeskRemote.observation(connections: 1, streamed: 126)
        #expect(watching.streamedDisplay == 126)
        #expect(watching.evidence == "桌面连接=1 推流=#126")
        #expect(RustDeskRemote.observation(connections: 0, streamed: 126).streamedDisplay == nil)
        #expect(RustDeskRemote.observation(connections: nil, streamed: 126).streamedDisplay == nil)
    }
}
