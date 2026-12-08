import Foundation

/// A WebSocket to the Rex server's control endpoint. Messages sent before the
/// upgrade completes are queued. Closing it does not report a close.
protocol RexChannel: AnyObject {
    func send(_ message: Data)
    func close()
}

/// Callbacks are delivered on the main actor; a failed connect or upgrade
/// arrives as `onClose` with an error.
protocol RexTransport: AnyObject {
    func open(
        socketPath: String,
        onMessage: @escaping @MainActor (Data) -> Void,
        onClose: @escaping @MainActor (Error?) -> Void
    ) -> RexChannel
}

final class RexSocketTransport: RexTransport {
    nonisolated static let controlPath = "/api/control"
    nonisolated static let subprotocol = "rex.control.v1"

    func open(
        socketPath: String,
        onMessage: @escaping @MainActor (Data) -> Void,
        onClose: @escaping @MainActor (Error?) -> Void
    ) -> RexChannel {
        let socket = RexWebSocket(socketPath: socketPath, onMessage: onMessage, onClose: onClose)
        socket.start()
        return socket
    }
}

/// A WebSocket client over a plain BSD Unix socket, for the same reason as
/// `HerdrLineStream`: endpoint security tools break Network.framework flows to
/// local sockets. All state is touched only on the main queue.
nonisolated final class RexWebSocket: RexChannel, @unchecked Sendable {
    private let socketPath: String
    private let onMessage: @MainActor (Data) -> Void
    private let onClose: @MainActor (Error?) -> Void
    private let key = WebSocketHandshake.randomKey()
    private var descriptor: Int32 = -1
    private var reader: DispatchSourceRead?
    private var handshake = Data()
    private var upgraded = false
    private var queued: [Data] = []
    private var decoder = WebSocketDecoder()
    private var closed = false

    init(
        socketPath: String,
        onMessage: @escaping @MainActor (Data) -> Void,
        onClose: @escaping @MainActor (Error?) -> Void
    ) {
        self.socketPath = socketPath
        self.onMessage = onMessage
        self.onClose = onClose
    }

    func start() {
        do {
            descriptor = try UnixSocket.connect(to: socketPath)
            try UnixSocket.write(
                WebSocketHandshake.request(path: RexSocketTransport.controlPath, key: key, subprotocol: RexSocketTransport.subprotocol),
                to: descriptor
            )
        } catch {
            DispatchQueue.main.async { self.finish(error) }
            return
        }

        let reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        reader.setEventHandler { [weak self] in self?.read() }
        let descriptor = descriptor
        reader.setCancelHandler { Darwin.close(descriptor) }
        reader.resume()
        self.reader = reader
    }

    func send(_ message: Data) {
        guard !closed else { return }
        guard upgraded else { return queued.append(message) }
        write(.text, message)
    }

    func close() {
        if upgraded, !closed { write(.close, Data([0x03, 0xE8])) }
        finish(nil, notify: false)
    }

    private func write(_ opcode: WebSocketOpcode, _ payload: Data) {
        do {
            try UnixSocket.write(WebSocketFrame.encode(opcode, payload: payload, maskKey: WebSocketFrame.randomMaskKey()), to: descriptor)
        } catch {
            finish(error)
        }
    }

    private func read() {
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        let count = Darwin.read(descriptor, &chunk, chunk.count)
        if count > 0 {
            consume(Data(chunk[..<count]))
        } else if count == 0 {
            finish(nil)
        } else if errno != EAGAIN, errno != EINTR {
            finish(UnixSocket.posixError())
        }
    }

    private func consume(_ bytes: Data) {
        do {
            var frames = bytes
            if !upgraded {
                handshake.append(bytes)
                guard let leftover = try WebSocketHandshake.parseResponse(handshake, key: key, subprotocol: RexSocketTransport.subprotocol) else {
                    return
                }
                handshake = Data()
                upgraded = true
                queued.forEach { write(.text, $0) }
                queued = []
                frames = leftover
            }
            for output in try decoder.feed(frames) {
                guard !closed else { return }
                switch output {
                case .message(let message):
                    let onMessage = onMessage
                    MainActor.assumeIsolated { onMessage(message) }
                case .ping(let payload):
                    write(.pong, payload)
                case .close:
                    return finish(nil)
                }
            }
        } catch {
            finish(error)
        }
    }

    private func finish(_ error: Error?, notify: Bool = true) {
        guard !closed else { return }
        closed = true
        queued = []
        if let reader {
            reader.cancel()
        } else if descriptor >= 0 {
            Darwin.close(descriptor)
        }
        descriptor = -1
        guard notify else { return }
        let onClose = onClose
        MainActor.assumeIsolated { onClose(error) }
    }
}
