import Foundation
@testable import Shepherd

final class FakeMultiplexerSource: MultiplexerSource {
    let multiplexer: Multiplexer
    var onEvent: ((ActivityEvent) -> Void)?

    var focusSucceeds = true

    private(set) var isRunning = false
    private(set) var refreshes = 0
    private(set) var focused: [SessionIdentity] = []
    private var live = false

    init(_ multiplexer: Multiplexer) {
        self.multiplexer = multiplexer
    }

    func start() { isRunning = true }

    func stop() {
        isRunning = false
        guard live else { return }
        live = false
        onEvent?(.disconnected(multiplexer))
    }

    func refresh() {
        refreshes += 1
        isRunning = true
    }

    func focusPane(of session: SessionIdentity, completion: @escaping (Bool) -> Void) {
        focused.append(session)
        completion(focusSucceeds)
    }

    func goLive(_ records: [SessionRecord]) {
        live = true
        onEvent?(.connected(multiplexer, records))
    }

    func emit(_ event: ActivityEvent) {
        onEvent?(event)
    }
}
