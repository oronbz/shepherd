import AppKit

enum RexApp {
    nonisolated static let bundleID = "com.superlogical.rex"
    nonisolated static let serverBundleID = "com.superlogical.rex.server"

    static func raise(completion: @escaping @MainActor (Bool) -> Void) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL
        guard let url = running ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return completion(false)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { NSLog("Shepherd could not bring Rex forward: \(error)") }
            DispatchQueue.main.async { completion(error == nil) }
        }
    }

    // The Rex server is a launchd job, not an app NSRunningApplication lists.
    nonisolated static func serverIsRunning() -> Bool {
        LocalProcesses.all().contains { $0.name == "rex" && LocalProcesses.bundleID(of: $0.pid) == serverBundleID }
    }
}
