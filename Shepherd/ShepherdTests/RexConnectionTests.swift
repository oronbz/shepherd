import Foundation
import Testing
@testable import Shepherd

struct RexConnectionTests {
    private final class Harness {
        let transport = FakeRexTransport()
        let scheduler = ManualScheduler()
        let behavior: CompanionBehavior
        let director: CompanionDirector
        let connection: RexConnection
        var events: [ActivityEvent] = []

        init() throws {
            behavior = CompanionBehavior(catalog: try AnimationCatalog.bundled(.block), startedAt: 0)
            director = CompanionDirector(behavior: behavior, startedAt: 0)
            connection = RexConnection(transport: transport, scheduler: scheduler, socketPath: "/tmp/rex/server.sock")
            connection.onEvent = { [unowned self] event in
                events.append(event)
                director.apply(event, at: scheduler.now)
            }
        }

        var animation: CompanionAnimation { behavior.presentation(at: scheduler.now).animation }

        func animation(after delta: TimeInterval) -> CompanionAnimation {
            behavior.presentation(at: scheduler.now + delta).animation
        }

        var channel: FakeRexTransport.Channel { transport.openChannel! }

        /// Connects with one terminal block per entry, all in the shepherd
        /// workspace, each reporting the given program status records.
        func goLive(_ blocks: [String: [String]]) throws {
            connection.start()
            let channel = try #require(transport.openChannel)
            channel.welcome()
            channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace])
            channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: blocks.keys.sorted().map { RexFixtures.terminalBlock($0) })
            for (block, records) in blocks.sorted(by: { $0.key < $1.key }) {
                channel.answerStatus(of: block, records: records)
            }
        }

        func push(_ message: Data) { channel.push(message) }

        func session(_ block: String) throws -> SessionIdentity {
            try #require(director.sessions.first { $0.identity.paneID == block }).identity
        }
    }

    private let blockA = "block:01a254d8-42b5-7be2-988c-2cc6cd8bd246"
    private let blockB = "block:01a250e3-c1d9-7dea-9937-ec6cc3df2c7e"
    private let working = RexFixtures.record("working")
    private let done = RexFixtures.record("done")

    @Test func helloStatesTheRevisionThenAttachesToEveryWorkspaceWithTheFullScope() throws {
        let harness = try Harness()
        harness.connection.start()

        let channel = try #require(harness.transport.openChannel)
        #expect(channel.socketPath == "/tmp/rex/server.sock")
        let hello = try #require(channel.sent.first)
        #expect(hello["type"] as? String == "hello")
        #expect(hello["api_revision"] as? Int == 37)
        #expect((hello["client"] as? [String: Any])?["kind"] as? String == "other")
        #expect((hello["client"] as? [String: Any])?["name"] as? String == "Shepherd")
        #expect(channel.requests.isEmpty)

        channel.welcome()

        #expect(channel.methods == ["session.attach_all"])
        #expect(FakeRexTransport.Channel.payload(channel.requests[0])["event_scope"] as? String == "all")
    }

    @Test func theBaselineReadsTheStatusOfEveryTerminalBlockInEveryWorkspace() throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()

        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace, RexFixtures.otherWorkspace])
        #expect(channel.pending("session.list_blocks").count == 2)

        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA), RexFixtures.browserBlock("block:browser")])
        channel.answerBlocks(of: RexFixtures.otherWorkspace, blocks: [RexFixtures.terminalBlock(blockB, window: nil)])
        let statusRequests = channel.pending("block.method").map { FakeRexTransport.Channel.payload($0) }
        #expect(statusRequests.compactMap { $0["block_id"] as? String }.sorted() == [blockB, blockA].sorted())
        #expect(statusRequests.allSatisfy { $0["method"] as? String == "program_status" })
        #expect(statusRequests.first { $0["block_id"] as? String == blockB }?["session_id"] as? String == RexFixtures.otherWorkspace)

        channel.answerStatus(of: blockA, records: [working])
        #expect(harness.animation == .resting)
        #expect(harness.events.isEmpty)

        channel.answerStatus(of: blockB, records: [])
        #expect(harness.animation == .working)
        #expect(harness.events.count == 1)
        let session = try #require(harness.director.sessions.first)
        #expect(harness.director.sessions.count == 1)
        #expect(session.identity == SessionIdentity(
            paneID: blockA, agent: "claude-code", detail: .rex(workspaceID: RexFixtures.shepherdWorkspace, windowID: RexFixtures.window)
        ))
    }

    @Test func connectingToAgentsThatAreAlreadyReadyNeverHops() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [done], blockB: [RexFixtures.record("error")]])

        #expect(harness.animation == .idle)
        #expect(harness.animation(after: 0.2) == .idle)
    }

    @Test func aWorkspaceWithoutAgentsConnectsAndRests() throws {
        let harness = try Harness()
        harness.connection.start()
        try #require(harness.transport.openChannel).welcome()
        harness.channel.answerAttach(workspaces: [])

        #expect(harness.events == [.connected(.rex, [])])
        #expect(harness.animation == .resting)
    }

    @Test func aLiveCompletionHopsOnceThenIdles() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "done", seq: 4))

        #expect(harness.animation == .finished)
        #expect(harness.animation(after: 3) == .idle)
    }

    @Test func workingIntoErrorHopsLikeDone() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "error", seq: 4))

        #expect(harness.animation == .finished)
    }

    @Test(arguments: ["permission", "question", "auth"])
    func blockedOfAnyKindWavesAndHoldsTheQuestion(kind: String) throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "blocked", kind: kind, seq: 4))
        #expect(harness.animation == .needsYou)
        #expect(harness.animation(after: 30) == .needsYou)

        harness.push(RexFixtures.statusChanged(block: blockA, state: "working", seq: 5))
        #expect(harness.animation == .working)
    }

    @Test func subagentRecordsNeverChangeTheReaction() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working, RexFixtures.record("working", child: "a03fbbf4b51848fd4")]])
        let before = harness.events.count

        harness.push(RexFixtures.statusChanged(block: blockA, child: "a03fbbf4b51848fd4", state: "blocked", kind: "question", seq: 4))
        harness.push(RexFixtures.statusChanged(block: blockA, child: "a03fbbf4b51848fd4", state: "done", seq: 5))
        harness.push(RexFixtures.statusChanged(block: blockA, child: "b1", state: "working", seq: 6))
        harness.push(RexFixtures.statusRemoved(block: blockA, ids: ["a03fbbf4b51848fd4", "b1"], seq: 7))

        #expect(harness.animation == .working)
        #expect(harness.events.count == before)
    }

    @Test func aSubagentStillWorkingDoesNotKeepAFinishedAgentBusy() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [done, RexFixtures.record("working", child: "a03fbbf4b51848fd4")]])

        #expect(harness.animation == .idle)
    }

    @Test func aRemovedRootRecordRemovesTheSessionWithoutCelebrating() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.statusRemoved(block: blockA, ids: [""], reason: "child_exited", seq: 4))
        harness.push(RexFixtures.childExited(block: blockA, seq: 5))

        #expect(harness.animation == .resting)
        #expect(harness.director.sessions.isEmpty)
        #expect(harness.events.last == .sessionRemoved(SessionKey(multiplexer: .rex, paneID: blockA)))
    }

    @Test func aClosedBlockRemovesTheSessionWithoutCelebrating() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working], blockB: [done]])

        harness.push(RexFixtures.blockClosed(block: blockA, seq: 4))

        #expect(harness.animation == .idle)
        #expect(harness.director.sessions.map(\.identity.paneID) == [blockB])
    }

    @Test func aDestroyedWorkspaceRemovesItsSessions() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.workspaceDestroyed(workspace: RexFixtures.shepherdWorkspace, seq: 4))

        #expect(harness.animation == .resting)
        #expect(harness.director.sessions.isEmpty)
    }

    @Test func anAgentStartingInAKnownShellAppearsAndLaterHops() throws {
        let harness = try Harness()
        try harness.goLive([blockA: []])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "working", seq: 4))
        #expect(harness.animation == .working)
        let session = try #require(harness.director.sessions.first)
        #expect(session.identity.detail == .rex(workspaceID: RexFixtures.shepherdWorkspace, windowID: RexFixtures.window))

        harness.push(RexFixtures.statusChanged(block: blockA, state: "idle", seq: 5))
        #expect(harness.animation == .finished)
    }

    @Test func anAgentInABlockCreatedAfterConnectingIsWatched() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [done]])

        harness.push(RexFixtures.statusChanged(block: "block:new", workspace: RexFixtures.otherWorkspace, state: "working", seq: 4))

        #expect(harness.animation == .working)
        let session = try #require(harness.director.sessions.first { $0.identity.paneID == "block:new" })
        #expect(session.identity.detail == .rex(workspaceID: RexFixtures.otherWorkspace, windowID: nil))
    }

    @Test func aDifferentAgentTakingOverTheBlockDoesNotHop() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "done", app: "codex", seq: 4))

        #expect(harness.animation == .idle)
        #expect(harness.director.sessions.first?.identity.agent == "codex")
    }

    @Test func duplicateStatusEventsChangeNothing() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "done", seq: 4))
        harness.scheduler.advance(by: 5)
        harness.push(RexFixtures.statusChanged(block: blockA, state: "done", seq: 5))

        #expect(harness.animation == .idle)
    }

    @Test func anUnrecognisedStateIsUncertainAndNeverHidesASibling() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [RexFixtures.record("sleeping")], blockB: [working]])

        #expect(harness.director.sessions.first { $0.identity.paneID == blockA }?.status == .uncertain)
        #expect(harness.animation == .working)

        harness.push(RexFixtures.statusChanged(block: blockB, state: "done", seq: 4))
        #expect(harness.animation == .finished)
        harness.scheduler.advance(by: 3)
        #expect(harness.animation == .idle)

        harness.push(RexFixtures.statusChanged(block: blockA, state: "done", seq: 5))
        #expect(harness.animation == .idle)
    }

    @Test func eventsAlreadyReflectedInTheBaselineAreNotReplayed() throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.push(RexFixtures.statusChanged(block: blockA, state: "working", seq: 1))
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace], seq: 1)
        channel.push(RexFixtures.statusChanged(block: blockA, state: "done", seq: 2))
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA)], seq: 2)
        channel.answerStatus(of: blockA, records: [done], seq: 2)

        #expect(harness.animation == .idle)
        #expect(harness.animation(after: 0.2) == .idle)
        #expect(harness.events.count == 1)
    }

    @Test func eventsThatFollowTheBaselineAreAppliedAfterIt() throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace])
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA)])
        channel.push(RexFixtures.statusChanged(block: blockA, state: "blocked", kind: "permission", seq: 3))
        channel.answerStatus(of: blockA, records: [working], seq: 2)

        #expect(harness.animation == .needsYou)
    }

    @Test func aBlockThatClosesDuringTheBaselineIsSkipped() throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace, RexFixtures.otherWorkspace])
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA), RexFixtures.terminalBlock(blockB)])
        channel.answer(channel.pending("session.list_blocks")[0]) { RexFixtures.error(id: $0, code: "session_not_found", status: 404) }
        channel.answer(try #require(channel.statusRequest(for: blockB))) { RexFixtures.error(id: $0, code: "not_found", status: 404) }
        channel.answerStatus(of: blockA, records: [working])

        #expect(harness.animation == .working)
        #expect(harness.director.sessions.map(\.identity.paneID) == [blockA])
    }

    @Test func serverNoiseChangesNothing() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        let before = harness.events.count

        harness.push(RexFixtures.clientJoined(seq: 4))
        harness.push(RexFixtures.workspaceViewChanged(seq: 5))
        harness.push(Data("{\"type\":\"surprise\"}".utf8))
        harness.push(Data("not json".utf8))

        #expect(harness.events.count == before)
        #expect(harness.animation == .working)
    }

    @Test func activityNeverAsksRexToFocusOrPerformAnything() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working], blockB: [working]])

        harness.push(RexFixtures.statusChanged(block: blockA, state: "blocked", seq: 4))
        harness.push(RexFixtures.statusChanged(block: blockB, state: "done", seq: 5))
        harness.push(RexFixtures.blockClosed(block: blockB, seq: 6))
        harness.scheduler.advance(by: 5)

        #expect(Set(harness.channel.methods) == ["session.attach_all", "session.list_blocks", "block.method"])
    }

    @Test func losingRexRestsAndReconnectsWithoutReplayingCelebrations() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.channel.drop(WebSocketError.protocolError("server stopped"))
        #expect(harness.animation == .resting)
        #expect(harness.events.last == .disconnected(.rex))
        #expect(harness.transport.openChannel == nil)

        harness.scheduler.advance(by: 1)
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace])
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA)])
        channel.answerStatus(of: blockA, records: [done])

        #expect(harness.animation == .idle)
        #expect(harness.animation(after: 0.5) == .idle)
    }

    @Test func rexNotRunningIsRetriedQuietly() throws {
        let harness = try Harness()
        harness.connection.start()

        try #require(harness.transport.openChannel).drop(WebSocketError.upgradeRefused("no socket"))
        #expect(harness.transport.openChannel == nil)
        harness.scheduler.advance(by: 1)
        #expect(harness.transport.openChannel != nil)

        #expect(harness.events.isEmpty)
        #expect(harness.animation == .resting)
    }

    @Test func retriesBackOffWhileRexIsAway() throws {
        let harness = try Harness()
        harness.connection.start()

        try #require(harness.transport.openChannel).drop(WebSocketError.upgradeRefused("no socket"))
        harness.scheduler.advance(by: 1)
        try #require(harness.transport.openChannel).drop(WebSocketError.upgradeRefused("no socket"))
        harness.scheduler.advance(by: 1.9)
        #expect(harness.transport.openChannel == nil)
        harness.scheduler.advance(by: 0.1)
        try #require(harness.transport.openChannel).drop(WebSocketError.upgradeRefused("no socket"))
        #expect(harness.scheduler.pendingDelays == [4])

        #expect(harness.events.isEmpty)
        #expect(harness.animation == .resting)
    }

    @Test func retriesNeverWaitLongerThanThirtySeconds() throws {
        let harness = try Harness()
        harness.connection.start()

        for _ in 0..<8 {
            try #require(harness.transport.openChannel).drop(nil)
            harness.scheduler.advance(by: 30)
        }
        try #require(harness.transport.openChannel).drop(nil)

        #expect(harness.scheduler.pendingDelays == [30])
    }

    @Test func aSuccessfulBaselineResetsTheBackoff() throws {
        let harness = try Harness()
        harness.connection.start()
        for delay: TimeInterval in [1, 2, 4] {
            try #require(harness.transport.openChannel).drop(nil)
            harness.scheduler.advance(by: delay)
        }
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace])
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA)])
        channel.answerStatus(of: blockA, records: [working])

        channel.drop(nil)

        #expect(harness.scheduler.pendingDelays == [1])
    }

    @Test(arguments: [36, 1, nil] as [Int?])
    func aServerOlderThanTheSupportedRevisionCountsAsNotRunning(_ revision: Int?) throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)

        channel.welcome(serverRevision: revision)

        #expect(channel.isClosed)
        #expect(channel.requests.isEmpty)
        #expect(harness.events.isEmpty)
        #expect(harness.animation == .resting)
        harness.scheduler.advance(by: 1)
        #expect(harness.transport.openChannel != nil)
    }

    @Test func aNewerServerIsWatched() throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)

        channel.welcome(serverRevision: 40)

        #expect(channel.methods == ["session.attach_all"])
    }

    @Test func aRefusedHelloIsRetriedQuietly() throws {
        let harness = try Harness()
        harness.connection.start()

        try #require(harness.transport.openChannel).drop(WebSocketError.protocolError("1002 protocol error"))

        #expect(harness.events.isEmpty)
        harness.scheduler.advance(by: 1)
        #expect(harness.transport.openChannel != nil)
    }

    @Test func anyReplyToTheHelloOtherThanAWelcomeIsARejection() throws {
        for reply in [RexFixtures.errorFrame, RexFixtures.error(id: "hello", code: "bad_request", status: 400)] {
            let harness = try Harness()
            harness.connection.start()
            let channel = try #require(harness.transport.openChannel)

            channel.push(reply)

            #expect(channel.isClosed)
            #expect(channel.requests.isEmpty)
            #expect(harness.events.isEmpty)
            harness.scheduler.advance(by: 1)
            #expect(harness.transport.openChannel != nil)
        }
    }

    @Test func startingRexAfterShepherdIsPickedUpOnItsOwn() throws {
        let harness = try Harness()
        harness.connection.start()
        try #require(harness.transport.openChannel).drop(WebSocketError.upgradeRefused("no socket"))
        harness.scheduler.advance(by: 1)
        try #require(harness.transport.openChannel).drop(WebSocketError.upgradeRefused("no socket"))
        harness.scheduler.advance(by: 2)

        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace])
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA)])
        channel.answerStatus(of: blockA, records: [working])

        #expect(harness.animation == .working)
    }

    @Test func quittingRexLeavesHerdrSessionsDrivingTheReaction() throws {
        let harness = try Harness()
        let herdr = FakeMultiplexerSource(.herdr)
        herdr.onEvent = { [unowned harness] in harness.director.apply($0, at: harness.scheduler.now) }
        let herdrPane = SessionIdentity.herdr(
            paneID: "w1:p1", terminalID: "term_a", workspaceID: "w1", tabID: "w1:t1", agent: "claude", agentSession: "sess-a"
        )
        herdr.goLive([SessionRecord(identity: herdrPane, status: .working)])
        try harness.goLive([blockA: [RexFixtures.record("blocked", kind: "permission")]])
        #expect(harness.animation == .needsYou)

        harness.channel.drop(nil)

        #expect(harness.animation == .working)
        #expect(harness.director.sessions.map(\.identity) == [herdrPane])
        herdr.emit(.statusChanged(herdrPane.key, status: .ready))
        #expect(harness.animation == .finished)
    }

    @Test func aRejectedAttachIsRetriedQuietly() throws {
        let harness = try Harness()
        harness.connection.start()
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()

        channel.answer(channel.pending("session.attach_all")[0]) { RexFixtures.error(id: $0, code: "bad_request", status: 400) }

        #expect(channel.isClosed)
        #expect(harness.events.isEmpty)
        harness.scheduler.advance(by: 1)
        #expect(harness.transport.openChannel != nil)
    }

    @Test func messagesFromTheLostConnectionChangeNothingAfterReconnecting() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        let stale = harness.channel

        stale.drop(nil)
        harness.scheduler.advance(by: 1)
        let channel = try #require(harness.transport.openChannel)
        channel.welcome()
        channel.answerAttach(workspaces: [RexFixtures.shepherdWorkspace])
        channel.answerBlocks(of: RexFixtures.shepherdWorkspace, blocks: [RexFixtures.terminalBlock(blockA)])
        channel.answerStatus(of: blockA, records: [working])
        let eventsBefore = harness.events.count

        stale.push(RexFixtures.statusChanged(block: blockA, state: "done", seq: 9))
        stale.drop(nil)

        #expect(harness.events.count == eventsBefore)
        #expect(harness.animation == .working)
        #expect(harness.transport.openChannel === channel)
    }

    @Test func stoppingGoesQuietAndStaysQuiet() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        let channel = harness.channel

        harness.connection.stop()

        #expect(channel.isClosed)
        #expect(harness.events.last == .disconnected(.rex))
        #expect(harness.animation == .resting)
        harness.scheduler.advance(by: 60)
        #expect(harness.transport.openChannel == nil)
    }

    @Test func stoppingBeforeGoingLiveSaysNothing() throws {
        let harness = try Harness()
        harness.connection.start()

        harness.connection.stop()

        #expect(harness.events.isEmpty)
    }

    @Test func refreshingAStoppedConnectionStartsIt() throws {
        let harness = try Harness()

        harness.connection.refresh()

        #expect(harness.transport.openChannel != nil)
    }

    @Test func refreshingWhileRexIsAwayTriesAtOnce() throws {
        let harness = try Harness()
        harness.connection.start()
        for delay: TimeInterval in [1, 2] {
            try #require(harness.transport.openChannel).drop(nil)
            harness.scheduler.advance(by: delay)
        }
        try #require(harness.transport.openChannel).drop(nil)

        harness.connection.refresh()

        #expect(harness.transport.openChannel != nil)
        #expect(harness.scheduler.pendingDelays.isEmpty)
    }

    @Test func refreshingALiveConnectionChangesNothing() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])

        harness.connection.refresh()

        #expect(harness.transport.channels.count == 1)
        #expect(harness.animation == .working)
    }

    @Test func aRexSessionNeedingYouOutranksAWorkingHerdrSessionAndViceVersa() throws {
        let harness = try Harness()
        let herdr = FakeMultiplexerSource(.herdr)
        herdr.onEvent = { [unowned harness] in harness.director.apply($0, at: harness.scheduler.now) }
        let herdrPane = SessionIdentity.herdr(
            paneID: "w1:p1", terminalID: "term_a", workspaceID: "w1", tabID: "w1:t1", agent: "claude", agentSession: "sess-a"
        )
        herdr.goLive([SessionRecord(identity: herdrPane, status: .working)])
        try harness.goLive([blockA: [working]])
        #expect(harness.animation == .working)

        harness.push(RexFixtures.statusChanged(block: blockA, state: "blocked", kind: "permission", seq: 4))
        #expect(harness.animation == .needsYou)

        harness.push(RexFixtures.statusChanged(block: blockA, state: "working", seq: 5))
        herdr.emit(.statusChanged(herdrPane.key, status: .needsYou))
        #expect(harness.animation == .needsYou)
        #expect(harness.director.clickTarget(at: harness.scheduler.now) == herdrPane)
    }

    @Test func aClickFocusesTheBlockOnTheServerThenAsksRexAppToSelectItsWindow() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: try harness.session(blockA)) { outcomes.append($0) }

        let focus = try #require(harness.channel.pending("session.focus_block").first)
        #expect(FakeRexTransport.Channel.payload(focus)["session_id"] as? String == RexFixtures.shepherdWorkspace)
        #expect(FakeRexTransport.Channel.payload(focus)["block_id"] as? String == blockA)
        harness.channel.answerFocus()

        let list = try #require(harness.channel.pending("client.list").first)
        #expect(FakeRexTransport.Channel.payload(list)["kinds"] as? [String] == ["app"])
        harness.channel.answerClients([RexFixtures.appClient("client:gone", state: "lost"), RexFixtures.appClient()])

        let perform = try #require(harness.channel.pending("client.perform").first)
        let payload = FakeRexTransport.Channel.payload(perform)
        #expect(payload["client_id"] as? String == RexFixtures.appClient)
        #expect(payload["action"] as? String == "session.select")
        let args = try #require(payload["args"] as? [String: Any])
        #expect(args["session_id"] as? String == RexFixtures.shepherdWorkspace)
        #expect(args["window_id"] as? String == RexFixtures.window)
        #expect(outcomes.isEmpty)

        harness.channel.answer(perform) { RexFixtures.performed(id: $0) }

        #expect(outcomes == [true])
    }

    @Test func withRemoteControlOffTheServerFocusStillCounts() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: try harness.session(blockA)) { outcomes.append($0) }
        harness.channel.answerFocus()
        harness.channel.answerClients([RexFixtures.appClient()])
        harness.channel.answer(try #require(harness.channel.pending("client.perform").first)) { RexFixtures.remoteControlOff(id: $0) }

        #expect(outcomes == [true])
    }

    @Test func withRexAppClosedTheServerFocusStillCounts() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: try harness.session(blockA)) { outcomes.append($0) }
        harness.channel.answerFocus()
        harness.channel.answerClients([])

        #expect(outcomes == [true])
        #expect(!harness.channel.methods.contains("client.perform"))
    }

    @Test func aBlockFirstSeenLiveSelectsItsWorkspaceAlone() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [done]])
        harness.push(RexFixtures.statusChanged(block: "block:new", workspace: RexFixtures.otherWorkspace, state: "working", seq: 4))
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: try harness.session("block:new")) { outcomes.append($0) }
        harness.channel.answerFocus()
        harness.channel.answerClients([RexFixtures.appClient()])

        let perform = try #require(harness.channel.pending("client.perform").first)
        let args = try #require(FakeRexTransport.Channel.payload(perform)["args"] as? [String: Any])
        #expect(args["session_id"] as? String == RexFixtures.otherWorkspace)
        #expect(args["window_id"] == nil)
    }

    @Test func aFailedServerFocusFailsTheClickWithoutAskingRexApp() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: try harness.session(blockA)) { outcomes.append($0) }
        harness.channel.answer(try #require(harness.channel.pending("session.focus_block").first)) {
            RexFixtures.error(id: $0, code: "not_found", status: 404)
        }

        #expect(outcomes == [false])
        #expect(!harness.channel.methods.contains("client.list"))
    }

    @Test func losingRexMidClickStillAnswersTheClick() throws {
        let harness = try Harness()
        try harness.goLive([blockA: [working]])
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: try harness.session(blockA)) { outcomes.append($0) }
        harness.channel.drop()
        harness.scheduler.advance(by: RetryBackoff.initialDelay)
        try harness.goLive([blockA: [working]])
        harness.connection.focusPane(of: try harness.session(blockA)) { outcomes.append($0) }
        harness.channel.answerFocus()
        harness.connection.stop()

        #expect(outcomes == [false, true])
    }

    @Test func onlyLiveRexSessionsAreFocusedThroughRex() throws {
        let harness = try Harness()
        let herdrPane = SessionIdentity.herdr(
            paneID: blockA, terminalID: "term_a", workspaceID: "w1", tabID: "w1:t1", agent: "claude", agentSession: "sess-a"
        )
        let rexPane = SessionIdentity.rex(blockID: blockA, agent: "claude-code", workspaceID: RexFixtures.shepherdWorkspace, windowID: nil)
        var outcomes: [Bool] = []

        harness.connection.focusPane(of: rexPane) { outcomes.append($0) }
        try harness.goLive([blockA: [working]])
        harness.connection.focusPane(of: herdrPane) { outcomes.append($0) }

        #expect(outcomes == [false, false])
        #expect(!harness.channel.methods.contains("session.focus_block"))
    }
}
