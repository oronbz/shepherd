import Foundation
@testable import Shepherd

final class FakeRexTransport: RexTransport {
    final class Channel: RexChannel {
        let socketPath: String
        let onMessage: @MainActor (Data) -> Void
        let onClose: @MainActor (Error?) -> Void
        private(set) var sent: [[String: Any]] = []
        private(set) var isClosed = false

        init(socketPath: String, onMessage: @escaping @MainActor (Data) -> Void, onClose: @escaping @MainActor (Error?) -> Void) {
            self.socketPath = socketPath
            self.onMessage = onMessage
            self.onClose = onClose
        }

        func send(_ message: Data) {
            sent.append(try! JSONSerialization.jsonObject(with: message) as! [String: Any])
        }

        func close() { isClosed = true }

        func push(_ message: Data) { onMessage(message) }
        func welcome() { onMessage(Data(RexFixtures.welcome.utf8)) }
        func welcome(serverRevision: Int?) { onMessage(RexFixtures.welcome(serverRevision: serverRevision)) }
        func drop(_ error: Error? = nil) { onClose(error) }

        var requests: [[String: Any]] { sent.filter { $0["type"] as? String == "request" } }
        var methods: [String] { requests.compactMap { $0["method"] as? String } }

        private(set) var answered: Set<String> = []
        var pending: [[String: Any]] { requests.filter { !answered.contains($0["id"] as! String) } }

        func pending(_ method: String) -> [[String: Any]] {
            pending.filter { $0["method"] as? String == method }
        }

        func answer(_ request: [String: Any], with response: (String) -> Data) {
            let id = request["id"] as! String
            answered.insert(id)
            onMessage(response(id))
        }

        func answerAttach(workspaces: [String], seq: Int = 0) {
            answer(pending("session.attach_all")[0]) { RexFixtures.attachResponse(id: $0, workspaces: workspaces, seq: seq) }
        }

        func answerBlocks(of workspace: String, blocks: [String], seq: Int = 0) {
            let request = pending("session.list_blocks").first { Self.payload($0)["session_id"] as? String == workspace }!
            answer(request) { RexFixtures.listBlocksResponse(id: $0, blocks: blocks, seq: seq) }
        }

        func answerStatus(of block: String, records: [String], seq: Int = 0) {
            answer(statusRequest(for: block)!) { RexFixtures.programStatusResponse(id: $0, records: records, seq: seq) }
        }

        func answerFocus() {
            answer(pending("session.focus_block")[0]) { RexFixtures.focusResponse(id: $0) }
        }

        func answerClients(_ clients: [String]) {
            answer(pending("client.list")[0]) { RexFixtures.clientListResponse(id: $0, clients: clients) }
        }

        func statusRequest(for block: String) -> [String: Any]? {
            pending("block.method").first { Self.payload($0)["block_id"] as? String == block }
        }

        static func payload(_ request: [String: Any]) -> [String: Any] {
            request["payload"] as? [String: Any] ?? [:]
        }
    }

    private(set) var channels: [Channel] = []

    var channel: Channel? { channels.last }
    var openChannel: Channel? { channels.last { !$0.isClosed } }

    func open(socketPath: String, onMessage: @escaping @MainActor (Data) -> Void, onClose: @escaping @MainActor (Error?) -> Void) -> RexChannel {
        let channel = Channel(socketPath: socketPath, onMessage: onMessage, onClose: onClose)
        channels.append(channel)
        return channel
    }
}
