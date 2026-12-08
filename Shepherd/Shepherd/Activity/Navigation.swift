import Foundation

/// A multiplexer's inner pane focus and the activation of the app hosting it
/// are separate operations with separate failure modes, so they are
/// requested separately.
protocol NavigationHost: AnyObject {
    func focusPane(of session: SessionIdentity, completion: @escaping (Bool) -> Void)
    func activateTerminal(for session: SessionIdentity?, completion: @escaping (Bool) -> Void)
}

enum NavigationOutcome: Equatable {
    case focusedPane(SessionKey)
    case activatedHost
    case unavailable
}

final class ClickNavigator {
    var onOutcome: ((NavigationOutcome) -> Void)?

    private let director: CompanionDirector
    private let host: NavigationHost
    private var navigating = false

    init(director: CompanionDirector, host: NavigationHost) {
        self.director = director
        self.host = host
    }

    func click(at now: TimeInterval) {
        guard !navigating else { return }
        navigating = true
        guard let target = director.clickTarget(at: now) else { return activateHost(for: nil, at: now) }

        host.focusPane(of: target) { [weak self] focused in
            guard let self else { return }
            guard focused else { return activateHost(for: target, at: now) }
            host.activateTerminal(for: target) { [weak self] _ in
                self?.finish(.focusedPane(target.key))
            }
        }
    }

    private func activateHost(for target: SessionIdentity?, at now: TimeInterval) {
        host.activateTerminal(for: target) { [weak self] activated in
            guard let self else { return }
            if !activated { director.reactPlayfully(at: now) }
            finish(activated ? .activatedHost : .unavailable)
        }
    }

    private func finish(_ outcome: NavigationOutcome) {
        navigating = false
        onOutcome?(outcome)
    }
}
