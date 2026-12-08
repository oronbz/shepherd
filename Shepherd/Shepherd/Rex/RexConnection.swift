import Foundation

/// Watches the local Rex server, where each terminal block's root program
/// status record is one session.
final class RexConnection: MultiplexerSource {
    let multiplexer = Multiplexer.rex
    var onEvent: ((ActivityEvent) -> Void)?

    private enum Pending {
        case attach
        case listBlocks(workspaceID: String)
        case programStatus(workspaceID: String, block: RexBlock)
        case focus(Focus)
        case findApp(Focus)
        case select(Focus)
    }

    private struct Placement {
        let workspaceID: String
        let windowID: String?
    }

    private struct Focus {
        let placement: Placement
        let completion: (Bool) -> Void
    }

    private let transport: RexTransport
    private let scheduler: DelayScheduler
    private let socketPath: String
    private let version: String

    private var channel: RexChannel?
    private var running = false
    private var welcomed = false
    private var live = false
    private var pending: [String: Pending] = [:]
    private var placements: [String: Placement] = [:]
    private var known: [String: SessionRecord] = [:]
    private var baseline: [String: SessionRecord] = [:]
    private var reflectedThrough: [String: Int] = [:]
    private var attachSeq = 0
    private var buffered: [(seq: Int, event: RexEvent)] = []
    private var retry: ScheduledWork?
    private var backoff = RetryBackoff()
    private var nextRequestID = 0

    init(
        transport: RexTransport,
        scheduler: DelayScheduler,
        socketPath: String = RexConnection.defaultSocketPath,
        version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    ) {
        self.transport = transport
        self.scheduler = scheduler
        self.socketPath = socketPath
        self.version = version
    }

    static var defaultSocketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/rex/server.sock").path(percentEncoded: false)
    }

    func start() {
        guard !running else { return }
        running = true
        backoff.reset()
        connect()
    }

    func stop() {
        running = false
        drop()
    }

    func refresh() {
        guard running else { return start() }
        if channel == nil { connect() }
    }

    // Rex.app refuses the select unless its Remote Control setting is on.
    func focusPane(of session: SessionIdentity, completion: @escaping (Bool) -> Void) {
        guard live, case .rex(let workspaceID, let windowID) = session.detail else { return completion(false) }
        let blockID = session.paneID
        let placement = Placement(workspaceID: workspaceID, windowID: windowID ?? placements[blockID]?.windowID)
        send(.focusBlock(workspaceID: workspaceID, blockID: blockID), expecting: .focus(Focus(placement: placement, completion: completion)))
    }

    private func connect() {
        guard running, channel == nil else { return }
        retry?.cancel()
        retry = nil
        var opened: RexChannel?
        opened = transport.open(
            socketPath: socketPath,
            onMessage: { [weak self] message in
                guard let self, let opened, opened === channel else { return }
                receive(RexMessage(message))
            },
            onClose: { [weak self] _ in
                guard let self, let opened, opened === channel else { return }
                fail()
            }
        )
        channel = opened
        opened?.send(RexRequest.hello(version: version))
    }

    private func receive(_ message: RexMessage) {
        guard welcomed else { return greet(message) }
        switch message {
        case .response(let id, let seq, let payload, let error):
            guard let request = pending.removeValue(forKey: id) else { return }
            answer(request, seq: seq, payload: payload, error: error)
        case .event(let seq, let event):
            if live {
                apply(event)
            } else {
                buffered.append((seq, event))
            }
        case .welcome, .other:
            break
        }
    }

    private func greet(_ message: RexMessage) {
        guard case .welcome(let serverRevision) = message else {
            NSLog("Rex answered Shepherd's hello without a welcome")
            return fail()
        }
        guard let serverRevision, serverRevision >= RexRequest.apiRevision else {
            NSLog("Shepherd needs Rex control API revision %d; the server offers %@", RexRequest.apiRevision, serverRevision.map(String.init) ?? "none")
            return fail()
        }
        welcomed = true
        send(.attachAll, expecting: .attach)
    }

    private func answer(_ request: Pending, seq: Int, payload: [String: Any], error: RexError?) {
        switch request {
        case .attach:
            guard error == nil else {
                NSLog("Shepherd could not attach to Rex: %@", error?.message ?? "")
                return fail()
            }
            attachSeq = seq
            for workspaceID in RexWorkspaces.attached(in: payload) {
                send(.listBlocks(workspaceID: workspaceID), expecting: .listBlocks(workspaceID: workspaceID))
            }

        case .listBlocks(let workspaceID):
            for block in RexBlock.terminals(in: payload) {
                placements[block.blockID] = Placement(workspaceID: workspaceID, windowID: block.windowID)
                send(
                    .programStatus(workspaceID: workspaceID, blockID: block.blockID),
                    expecting: .programStatus(workspaceID: workspaceID, block: block)
                )
            }

        case .programStatus(let workspaceID, let block):
            reflectedThrough[block.blockID] = seq
            if let root = RexStatusRecord.root(in: payload) {
                baseline[block.blockID] = record(for: root, blockID: block.blockID, workspaceID: workspaceID)
            }

        case .focus(let focus):
            guard error == nil else { return focus.completion(false) }
            send(.listApps, expecting: .findApp(focus))

        case .findApp(let focus):
            guard let app = RexAppClient.first(in: payload) else { return focus.completion(true) }
            send(
                .select(appClientID: app, workspaceID: focus.placement.workspaceID, windowID: focus.placement.windowID),
                expecting: .select(focus)
            )

        case .select(let focus):
            if let error, error.code != "refused" { NSLog("Rex.app did not select the workspace: %@", error.message) }
            focus.completion(true)
        }
        if pending.isEmpty, !live { goLive() }
    }

    private func goLive() {
        live = true
        backoff.reset()
        known = baseline
        baseline = [:]
        onEvent?(.connected(multiplexer, known.values.sorted { $0.identity.paneID < $1.identity.paneID }))
        let replay = buffered
        buffered = []
        for (seq, event) in replay where seq > (event.blockID.flatMap { reflectedThrough[$0] } ?? attachSeq) {
            apply(event)
        }
    }

    private func apply(_ event: RexEvent) {
        switch event {
        case .statusChanged(let workspaceID, let blockID, let status):
            guard status.isRoot else { return }
            let incoming = record(for: status, blockID: blockID, workspaceID: workspaceID)
            if let existing = known[blockID], existing.identity.agent == incoming.identity.agent {
                guard existing.status != incoming.status else { return }
                known[blockID]?.status = incoming.status
                onEvent?(.statusChanged(incoming.identity.key, status: incoming.status))
            } else {
                known[blockID] = incoming
                onEvent?(.sessionAppeared(incoming))
            }

        case .statusRemoved(_, let blockID, let ids):
            if ids.contains("") { forget(blockID) }

        case .blockClosed(_, let blockID):
            placements.removeValue(forKey: blockID)
            forget(blockID)

        case .workspaceDestroyed(let workspaceID):
            for (blockID, record) in known where record.identity.detail.rexWorkspaceID == workspaceID {
                forget(blockID)
            }
            placements = placements.filter { $0.value.workspaceID != workspaceID }

        case .other:
            break
        }
    }

    private func forget(_ blockID: String) {
        guard let record = known.removeValue(forKey: blockID) else { return }
        onEvent?(.sessionRemoved(record.identity.key))
    }

    private func record(for status: RexStatusRecord, blockID: String, workspaceID: String) -> SessionRecord {
        SessionRecord(
            identity: .rex(blockID: blockID, agent: status.app, workspaceID: workspaceID, windowID: placements[blockID]?.windowID),
            status: status.state.sessionStatus
        )
    }

    private func send(_ request: RexRequest, expecting answer: Pending) {
        nextRequestID += 1
        let id = "shepherd-\(nextRequestID)"
        pending[id] = answer
        channel?.send(request.message(id: id))
    }

    private func fail() {
        guard running else { return }
        drop()
        retry = scheduler.schedule(after: backoff.nextDelay()) { [weak self] in
            self?.retry = nil
            self?.connect()
        }
    }

    private func drop() {
        let wasLive = live
        let interrupted = pending.values
        retry?.cancel()
        retry = nil
        channel?.close()
        channel = nil
        welcomed = false
        live = false
        pending = [:]
        placements = [:]
        known = [:]
        baseline = [:]
        reflectedThrough = [:]
        buffered = []
        attachSeq = 0
        for request in interrupted {
            switch request {
            case .focus(let focus): focus.completion(false)
            case .findApp(let focus), .select(let focus): focus.completion(true)
            case .attach, .listBlocks, .programStatus: break
            }
        }
        if wasLive { onEvent?(.disconnected(multiplexer)) }
    }
}

private extension SessionDetail {
    var rexWorkspaceID: String? {
        guard case .rex(let workspaceID, _) = self else { return nil }
        return workspaceID
    }
}
