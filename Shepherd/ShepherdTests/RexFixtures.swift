import Foundation

enum RexFixtures {
    static let shepherdWorkspace = "session:01a254d8-42b5-7a7b-9e48-a3267bd91083"
    static let otherWorkspace = "session:01a250e3-c1d9-7be2-b5eb-219e5aa86a19"
    static let window = "window:01a254d8-42d8-7138-b96a-3776950fcd8d"

    static let upgradeResponse = """
    HTTP/1.1 101 Switching Protocols\r
    Connection: Upgrade\r
    Sec-Websocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r
    Sec-Websocket-Protocol: rex.control.v1\r
    Upgrade: websocket\r
    Date: Tue, 08 Dec 2026 09:41:05 GMT\r
    \r

    """

    static let welcome = """
    {"type":"welcome","protocol":"rex.control.v1","limits":{"max_message_bytes":1048576},"client":{"id":"client:01a25507-36ef-760a-9e33-24532522c882","reconnect_token":"reconnect-token"},"api_revision":37,"api_server_revision":37}
    """

    /// A welcome from a server of the given control API revision; nil omits it.
    static func welcome(serverRevision: Int?) -> Data {
        let revision = serverRevision.map { ",\"api_server_revision\":\($0)" } ?? ""
        return Data("{\"type\":\"welcome\",\"protocol\":\"rex.control.v1\",\"limits\":{\"max_message_bytes\":1048576},\"client\":{\"id\":\"client:01a25507-36ef-760a-9e33-24532522c882\"}\(revision)}".utf8)
    }

    static func attachResponse(id: String, workspaces: [String], seq: Int = 0) -> Data {
        let list = workspaces.map { "{\"session_id\":\"\($0)\",\"label\":\"shepherd\"}" }.joined(separator: ",")
        return Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"payload\":{\"sessions\":[\(list)]}}".utf8)
    }

    static func terminalBlock(_ block: String, window: String? = RexFixtures.window) -> String {
        let placement = window.map { "\"placement\":\"placed\",\"window_id\":\"\($0)\"," } ?? "\"placement\":\"detached\","
        return """
        {"block_id":"\(block)","label":"shell","creator_name":"com.superlogical.terminal","flavor":"com.superlogical.terminal.shell","host_id":"55294be8-3b8f-4b39-9ac3-2b2b1d4f7d0e",\(placement)"layer_id":"layer:01a254d8-42d8-7148-82d3-1f212a6212b8","owner":"client:01a254ca-5b69-7d6d-8d83-b089a9dc46ea"}
        """
    }

    static func browserBlock(_ block: String) -> String {
        """
        {"block_id":"\(block)","label":"docs","creator_name":"com.superlogical.browser","flavor":"com.superlogical.browser.page","placement":"placed","window_id":"\(window)"}
        """
    }

    static func listBlocksResponse(id: String, blocks: [String], seq: Int = 0) -> Data {
        Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"payload\":{\"blocks\":[\(blocks.joined(separator: ","))]}}".utf8)
    }

    static func record(_ state: String, child: String? = nil, app: String = "claude-code", kind: String? = nil) -> String {
        let idField = child.map { "\"id\":\"\($0)\",\"title\":\"Gather Rex wire protocol notes\"," } ?? ""
        let kindField = kind.map { "\"kind\":\"\($0)\"," } ?? ""
        return """
        {\(idField)"state":"\(state)",\(kindField)"app":"\(app)","effective_app":"\(app)","updated_at":"2026-12-08T11:37:27.031164+02:00","owner":{"pid":98428,"name":"2.1.339"}}
        """
    }

    static func programStatusResponse(id: String, records: [String], seq: Int = 0) -> Data {
        Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"payload\":{\"records\":[\(records.joined(separator: ","))]}}".utf8)
    }

    static func error(id: String, code: String, status: Int, seq: Int = 0) -> Data {
        Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"error\":{\"code\":\"\(code)\",\"message\":\"block not found\",\"status\":\(status)}}".utf8)
    }

    static let errorFrame = Data(#"{"type":"error","error":{"code":"bad_request","message":"invalid hello","status":400}}"#.utf8)

    static let appClient = "client:01a254ca-5b69-7d6d-8d83-b089a9dc46ea"

    static func focusResponse(id: String, seq: Int = 0) -> Data {
        Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"payload\":{\"revision\":25}}".utf8)
    }

    static func appClient(_ clientID: String = appClient, state: String = "connected") -> String {
        """
        {"client_id":"\(clientID)","info":{"kind":"app","platform":"macos","name":"Rex","version":"1.0.1-preview.1","label":"TLV-L9P9XDQV4"},"principal":{"kind":"peer","transport":"unix","display":"uid 501","uid":501,"gid":20,"pid":69445},"connected_at":"2026-12-08T10:34:37.54588+02:00","connection_state":"\(state)","session_ids":["\(shepherdWorkspace)"]}
        """
    }

    static func clientListResponse(id: String, clients: [String], seq: Int = 0) -> Data {
        Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"payload\":{\"clients\":[\(clients.joined(separator: ","))]}}".utf8)
    }

    static func remoteControlOff(id: String, seq: Int = 0) -> Data {
        Data("""
        {"type":"response","id":"\(id)","seq":\(seq),"error":{"code":"refused","message":"Rex.app is not accepting actions. Turn on Remote Control in its Settings under General.","status":403}}
        """.utf8)
    }

    static func performed(id: String, by clientID: String = appClient, seq: Int = 0) -> Data {
        Data("{\"type\":\"response\",\"id\":\"\(id)\",\"seq\":\(seq),\"payload\":{\"performed_by\":\"\(clientID)\"}}".utf8)
    }

    static func statusChanged(
        block: String, workspace: String = shepherdWorkspace, child: String? = nil, state: String,
        app: String = "claude-code", kind: String? = nil, seq: Int
    ) -> Data {
        blockEvent(block: block, workspace: workspace, name: "program_status_changed", seq: seq, payload: """
        {"id":"\(child ?? "")","record":\(record(state, child: child, app: app, kind: kind)),"reason":"report"}
        """)
    }

    static func statusRemoved(block: String, workspace: String = shepherdWorkspace, ids: [String], reason: String = "clear", seq: Int) -> Data {
        let list = ids.map { "\"\($0)\"" }.joined(separator: ",")
        return blockEvent(block: block, workspace: workspace, name: "program_status_removed", seq: seq,
                          payload: "{\"ids\":[\(list)],\"reason\":\"\(reason)\"}")
    }

    static func childExited(block: String, workspace: String = shepherdWorkspace, seq: Int) -> Data {
        blockEvent(block: block, workspace: workspace, name: "child_exited", seq: seq, payload: "{\"exit_code\":0}")
    }

    static func blockClosed(block: String, workspace: String = shepherdWorkspace, seq: Int) -> Data {
        sessionEvent(workspace: workspace, seq: seq, event: """
        {"type":"block_closed","payload":{"block_id":"\(block)","creator_name":"com.superlogical.terminal","flavor":"com.superlogical.terminal.shell","label":"rex-probe","reason":"exit"}}
        """)
    }

    static func workspaceViewChanged(workspace: String = shepherdWorkspace, seq: Int) -> Data {
        sessionEvent(workspace: workspace, seq: seq, event: "{\"type\":\"session_view_changed\",\"payload\":{\"revision\":23}}")
    }

    static func workspaceDestroyed(workspace: String, seq: Int) -> Data {
        Data("""
        {"type":"event","seq":\(seq),"payload":{"type":"session_destroyed","payload":{"session":{"session_id":"\(workspace)","label":"shepherd"}}}}
        """.utf8)
    }

    static func clientJoined(seq: Int) -> Data {
        Data("""
        {"type":"event","seq":\(seq),"payload":{"type":"client_joined","payload":{"client":{"client_id":"client:01a254ca-5b69-7d6d-8d83-b089a9dc46ea","info":{"kind":"cli","name":"rex","version":"1.0.2-preview.1"}}}}}
        """.utf8)
    }

    private static func blockEvent(block: String, workspace: String, name: String, seq: Int, payload: String) -> Data {
        sessionEvent(workspace: workspace, seq: seq, event: """
        {"type":"block_event","payload":{"block_id":"\(block)","creator_name":"com.superlogical.terminal","name":"\(name)","payload":\(payload)}}
        """)
    }

    private static func sessionEvent(workspace: String, seq: Int, event: String) -> Data {
        Data("""
        {"type":"event","seq":\(seq),"payload":{"type":"session_event","payload":{"session_id":"\(workspace)","event":\(event)}}}
        """.utf8)
    }
}
