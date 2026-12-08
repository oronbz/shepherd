import Foundation

final class MultiplexerNavigationHost: NavigationHost {
    private let sources: [MultiplexerSource]
    private let terminals: TerminalApps

    init(sources: [MultiplexerSource], terminals: TerminalApps) {
        self.sources = sources
        self.terminals = terminals
    }

    func focusPane(of session: SessionIdentity, completion: @escaping (Bool) -> Void) {
        guard let source = sources.first(where: { $0.multiplexer == session.multiplexer }) else {
            return completion(false)
        }
        source.focusPane(of: session, completion: completion)
    }

    func activateTerminal(for session: SessionIdentity?, completion: @escaping (Bool) -> Void) {
        if session?.multiplexer == .rex { return terminals.raiseRex(completion: completion) }
        terminals.herdrClientHost { [terminals] host in
            switch host {
            case .ghostty: terminals.activateHerdrTerminalInGhostty(completion: completion)
            case .rex: terminals.raiseRex(completion: completion)
            case nil where session == nil: Self.raiseRexIfRunning(terminals, completion: completion)
            case nil: completion(false)
            }
        }
    }

    private static func raiseRexIfRunning(_ terminals: TerminalApps, completion: @escaping (Bool) -> Void) {
        terminals.rexIsRunning { running in
            running ? terminals.raiseRex(completion: completion) : completion(false)
        }
    }
}
