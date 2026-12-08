import AppKit
import Carbon

/// Brings the Ghostty terminal hosting a Herdr client forward. The client is
/// found by process ancestry under Ghostty, never by directory or title, and
/// its terminal by the foreground pid and tty Ghostty's AppleScript dictionary
/// exposes. AppleScript runs on its own queue so a permission dialog never
/// freezes the animation; a refusal is remembered so macOS is not asked twice.
final class GhosttyHost {
    nonisolated static let bundleID = "com.mitchellh.ghostty"

    private let queue = DispatchQueue(label: "com.oronbz.Shepherd.ghostty")
    private nonisolated(unsafe) var automationRefused = false

    func activateHerdrTerminal(completion: @escaping @MainActor (Bool) -> Void) {
        guard let ghostty = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first else {
            return completion(false)
        }
        let ghosttyPID = ghostty.processIdentifier
        queue.async { [self] in
            let clients = HerdrClientProcesses.hosted(by: ghosttyPID)
            guard !clients.isEmpty else {
                return DispatchQueue.main.async { completion(false) }
            }
            let focused = focusTerminal(hosting: clients)
            DispatchQueue.main.async {
                if !focused || !ghostty.isActive { Self.bringForward(ghostty) }
                completion(true)
            }
        }
    }

    /// Launching an already running app is how `open -a` activates it, and
    /// unlike `activate(options:)` it is honoured from a non-activating panel.
    private static func bringForward(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            _ = app.activate(options: [])
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { NSLog("Shepherd could not bring Ghostty forward: \(error)") }
        }
    }

    private nonisolated func focusTerminal(hosting clients: [HerdrClientProcesses.Client]) -> Bool {
        guard !automationRefused else { return false }
        switch GhosttyScripting.permission() {
        case noErr:
            break
        case OSStatus(errAEEventNotPermitted):
            automationRefused = true
            NSLog("Shepherd has no Automation permission for Ghostty; activating the app instead")
            return false
        case let status:
            NSLog("Shepherd could not check Automation permission for Ghostty: \(status)")
            return false
        }
        guard let terminals = GhosttyScripting.terminals() else { return false }
        let pids = Set(clients.map(\.pid))
        let ttys = Set(clients.compactMap(\.tty))
        guard let match = terminals.first(where: { pids.contains($0.pid) || ttys.contains($0.tty) }) else {
            NSLog("Shepherd found no Ghostty terminal hosting a Herdr client among \(terminals.count)")
            return false
        }
        let focused = GhosttyScripting.focus(terminalID: match.id)
        #if DEBUG
        NSLog("Shepherd Ghostty terminal \(match.id) (pid \(match.pid), \(match.tty)) focused: \(focused)")
        #endif
        return focused
    }
}

nonisolated enum GhosttyScripting {
    struct Terminal {
        let id: String
        let pid: pid_t
        let tty: String
    }

    static func permission() -> OSStatus {
        guard let target = NSAppleEventDescriptor(bundleIdentifier: GhosttyHost.bundleID).aeDesc else {
            return OSStatus(procNotFound)
        }
        let wildcard = AEEventClass(bitPattern: 0x2A2A2A2A)
        return AEDeterminePermissionToAutomateTarget(target, wildcard, AEEventID(wildcard), true)
    }

    static func terminals() -> [Terminal]? {
        let source = """
        tell application id "\(GhosttyHost.bundleID)"
            return {id of every terminal, pid of every terminal, tty of every terminal}
        end tell
        """
        guard let result = run(source), result.numberOfItems == 3,
              let ids = result.atIndex(1), let pids = result.atIndex(2), let ttys = result.atIndex(3)
        else { return nil }
        guard ids.numberOfItems > 0 else { return [] }
        return (1...ids.numberOfItems).compactMap { index in
            guard let id = ids.atIndex(index)?.stringValue,
                  let pid = pids.atIndex(index)?.int32Value,
                  let tty = ttys.atIndex(index)?.stringValue
            else { return nil }
            return Terminal(id: id, pid: pid, tty: tty)
        }
    }

    static func focus(terminalID: String) -> Bool {
        let escaped = terminalID.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application id "\(GhosttyHost.bundleID)"
            focus terminal id "\(escaped)"
        end tell
        """
        return run(source) != nil
    }

    private static func run(_ source: String) -> NSAppleEventDescriptor? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            NSLog("Shepherd could not talk to Ghostty: \(error)")
            return nil
        }
        return result
    }
}

nonisolated enum HerdrClientProcesses {
    struct Client {
        let pid: pid_t
        let tty: String?
    }

    /// Oldest first: an attached client outlives any `herdr` CLI call that
    /// briefly runs in another Ghostty shell.
    static func hosted(by hostPID: pid_t) -> [Client] {
        let processes = LocalProcesses.all()
        let parents = LocalProcesses.parentTable(processes)
        return clients(in: processes)
            .filter { LocalProcesses.ancestors(of: $0.pid, parents: parents).contains(hostPID) }
            .map { Client(pid: $0.pid, tty: $0.tty) }
    }

    static func host(ghosttyPID: pid_t?, rexAppPID: pid_t?) -> HerdrClientHost? {
        host(in: LocalProcesses.all(), ghosttyPID: ghosttyPID, rexAppPID: rexAppPID, bundleID: LocalProcesses.bundleID(of:))
    }

    // A Rex pane runs under the Rex server, a launchd job outside Rex.app.
    static func host(
        in processes: [LocalProcesses.Process], ghosttyPID: pid_t?, rexAppPID: pid_t?, bundleID: (pid_t) -> String?
    ) -> HerdrClientHost? {
        let parents = LocalProcesses.parentTable(processes)
        var host: HerdrClientHost?
        for client in clients(in: processes) {
            for ancestor in LocalProcesses.ancestors(of: client.pid, parents: parents) {
                if ancestor == ghosttyPID { return .ghostty }
                if ancestor == rexAppPID || bundleID(ancestor) == RexApp.serverBundleID {
                    host = .rex
                    break
                }
            }
        }
        return host
    }

    private static func clients(in processes: [LocalProcesses.Process]) -> [LocalProcesses.Process] {
        processes
            .filter { $0.name == "herdr" && $0.tty != nil }
            .sorted { $0.startedAt < $1.startedAt }
    }
}
