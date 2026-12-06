// RustDesk 此刻在推哪块屏，按被控端日志一行行跟（RustDeskLogLine）。
// 每块屏一路推流，几个控制端看同一块屏共用一路（video_service.rs）：记下哪几路在推，每路推的屏取它这次开推后打的屏号。
// 只有一路在推时报那块屏；几路同时在推（几个控制端各看一块）、还没打屏号时报 nil，按核心的约定当作每块屏都在看。
// 实测 2026-12-03：换屏是先开新的一路、再停旧的；显示器变了，在推的那路停了重开、再打一遍屏号；断开停推
import SnugCore

package struct RustDeskStreams: Equatable, Sendable {
    /// 在推的几路（屏的序号）
    package private(set) var active: Set<Int> = []
    /// 在推的每路打的屏号。停推就作废：显示器变了重开的那路，序号还是那个、屏可能已经换了
    private var displays: [Int: DisplayID] = [:]

    package init() {}

    package mutating func take(_ event: RustDeskLogLine.Event) {
        switch event {
        case .streamStarted(let monitor): active.insert(monitor)
        case .streamStopped(let monitor):
            active.remove(monitor)
            displays[monitor] = nil
        case .streamDisplay(let monitor, let display): displays[monitor] = display
        }
    }

    /// 此刻在推的屏；不止一路、还没打屏号为 nil
    package var streamed: DisplayID? {
        guard active.count == 1, let monitor = active.first else { return nil }
        return displays[monitor]
    }
}
