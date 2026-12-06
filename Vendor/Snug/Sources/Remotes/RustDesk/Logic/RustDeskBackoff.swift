// 问 IPC 的节奏：问不到就隔几拍再问，连着问不到间隔翻倍，最长 maxSkip 拍；问到了立刻恢复每拍问。
// RustDesk 认不出这一句时不回也不断（src/ipc.rs 解析不了的帧直接忽略），每问一次都要在主线程等满超时，不退避就每拍卡一次。
// 跳过的那几拍当问不到：本来就不算在场，退避不丢信号
package struct RustDeskBackoff: Sendable {
    /// 最长隔这么多拍再问（每拍 0.5 秒，约 16 秒）
    static let maxSkip = 32

    /// 上次问不到后隔了几拍；问得到时为 0
    private var interval = 0
    private var skipping = 0

    package init() {}

    /// 这一拍问不问：退避中为 false，同时把这一拍记掉
    package mutating func shouldAsk() -> Bool {
        guard skipping > 0 else { return true }
        skipping -= 1
        return false
    }

    package mutating func record(succeeded: Bool) {
        interval = succeeded ? 0 : min(max(interval * 2, 1), Self.maxSkip)
        skipping = interval
    }
}
