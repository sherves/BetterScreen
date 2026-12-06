// RustDesk 本机 IPC 的报文（源码依据 1.5.3：src/ipc.rs 的 Data，hbb_common 的 BytesCodec）。
// 一帧：长度头 + JSON。长度头是小端整数，低 2 位是头的字节数减一，其余是正文长度。
// 只用一句：问 VideoConnCount，回已授权的远程桌面连接数（AUTHED_CONNS 里 Remote 类型的个数，src/ipc.rs）。
// 这个 socket 由跑着被控端的那个进程提供，装没装服务都一样（src/server.rs）；不是公开接口，版本一变可能就不认
import Foundation

package enum RustDeskWire {
    /// 问的那一句（serde 的变体名）：请求、回包、兼容自检到程序里找的都是它
    package static let query = "VideoConnCount"
    /// 回包正文的上限：一句计数用不了这么多，超了说明对端不是在回这一句
    static let maxBody = 4096

    package enum Failure: Error, Equatable, Sendable, CustomStringConvertible {
        case tooLarge, unexpectedReply

        package var description: String {
            switch self {
            case .tooLarge: "回包超过 \(RustDeskWire.maxBody) 字节"
            case .unexpectedReply: "回的不是桌面连接数"
            }
        }
    }

    /// 问连接数的那一帧：正文 31 字节，一字节长度头
    package static let request: Data = {
        let body = Data(#"{"t":"\#(query)","c":null}"#.utf8)
        return Data([UInt8(body.count << 2)]) + body
    }()

    /// 读到的字节够不够一帧：够了返回正文，还不够为 nil
    package static func body(of bytes: Data) throws -> Data? {
        guard let first = bytes.first else { return nil }
        let headerSize = Int(first & 3) + 1
        guard bytes.count >= headerSize else { return nil }
        let header = bytes.prefix(headerSize).enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
        let size = header >> 2
        guard size <= maxBody else { throw Failure.tooLarge }
        guard bytes.count >= headerSize + size else { return nil }
        return bytes.dropFirst(headerSize).prefix(size)
    }

    /// 回包正文里的连接数
    package static func connections(in body: Data) throws -> Int {
        struct Reply: Decodable { let t: String; let c: Int }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: body), reply.t == query, reply.c >= 0 else {
            throw Failure.unexpectedReply
        }
        return reply.c
    }
}
