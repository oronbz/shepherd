import Foundation
import Testing
@testable import Shepherd

struct HerdrClientHostTests {
    private let ghosttyApp: pid_t = 100
    private let rexApp: pid_t = 200
    private let rexServer: pid_t = 300

    private func process(_ pid: pid_t, _ parent: pid_t, _ name: String, tty: String? = nil, startedAt: TimeInterval = 0) -> LocalProcesses.Process {
        .init(pid: pid, parent: parent, name: name, tty: tty, startedAt: startedAt)
    }

    private var apps: [LocalProcesses.Process] {
        [
            process(ghosttyApp, 1, "ghostty"),
            process(rexApp, 1, "Rex"),
            process(rexServer, 1, "rex"),
        ]
    }

    private func host(_ processes: [LocalProcesses.Process]) -> HerdrClientHost? {
        HerdrClientProcesses.host(
            in: apps + processes, ghosttyPID: ghosttyApp, rexAppPID: rexApp,
            bundleID: { [rexServer] pid in pid == rexServer ? RexApp.serverBundleID : nil }
        )
    }

    @Test func aClientInARexPaneDescendsFromTheRexServerNotRexApp() {
        let found = host([
            process(10, rexServer, "login", tty: "/dev/ttys013"),
            process(11, 10, "zsh", tty: "/dev/ttys013"),
            process(12, 11, "herdr", tty: "/dev/ttys013"),
        ])

        #expect(found == .rex)
    }

    @Test func aClientUnderGhosttyIsHostedByGhostty() {
        let found = host([
            process(10, ghosttyApp, "login", tty: "/dev/ttys000"),
            process(11, 10, "herdr", tty: "/dev/ttys000"),
        ])

        #expect(found == .ghostty)
    }

    @Test func ghosttyWinsWhenBothHostAClient() {
        let found = host([
            process(10, rexServer, "herdr", tty: "/dev/ttys013", startedAt: 1),
            process(11, ghosttyApp, "herdr", tty: "/dev/ttys000", startedAt: 2),
        ])

        #expect(found == .ghostty)
    }

    @Test func aHerdrProcessWithoutATerminalIsNotAClient() {
        let found = host([process(10, rexServer, "herdr")])

        #expect(found == nil)
    }

    @Test func aClientOutsideBothAppsHasNoKnownHost() {
        let found = host([
            process(10, 1, "Terminal"),
            process(11, 10, "herdr", tty: "/dev/ttys004"),
        ])

        #expect(found == nil)
    }
}
