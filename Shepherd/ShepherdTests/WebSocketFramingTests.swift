import Foundation
import Testing
@testable import Shepherd

struct WebSocketFramingTests {
    private let rexKey = "dGhlIHNhbXBsZSBub25jZQ=="

    @Test func theUpgradeRequestOffersTheControlSubprotocolAndNoExtensions() throws {
        let request = String(decoding: WebSocketHandshake.request(path: "/api/control", key: rexKey, subprotocol: "rex.control.v1"), as: UTF8.self)

        #expect(request == """
        GET /api/control HTTP/1.1\r
        Host: localhost\r
        Upgrade: websocket\r
        Connection: Upgrade\r
        Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r
        Sec-WebSocket-Version: 13\r
        Sec-WebSocket-Protocol: rex.control.v1\r
        \r

        """)
    }

    @Test func rexsUpgradeResponseIsAccepted() throws {
        let response = Data(RexFixtures.upgradeResponse.utf8) + Data([0x81, 0x02]) + Data("hi".utf8)

        let leftover = try WebSocketHandshake.parseResponse(response, key: rexKey, subprotocol: "rex.control.v1")

        #expect(leftover == Data([0x81, 0x02]) + Data("hi".utf8))
    }

    @Test func anIncompleteUpgradeResponseWaitsForMoreBytes() throws {
        let partial = Data(RexFixtures.upgradeResponse.prefix(40).utf8)

        #expect(try WebSocketHandshake.parseResponse(partial, key: rexKey, subprotocol: "rex.control.v1") == nil)
    }

    @Test func anUpgradeWithoutTheSubprotocolIsRejected() throws {
        let response = Data(RexFixtures.upgradeResponse.replacingOccurrences(of: "Sec-Websocket-Protocol: rex.control.v1\r\n", with: "").utf8)

        #expect(throws: WebSocketError.self) {
            try WebSocketHandshake.parseResponse(response, key: rexKey, subprotocol: "rex.control.v1")
        }
    }

    @Test func aWrongAcceptValueIsRejected() throws {
        let response = Data(RexFixtures.upgradeResponse.utf8)

        #expect(throws: WebSocketError.self) {
            try WebSocketHandshake.parseResponse(response, key: "AAAAAAAAAAAAAAAAAAAAAA==", subprotocol: "rex.control.v1")
        }
    }

    @Test func aRefusedUpgradeIsRejected() throws {
        let response = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".utf8)

        #expect(throws: WebSocketError.self) {
            try WebSocketHandshake.parseResponse(response, key: rexKey, subprotocol: "rex.control.v1")
        }
    }

    @Test func clientFramesAreMaskedWithTheGivenKey() {
        let frame = WebSocketFrame.encode(.text, payload: Data("Hello".utf8), maskKey: [0x37, 0xFA, 0x21, 0x3D])

        #expect(frame == Data([0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58]))
    }

    @Test func longClientFramesUseTheExtendedLengthForms() {
        let medium = WebSocketFrame.encode(.text, payload: Data(count: 300), maskKey: [0, 0, 0, 0])
        let large = WebSocketFrame.encode(.binary, payload: Data(count: 70_000), maskKey: [0, 0, 0, 0])

        #expect(Array(medium.prefix(4)) == [0x81, 0xFE, 0x01, 0x2C])
        #expect(medium.count == 4 + 4 + 300)
        #expect(Array(large.prefix(10)) == [0x82, 0xFF, 0, 0, 0, 0, 0, 0x01, 0x11, 0x70])
        #expect(large.count == 10 + 4 + 70_000)
    }

    @Test func serverFramesSplitAcrossReadsAreReassembled() throws {
        var decoder = WebSocketDecoder()
        let frame = Self.serverFrame(.text, Data(RexFixtures.welcome.utf8))

        #expect(try decoder.feed(frame.prefix(1)) == [])
        #expect(try decoder.feed(frame.dropFirst(1).prefix(10)) == [])
        #expect(try decoder.feed(frame.dropFirst(11)) == [.message(Data(RexFixtures.welcome.utf8))])
    }

    @Test func severalServerFramesInOneReadAreAllDelivered() throws {
        var decoder = WebSocketDecoder()
        let bytes = Self.serverFrame(.text, Data("a".utf8)) + Self.serverFrame(.text, Data(count: 200)) + Self.serverFrame(.ping, Data("p".utf8))

        #expect(try decoder.feed(bytes) == [.message(Data("a".utf8)), .message(Data(count: 200)), .ping(Data("p".utf8))])
    }

    @Test func fragmentedMessagesAreJoined() throws {
        var decoder = WebSocketDecoder()
        let bytes = Self.serverFrame(.text, Data("{\"a\":".utf8), fin: false)
            + Self.serverFrame(.ping, Data())
            + Self.serverFrame(.continuation, Data("1}".utf8))

        #expect(try decoder.feed(bytes) == [.ping(Data()), .message(Data("{\"a\":1}".utf8))])
    }

    @Test func aSixtyFourBitLengthFrameIsRead() throws {
        var decoder = WebSocketDecoder()
        let payload = Data(repeating: 0x41, count: 70_000)

        #expect(try decoder.feed(Self.serverFrame(.text, payload)) == [.message(payload)])
    }

    @Test func aCloseFrameEndsTheStream() throws {
        var decoder = WebSocketDecoder()

        #expect(try decoder.feed(Self.serverFrame(.close, Data([0x03, 0xE8]))) == [.close])
    }

    @Test func pongsAreSwallowed() throws {
        var decoder = WebSocketDecoder()

        #expect(try decoder.feed(Self.serverFrame(.pong, Data("x".utf8))) == [])
    }

    @Test func anOversizedMessageIsAnError() {
        var decoder = WebSocketDecoder(maxMessageBytes: 100)

        #expect(throws: WebSocketError.self) {
            try decoder.feed(Self.serverFrame(.text, Data(count: 101)))
        }
    }

    @Test func aContinuationWithoutAStartIsAnError() {
        var decoder = WebSocketDecoder()

        #expect(throws: WebSocketError.self) {
            try decoder.feed(Self.serverFrame(.continuation, Data("x".utf8)))
        }
    }

    private static func serverFrame(_ opcode: WebSocketOpcode, _ payload: Data, fin: Bool = true) -> Data {
        var frame = Data([(fin ? 0x80 : 0) | opcode.rawValue])
        switch payload.count {
        case ..<126:
            frame.append(UInt8(payload.count))
        case ...0xFFFF:
            frame.append(126)
            frame.append(UInt8(payload.count >> 8))
            frame.append(UInt8(payload.count & 0xFF))
        default:
            frame.append(127)
            for shift in stride(from: 56, through: 0, by: -8) { frame.append(UInt8((payload.count >> shift) & 0xFF)) }
        }
        return frame + payload
    }
}
