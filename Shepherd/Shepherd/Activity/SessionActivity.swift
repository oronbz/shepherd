import Foundation

enum Multiplexer: String, Hashable, Sendable {
    case herdr
    case rex
}

/// A pane handle is only unique within its multiplexer.
struct SessionKey: Hashable, Sendable {
    let multiplexer: Multiplexer
    let paneID: String
}

/// What navigation needs, beyond the pane handle, to validate a target in
/// its multiplexer before focusing it rather than guessing between sessions
/// that share a project or title.
enum SessionDetail: Equatable, Sendable {
    case herdr(terminalID: String, workspaceID: String, tabID: String, agentSession: String?)
    case rex(workspaceID: String, windowID: String?)
}

struct SessionIdentity: Equatable, Sendable {
    let paneID: String
    let agent: String?
    let detail: SessionDetail

    var multiplexer: Multiplexer {
        switch detail {
        case .herdr: .herdr
        case .rex: .rex
        }
    }

    var key: SessionKey { SessionKey(multiplexer: multiplexer, paneID: paneID) }
}

enum SessionStatus: Equatable, Sendable {
    case working
    case needsYou
    case ready
    case uncertain
}

struct SessionRecord: Equatable, Sendable {
    let identity: SessionIdentity
    var status: SessionStatus
}

enum ActivityEvent: Equatable, Sendable {
    /// A multiplexer's baseline: it replaces only that multiplexer's sessions.
    case connected(Multiplexer, [SessionRecord])
    case sessionAppeared(SessionRecord)
    case statusChanged(SessionKey, status: SessionStatus)
    case sessionRemoved(SessionKey)
    case disconnected(Multiplexer)
}
