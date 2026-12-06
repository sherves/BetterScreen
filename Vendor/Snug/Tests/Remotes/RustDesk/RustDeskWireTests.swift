import Foundation
import RemoteRustDesk
import Testing

private func frame(_ json: String) -> Data {
    let body = Data(json.utf8)
    let header = body.count << 2 | (body.count < 64 ? 0 : 1)
    return Data(body.count < 64 ? [UInt8(header)] : [UInt8(header & 0xFF), UInt8(header >> 8)]) + body
}

@Suite("RustDesk 本机 IPC 报文")
struct RustDeskWireTests {
    @Test("问连接数：一字节长度头（31 << 2）加 JSON")
    func request() {
        let json = #"{"t":"VideoConnCount","c":null}"#
        #expect(RustDeskWire.request == Data([UInt8(json.utf8.count << 2)]) + Data(json.utf8))
    }

    @Test("回包：读够一帧才交正文；长度头可以是两字节")
    func body() throws {
        let reply = frame(#"{"t":"VideoConnCount","c":2}"#)
        #expect(try RustDeskWire.body(of: Data()) == nil)
        #expect(try RustDeskWire.body(of: reply.prefix(10)) == nil)
        let body = try #require(try RustDeskWire.body(of: reply))
        #expect(try RustDeskWire.connections(in: body) == 2)
        let long = frame(#"{"t":"VideoConnCount","c":0}"# + String(repeating: " ", count: 80))
        #expect(long.first! & 3 == 1)
        #expect(try RustDeskWire.body(of: long.prefix(1)) == nil)
        #expect(try RustDeskWire.connections(in: try #require(try RustDeskWire.body(of: long))) == 0)
    }

    @Test("对端回的不是这一句、数不对、帧大得离谱：报错，不当成 0")
    func malformed() {
        #expect(throws: RustDeskWire.Failure.unexpectedReply) { try RustDeskWire.connections(in: Data(#"{"t":"Config","c":2}"#.utf8)) }
        #expect(throws: RustDeskWire.Failure.unexpectedReply) { try RustDeskWire.connections(in: Data(#"{"t":"VideoConnCount","c":-1}"#.utf8)) }
        #expect(throws: RustDeskWire.Failure.unexpectedReply) { try RustDeskWire.connections(in: Data("not json".utf8)) }
        let huge = Data([0xFF, 0xFF, 0xFF, 0x7F])
        #expect(throws: RustDeskWire.Failure.tooLarge) { try RustDeskWire.body(of: huge) }
    }
}
