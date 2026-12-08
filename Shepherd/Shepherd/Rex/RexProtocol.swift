import Foundation

enum RexProgramState: Equatable, Sendable {
    case idle
    case working
    case done
    case blocked
    case error
    case unrecognized(String)

    init(_ value: String) {
        switch value {
        case "idle": self = .idle
        case "working": self = .working
        case "done": self = .done
        case "blocked": self = .blocked
        case "error": self = .error
        default: self = .unrecognized(value)
        }
    }

    var sessionStatus: SessionStatus {
        switch self {
        case .working: .working
        case .blocked: .needsYou
        case .idle, .done, .error: .ready
        case .unrecognized: .uncertain
        }
    }
}

/// One program status record of a terminal block. The root record, the
/// agent's overall state, has an empty id; subagents report child records.
struct RexStatusRecord: Equatable, Sendable {
    let id: String
    let state: RexProgramState
    let app: String?

    var isRoot: Bool { id.isEmpty }

    init?(json: Any?, id fallbackID: String? = nil) {
        guard let object = json as? [String: Any], let state = object["state"] as? String else { return nil }
        id = object["id"] as? String ?? fallbackID ?? ""
        self.state = RexProgramState(state)
        app = object["effective_app"] as? String ?? object["app"] as? String
    }

    static func root(in payload: [String: Any]) -> RexStatusRecord? {
        (payload["records"] as? [Any] ?? []).compactMap { RexStatusRecord(json: $0) }.first(where: \.isRoot)
    }
}

struct RexBlock: Equatable, Sendable {
    static let terminalCreator = "com.superlogical.terminal"

    let blockID: String
    let windowID: String?
    let isTerminal: Bool

    init?(json: Any) {
        guard let object = json as? [String: Any], let blockID = object["block_id"] as? String else { return nil }
        self.blockID = blockID
        windowID = object["window_id"] as? String
        isTerminal = object["creator_name"] as? String == Self.terminalCreator
    }

    static func terminals(in payload: [String: Any]) -> [RexBlock] {
        (payload["blocks"] as? [Any] ?? []).compactMap { RexBlock(json: $0) }.filter(\.isTerminal)
    }
}

enum RexWorkspaces {
    static func attached(in payload: [String: Any]) -> [String] {
        (payload["sessions"] as? [[String: Any]] ?? []).compactMap { $0["session_id"] as? String }
    }
}

/// A connected Rex.app on this Mac, from `client.list`.
enum RexAppClient {
    static func first(in payload: [String: Any]) -> String? {
        let clients = payload["clients"] as? [[String: Any]] ?? []
        return clients.first { client in
            (client["info"] as? [String: Any])?["kind"] as? String == "app"
                && client["connection_state"] as? String == "connected"
                && (client["principal"] as? [String: Any])?["transport"] as? String == "unix"
        }?["client_id"] as? String
    }
}

struct RexError: Error, Equatable, Sendable {
    let code: String
    let message: String
}

enum RexEvent: Equatable, Sendable {
    case statusChanged(workspaceID: String, blockID: String, record: RexStatusRecord)
    case statusRemoved(workspaceID: String, blockID: String, ids: [String])
    case blockClosed(workspaceID: String, blockID: String)
    case workspaceDestroyed(workspaceID: String)
    case other

    var blockID: String? {
        switch self {
        case .statusChanged(_, let blockID, _), .statusRemoved(_, let blockID, _), .blockClosed(_, let blockID): blockID
        case .workspaceDestroyed, .other: nil
        }
    }

    init(payload: [String: Any]) {
        let body = payload["payload"] as? [String: Any] ?? [:]
        switch payload["type"] as? String {
        case "session_event":
            self = Self.sessionEvent(body)
        case "session_destroyed":
            guard let workspaceID = (body["session"] as? [String: Any])?["session_id"] as? String else { self = .other; return }
            self = .workspaceDestroyed(workspaceID: workspaceID)
        default:
            self = .other
        }
    }

    private static func sessionEvent(_ body: [String: Any]) -> RexEvent {
        guard let workspaceID = body["session_id"] as? String,
              let event = body["event"] as? [String: Any],
              let payload = event["payload"] as? [String: Any],
              let blockID = payload["block_id"] as? String
        else { return .other }

        switch event["type"] as? String {
        case "block_closed":
            return .blockClosed(workspaceID: workspaceID, blockID: blockID)
        case "block_event":
            let inner = payload["payload"] as? [String: Any] ?? [:]
            switch payload["name"] as? String {
            case "program_status_changed":
                guard let record = RexStatusRecord(json: inner["record"], id: inner["id"] as? String) else { return .other }
                return .statusChanged(workspaceID: workspaceID, blockID: blockID, record: record)
            case "program_status_removed":
                return .statusRemoved(workspaceID: workspaceID, blockID: blockID, ids: inner["ids"] as? [String] ?? [])
            default:
                return .other
            }
        default:
            return .other
        }
    }
}

enum RexMessage {
    case welcome(serverRevision: Int?)
    case response(id: String, seq: Int, payload: [String: Any], error: RexError?)
    case event(seq: Int, RexEvent)
    case other

    init(_ data: Data) {
        guard let frame = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { self = .other; return }
        let seq = frame["seq"] as? Int ?? 0
        switch frame["type"] as? String {
        case "welcome":
            self = .welcome(serverRevision: frame["api_server_revision"] as? Int)
        case "response":
            guard let id = frame["id"] as? String else { self = .other; return }
            let error = (frame["error"] as? [String: Any]).map {
                RexError(code: $0["code"] as? String ?? "unknown", message: $0["message"] as? String ?? "")
            }
            self = .response(id: id, seq: seq, payload: frame["payload"] as? [String: Any] ?? [:], error: error)
        case "event":
            self = .event(seq: seq, RexEvent(payload: frame["payload"] as? [String: Any] ?? [:]))
        default:
            self = .other
        }
    }
}

enum RexRequest {
    case attachAll
    case listBlocks(workspaceID: String)
    case programStatus(workspaceID: String, blockID: String)
    case focusBlock(workspaceID: String, blockID: String)
    case listApps
    case select(appClientID: String, workspaceID: String, windowID: String?)

    static let apiRevision = 37

    static func hello(version: String) -> Data {
        encode(["type": "hello", "api_revision": apiRevision, "client": ["kind": "other", "name": "Shepherd", "version": version]])
    }

    func message(id: String) -> Data {
        let (method, payload): (String, [String: Any]) = switch self {
        case .attachAll: ("session.attach_all", ["event_scope": "all"])
        case .listBlocks(let workspaceID): ("session.list_blocks", ["session_id": workspaceID])
        case .programStatus(let workspaceID, let blockID):
            ("block.method", ["session_id": workspaceID, "block_id": blockID, "method": "program_status"])
        case .focusBlock(let workspaceID, let blockID):
            ("session.focus_block", ["session_id": workspaceID, "block_id": blockID])
        case .listApps: ("client.list", ["kinds": ["app"]])
        case .select(let appClientID, let workspaceID, let windowID):
            ("client.perform", [
                "client_id": appClientID,
                "action": "session.select",
                "args": ["session_id": workspaceID, "window_id": windowID].compactMapValues { $0 },
                "origin": "api",
                "timeout_ms": 3000,
            ])
        }
        return Self.encode(["type": "request", "id": id, "method": method, "payload": payload])
    }

    private static func encode(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }
}

extension SessionIdentity {
    static func rex(blockID: String, agent: String?, workspaceID: String, windowID: String?) -> SessionIdentity {
        SessionIdentity(paneID: blockID, agent: agent, detail: .rex(workspaceID: workspaceID, windowID: windowID))
    }
}
