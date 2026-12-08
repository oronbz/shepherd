import CryptoKit
import Foundation

nonisolated enum WebSocketError: Error, Equatable {
    case upgradeRefused(String)
    case protocolError(String)
    case messageTooLarge
}

nonisolated enum WebSocketOpcode: UInt8, Sendable {
    case continuation = 0x0
    case text = 0x1
    case binary = 0x2
    case close = 0x8
    case ping = 0x9
    case pong = 0xA
}

/// The client half of the RFC 6455 opening handshake.
nonisolated enum WebSocketHandshake {
    private static let acceptGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    private static let headerEnd = Data("\r\n\r\n".utf8)

    static func randomKey() -> String {
        Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()
    }

    static func request(path: String, key: String, subprotocol: String) -> Data {
        let lines = [
            "GET \(path) HTTP/1.1",
            "Host: localhost",
            "Upgrade: websocket",
            "Connection: Upgrade",
            "Sec-WebSocket-Key: \(key)",
            "Sec-WebSocket-Version: 13",
            "Sec-WebSocket-Protocol: \(subprotocol)",
        ]
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    static func acceptValue(for key: String) -> String {
        Data(Insecure.SHA1.hash(data: Data((key + acceptGUID).utf8))).base64EncodedString()
    }

    /// Answers the bytes after the response headers, which already belong to
    /// the first frame, or nil while the headers are incomplete.
    static func parseResponse(_ buffer: Data, key: String, subprotocol: String) throws -> Data? {
        guard let end = buffer.range(of: headerEnd) else { return nil }
        let head = String(decoding: buffer[buffer.startIndex..<end.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let status = lines.removeFirst()
        guard status.hasPrefix("HTTP/1.1 101") else { throw WebSocketError.upgradeRefused(status) }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["sec-websocket-accept"] == acceptValue(for: key) else {
            throw WebSocketError.upgradeRefused("wrong Sec-WebSocket-Accept")
        }
        guard headers["sec-websocket-protocol"] == subprotocol else {
            throw WebSocketError.upgradeRefused("subprotocol \(subprotocol) not selected")
        }
        return Data(buffer[end.upperBound...])
    }
}

nonisolated enum WebSocketFrame {
    static func encode(_ opcode: WebSocketOpcode, payload: Data, fin: Bool = true, maskKey: [UInt8]) -> Data {
        var frame = Data([(fin ? 0x80 : 0) | opcode.rawValue])
        let count = payload.count
        switch count {
        case ..<126:
            frame.append(0x80 | UInt8(count))
        case ...0xFFFF:
            frame.append(0x80 | 126)
            frame.append(contentsOf: [UInt8(count >> 8), UInt8(count & 0xFF)])
        default:
            frame.append(0x80 | 127)
            frame.append(contentsOf: stride(from: 56, through: 0, by: -8).map { UInt8((count >> $0) & 0xFF) })
        }
        frame.append(contentsOf: maskKey)
        frame.append(contentsOf: payload.enumerated().map { $0.element ^ maskKey[$0.offset % 4] })
        return frame
    }

    static func randomMaskKey() -> [UInt8] {
        (0..<4).map { _ in UInt8.random(in: .min ... .max) }
    }
}

/// Turns the server's byte stream into whole messages, joining fragments and
/// surfacing pings so the caller can answer them.
nonisolated struct WebSocketDecoder {
    enum Output: Equatable {
        case message(Data)
        case ping(Data)
        case close
    }

    private let maxMessageBytes: Int
    private var buffer = Data()
    private var fragments: Data?

    init(maxMessageBytes: Int = 2 << 20) {
        self.maxMessageBytes = maxMessageBytes
    }

    mutating func feed(_ bytes: Data) throws -> [Output] {
        buffer.append(bytes)
        var outputs: [Output] = []
        while let frame = try nextFrame() {
            if let output = try handle(frame) { outputs.append(output) }
            if outputs.last == .close { break }
        }
        return outputs
    }

    private struct Frame {
        let fin: Bool
        let opcode: UInt8
        let payload: Data
    }

    private mutating func nextFrame() throws -> Frame? {
        let bytes = [UInt8](buffer.prefix(14))
        guard bytes.count >= 2 else { return nil }
        let masked = bytes[1] & 0x80 != 0
        var length = Int(bytes[1] & 0x7F)
        var offset = 2
        if length == 126 {
            guard bytes.count >= 4 else { return nil }
            length = Int(bytes[2]) << 8 | Int(bytes[3])
            offset = 4
        } else if length == 127 {
            guard bytes.count >= 10 else { return nil }
            let wide = bytes[2..<10].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            guard wide <= UInt64(maxMessageBytes) else { throw WebSocketError.messageTooLarge }
            length = Int(wide)
            offset = 10
        }
        guard length <= maxMessageBytes else { throw WebSocketError.messageTooLarge }
        var mask: [UInt8] = []
        if masked {
            guard bytes.count >= offset + 4 else { return nil }
            mask = Array(bytes[offset..<offset + 4])
            offset += 4
        }
        guard buffer.count >= offset + length else { return nil }

        let start = buffer.startIndex + offset
        var payload = Data(buffer[start..<start + length])
        if masked {
            payload = Data(payload.enumerated().map { $0.element ^ mask[$0.offset % 4] })
        }
        buffer.removeSubrange(buffer.startIndex..<start + length)
        return Frame(fin: bytes[0] & 0x80 != 0, opcode: bytes[0] & 0x0F, payload: payload)
    }

    private mutating func handle(_ frame: Frame) throws -> Output? {
        switch WebSocketOpcode(rawValue: frame.opcode) {
        case .text, .binary:
            guard fragments == nil else { throw WebSocketError.protocolError("new message inside a fragmented one") }
            if frame.fin { return .message(frame.payload) }
            fragments = frame.payload
            return nil
        case .continuation:
            guard var joined = fragments else { throw WebSocketError.protocolError("continuation without a start") }
            joined.append(frame.payload)
            guard joined.count <= maxMessageBytes else { throw WebSocketError.messageTooLarge }
            if frame.fin {
                fragments = nil
                return .message(joined)
            }
            fragments = joined
            return nil
        case .ping:
            return .ping(frame.payload)
        case .pong:
            return nil
        case .close:
            return .close
        case nil:
            throw WebSocketError.protocolError("unknown opcode \(frame.opcode)")
        }
    }
}
