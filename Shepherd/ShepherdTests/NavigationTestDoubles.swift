import Foundation
@testable import Shepherd

final class FakeNavigationHost: NavigationHost {
    var paneExists: (String) -> Bool = { _ in true }
    var terminalReachable = true
    var answersImmediately = true

    private(set) var focusedPanes: [String] = []
    private(set) var terminalActivations = 0
    private var pending: [() -> Void] = []

    func focusPane(of session: SessionIdentity, completion: @escaping (Bool) -> Void) {
        focusedPanes.append(session.paneID)
        let answer = { completion(self.paneExists(session.paneID)) }
        answersImmediately ? answer() : pending.append(answer)
    }

    func answerPending() {
        let answers = pending
        pending = []
        answers.forEach { $0() }
    }

    func activateTerminal(for session: SessionIdentity?, completion: @escaping (Bool) -> Void) {
        terminalActivations += 1
        completion(terminalReachable)
    }
}

final class FakeTerminalApps: TerminalApps {
    var herdrHost: HerdrClientHost?
    var raises = true
    var rexRunning = false

    private(set) var ghosttyActivations = 0
    private(set) var rexRaises = 0

    func herdrClientHost(completion: @escaping @MainActor (HerdrClientHost?) -> Void) {
        completion(herdrHost)
    }

    func activateHerdrTerminalInGhostty(completion: @escaping @MainActor (Bool) -> Void) {
        ghosttyActivations += 1
        completion(raises)
    }

    func rexIsRunning(completion: @escaping @MainActor (Bool) -> Void) {
        completion(rexRunning)
    }

    func raiseRex(completion: @escaping @MainActor (Bool) -> Void) {
        rexRaises += 1
        completion(raises)
    }
}
