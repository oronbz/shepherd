import AppKit

nonisolated enum HerdrClientHost: Equatable {
    case ghostty
    case rex
}

protocol TerminalApps: AnyObject {
    func herdrClientHost(completion: @escaping @MainActor (HerdrClientHost?) -> Void)
    func activateHerdrTerminalInGhostty(completion: @escaping @MainActor (Bool) -> Void)
    func rexIsRunning(completion: @escaping @MainActor (Bool) -> Void)
    func raiseRex(completion: @escaping @MainActor (Bool) -> Void)
}

final class SystemTerminalApps: TerminalApps {
    private let ghostty = GhosttyHost()
    private let queue = DispatchQueue(label: "com.oronbz.Shepherd.terminal-apps")

    func herdrClientHost(completion: @escaping @MainActor (HerdrClientHost?) -> Void) {
        let ghosttyPID = Self.pid(of: GhosttyHost.bundleID)
        let rexAppPID = Self.pid(of: RexApp.bundleID)
        queue.async {
            let host = HerdrClientProcesses.host(ghosttyPID: ghosttyPID, rexAppPID: rexAppPID)
            DispatchQueue.main.async { completion(host) }
        }
    }

    func activateHerdrTerminalInGhostty(completion: @escaping @MainActor (Bool) -> Void) {
        ghostty.activateHerdrTerminal(completion: completion)
    }

    func rexIsRunning(completion: @escaping @MainActor (Bool) -> Void) {
        guard Self.pid(of: RexApp.bundleID) == nil else { return completion(true) }
        queue.async {
            let running = RexApp.serverIsRunning()
            DispatchQueue.main.async { completion(running) }
        }
    }

    func raiseRex(completion: @escaping @MainActor (Bool) -> Void) {
        RexApp.raise(completion: completion)
    }

    private static func pid(of bundleID: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }
}
