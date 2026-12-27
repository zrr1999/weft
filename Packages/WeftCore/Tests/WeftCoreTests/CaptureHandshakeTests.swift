import Foundation
import Testing
import WeftCore

struct CaptureHandshakeTests {
    private let id = UUID()

    @Test func framesCanBeSplitAtEveryByte() throws {
        // Encode the requests as Rill v1 sends them, independently of the weft encoder.
        func frame(_ fields: String) -> Data {
            let bytes = Data("""
            {"version":1,"capability":"pickVisible","id":"\(id.uuidString)",\(fields)}
            """.utf8)
            return Data([0, 0, 0, UInt8(bytes.count)]) + bytes
        }
        let request = CaptureHandshake(.prepare, id: id, windowID: 12)
        let bytes = frame(#""kind":"prepare","windowID":12"#)
        for n in 0..<bytes.count {
            #expect(try CaptureHandshake.request(bytes.prefix(n), prepared: nil) == nil)
        }
        #expect(try CaptureHandshake.request(bytes, prepared: nil) == request)
        #expect(try CaptureHandshake.request(request.frame(), prepared: nil) == request)
        let begin = CaptureHandshake(.begin, id: id)
        let next = frame(#""kind":"begin""#)
        #expect(try CaptureHandshake.request(next, prepared: id) == begin)
        #expect(try CaptureHandshake.request(begin.frame(), prepared: id) == begin)
        #expect(throws: (any Error).self) { try CaptureHandshake.request(bytes + next, prepared: nil) }
    }

    @Test func noOtherOperationOrTargetIsAdmitted() throws {
        for message in [
            CaptureHandshake(.prepare, id: id, windowID: 0),
            CaptureHandshake(.prepare, id: id, windowID: 1, byteCount: 9),
            CaptureHandshake(.ready, id: id), CaptureHandshake(.result, id: id, byteCount: 9),
            CaptureHandshake(.begin, id: id), CaptureHandshake(.cancel, id: id)
        ] {
            #expect(throws: (any Error).self) { try CaptureHandshake.request(message.frame(), prepared: nil) }
            #expect(throws: (any Error).self) { try CaptureHandshake.request(message.frame(), prepared: UUID()) }
        }
        let wrongVersion = Data("""
        {"version":2,"capability":"pickVisible","id":"\(id.uuidString)","kind":"begin"}
        """.utf8)
        for bytes in [Data([0, 0, 0, 0]), Data([0, 0, 4, 1]), Data([0, 0, 0, UInt8(wrongVersion.count)]) + wrongVersion] {
            #expect(throws: (any Error).self) { try CaptureHandshake.request(bytes, prepared: id) }
        }
    }
}
