// 「适配远控」的候选：每块手机、平板屏的比例按选的那家的画面区域算（ScreenPlan）。
// 没选过的屏按 fallback 那家，单独写明、不借登记顺序：登记顺序管归属（两家同时在场时归谁）和界面列的顺序，调它不该动老用户的比例
public struct FitRemotes: Sendable {
    /// 能选的各家，界面按这个顺序列
    public let all: [RemoteIdentity]
    /// 没选过、或选的那家不再登记（降级、移除）时按的那家
    public let fallback: RemoteIdentity

    public init(_ all: [RemoteIdentity], fallback: RemoteIdentity) {
        self.all = all
        self.fallback = fallback
    }

    /// 这块屏适配的那家
    public func remote(for screen: ScreenConfig) -> RemoteIdentity {
        all.first { $0.logName == screen.fitRemote } ?? fallback
    }
}
