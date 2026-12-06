import RemoteRustDesk
import Testing

@Suite("RustDesk 问连接数的退避")
struct RustDeskBackoffTests {
    /// 连着 ticks 拍，每次问了就按 results 依次记结果，返回哪几拍问了
    private func asked(_ results: [Bool], ticks: Int) -> [Int] {
        var backoff = RustDeskBackoff()
        var results = results[...]
        return (0..<ticks).filter { _ in
            guard backoff.shouldAsk() else { return false }
            backoff.record(succeeded: results.popFirst() ?? true)
            return true
        }
    }

    @Test("问得到就每拍问")
    func healthy() {
        #expect(asked([], ticks: 5) == [0, 1, 2, 3, 4])
    }

    @Test("连着问不到：隔 1、2、4… 拍再问，最长 32 拍")
    func doubles() {
        #expect(asked(Array(repeating: false, count: 4), ticks: 20) == [0, 2, 5, 10, 19])
        #expect(asked(Array(repeating: false, count: 20), ticks: 200).suffix(3).adjacentGaps == [33, 33])
    }

    @Test("问到一次就恢复每拍问")
    func recovers() {
        #expect(asked([false, false, true], ticks: 8) == [0, 2, 5, 6, 7])
    }
}

private extension ArraySlice<Int> {
    var adjacentGaps: [Int] { zip(dropFirst(), self).map { $0 - $1 } }
}
