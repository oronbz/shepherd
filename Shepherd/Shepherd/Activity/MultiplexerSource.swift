import Foundation

/// One multiplexer Shepherd watches. A source connects on its own while its
/// multiplexer runs, reconnects quietly when it comes back, and reports what
/// it sees as activity events tagged with its multiplexer.
protocol MultiplexerSource: AnyObject {
    var multiplexer: Multiplexer { get }
    var onEvent: ((ActivityEvent) -> Void)? { get set }

    func start()
    func stop()
    /// Starts a stopped source, and makes a running one pick up a changed
    /// location or reconnect.
    func refresh()
    /// Answers false when the multiplexer no longer has that session's pane,
    /// rather than focusing anything else.
    func focusPane(of session: SessionIdentity, completion: @escaping (Bool) -> Void)
}
