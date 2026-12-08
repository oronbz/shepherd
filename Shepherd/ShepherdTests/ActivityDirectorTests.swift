import Foundation
import Testing
@testable import Shepherd

struct ActivityDirectorTests {
    private let claude = SessionIdentity.herdr(
        paneID: "w1:p1", terminalID: "term_a", workspaceID: "w1", tabID: "w1:t1",
        agent: "claude", agentSession: "sess-a"
    )
    private let codex = SessionIdentity.herdr(
        paneID: "w1:p2", terminalID: "term_b", workspaceID: "w1", tabID: "w1:t1",
        agent: "codex", agentSession: "sess-b"
    )
    private let sibling = SessionIdentity.herdr(
        paneID: "w1:p3", terminalID: "term_c", workspaceID: "w1", tabID: "w1:t2",
        agent: "claude", agentSession: "sess-c"
    )

    private func director() throws -> (CompanionDirector, CompanionBehavior) {
        let behavior = CompanionBehavior(catalog: try AnimationCatalog.bundled(.block), startedAt: 0)
        return (CompanionDirector(behavior: behavior, startedAt: 0), behavior)
    }

    @Test func restsUntilHerdrIsReached() throws {
        let (_, behavior) = try director()

        #expect(behavior.presentation(at: 0).animation == .resting)
        #expect(behavior.presentation(at: 30).animation == .resting)
    }

    @Test func restsWhileDisconnected() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .ready)]), at: 0)

        director.apply(.disconnected(.herdr), at: 1)

        #expect(behavior.presentation(at: 1).animation == .resting)
    }

    @Test func aQuietSnapshotIdlesWithoutCelebrating() throws {
        let (director, behavior) = try director()

        director.apply(.connected(.herdr, [.init(identity: claude, status: .ready)]), at: 1)

        #expect(behavior.presentation(at: 1).animation == .idle)
        #expect(behavior.presentation(at: 1.3).animation == .idle)
    }

    @Test func noAgentsMeansRest() throws {
        let (director, behavior) = try director()

        director.apply(.connected(.herdr, []), at: 1)

        #expect(behavior.presentation(at: 1).animation == .resting)
    }

    @Test func aWorkingSessionConcentrates() throws {
        let (director, behavior) = try director()

        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 1)

        #expect(behavior.presentation(at: 1).animation == .working)
    }

    @Test func finishingHopsThenSettlesToIdle() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)

        director.apply(.statusChanged(claude.key, status: .ready), at: 10)

        #expect(behavior.presentation(at: 10).animation == .finished)
        #expect(behavior.presentation(at: 10.5).animation == .finished)
        #expect(behavior.presentation(at: 13).animation == .idle)
    }

    @Test func aDuplicateReadyEventDoesNotHopAgain() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)
        director.apply(.statusChanged(claude.key, status: .ready), at: 10)

        director.apply(.statusChanged(claude.key, status: .ready), at: 20)

        #expect(behavior.presentation(at: 20).animation == .idle)
    }

    @Test func needsYouWavesAndHoldsOverAWorkingSibling() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ]), at: 0)

        director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)

        #expect(behavior.presentation(at: 1).animation == .needsYou)
        #expect(behavior.presentation(at: 60).animation == .needsYou)
        #expect(behavior.presentation(at: 60).frameID == 2)
    }

    @Test func aCompletionDoesNotInterruptAHeldNeedsYou() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .needsYou),
        ]), at: 0)

        director.apply(.statusChanged(claude.key, status: .ready), at: 1)

        #expect(behavior.presentation(at: 1).animation == .needsYou)
        #expect(behavior.presentation(at: 1.5).animation == .needsYou)
    }

    @Test func aCompletionIsAcknowledgedWhileAnotherSessionKeepsWorking() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ]), at: 0)

        director.apply(.statusChanged(claude.key, status: .ready), at: 1)

        #expect(behavior.presentation(at: 1).animation == .finished)
        #expect(behavior.presentation(at: 4).animation == .working)
    }

    @Test func answeringAQuestionReturnsToWorkWithoutAHop() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .needsYou)]), at: 0)

        director.apply(.statusChanged(claude.key, status: .working), at: 1)
        #expect(behavior.presentation(at: 1).animation == .working)

        director.apply(.statusChanged(claude.key, status: .ready), at: 2)
        #expect(behavior.presentation(at: 2).animation == .finished)
    }

    @Test func dismissingAQuestionDoesNotCountAsFinishing() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .needsYou)]), at: 0)

        director.apply(.statusChanged(claude.key, status: .ready), at: 1)

        #expect(behavior.presentation(at: 1).animation == .idle)
    }

    @Test func anUncertainSessionRestsAndNeverCelebrates() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)

        director.apply(.statusChanged(claude.key, status: .uncertain), at: 1)
        #expect(behavior.presentation(at: 1).animation == .resting)

        director.apply(.statusChanged(claude.key, status: .ready), at: 2)
        #expect(behavior.presentation(at: 2).animation == .idle)
    }

    @Test func anUncertainSessionDoesNotHideAWorkingOne() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .uncertain),
        ]), at: 0)

        #expect(behavior.presentation(at: 0).animation == .working)
    }

    @Test func aRemovedWorkingSessionRestsInsteadOfCelebrating() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)

        director.apply(.sessionRemoved(claude.key), at: 1)

        #expect(behavior.presentation(at: 1).animation == .resting)
    }

    @Test func aDisconnectMidWorkIsNotACompletion() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)

        director.apply(.disconnected(.herdr), at: 1)
        #expect(behavior.presentation(at: 1).animation == .resting)

        director.apply(.connected(.herdr, [.init(identity: claude, status: .ready)]), at: 2)
        #expect(behavior.presentation(at: 2).animation == .idle)
    }

    @Test func aReplacedOccupantStartsFresh() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)

        let replacement = SessionIdentity.herdr(
            paneID: claude.paneID, terminalID: "term_a", workspaceID: "w1",
            tabID: "w1:t1", agent: "claude", agentSession: "sess-z"
        )
        director.apply(.sessionAppeared(.init(identity: replacement, status: .ready)), at: 1)

        #expect(behavior.presentation(at: 1).animation == .idle)
    }

    @Test func twoSessionsInOneProjectStayDistinct() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: sibling, status: .working),
        ]), at: 0)

        director.apply(.statusChanged(sibling.key, status: .ready), at: 1)

        #expect(behavior.presentation(at: 1).animation == .finished)
        #expect(behavior.presentation(at: 4).animation == .working)
        #expect(director.sessions.map(\.identity.paneID).sorted() == ["w1:p1", "w1:p3"])
    }

    @Test func hoveringStillWinsOverActivity() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [.init(identity: claude, status: .working)]), at: 0)

        behavior.setHovering(true, at: 1)
        director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)
        #expect(behavior.presentation(at: 2).animation == .hover)

        behavior.setHovering(false, at: 3)
        #expect(behavior.presentation(at: 3).animation == .needsYou)
    }

    @Test func aCompletionHiddenBehindAQuestionIsNotReplayedWhenItIsAnswered() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .needsYou),
        ]), at: 0)
        director.apply(.statusChanged(claude.key, status: .ready), at: 1)

        director.apply(.statusChanged(codex.key, status: .working), at: 2)

        #expect(behavior.presentation(at: 2).animation == .working)
        #expect(behavior.presentation(at: 2.5).animation == .working)
    }

    @Test func aQuestionArrivingMidHopTakesOverWithoutAStaleHopAfterwards() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ]), at: 0)
        director.apply(.statusChanged(claude.key, status: .ready), at: 1)

        director.apply(.statusChanged(codex.key, status: .needsYou), at: 1.5)
        #expect(behavior.presentation(at: 1.5).animation == .needsYou)

        director.apply(.statusChanged(codex.key, status: .working), at: 2)
        #expect(behavior.presentation(at: 2).animation == .working)
        #expect(behavior.presentation(at: 2.5).animation == .working)
    }

    @Test func aReconnectSnapshotResumesTheAggregateWithoutHistoricalHops() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ]), at: 0)
        director.apply(.disconnected(.herdr), at: 1)

        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .ready),
            .init(identity: codex, status: .working),
        ]), at: 2)
        #expect(behavior.presentation(at: 2).animation == .working)
        #expect(behavior.presentation(at: 2.5).animation == .working)

        director.apply(.statusChanged(codex.key, status: .ready), at: 3)
        #expect(behavior.presentation(at: 3).animation == .finished)
    }

    @Test func aSessionThatTurnsUncertainDoesNotHopWhenItSettles() throws {
        let (director, behavior) = try director()
        director.apply(.connected(.herdr, [
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ]), at: 0)

        director.apply(.statusChanged(claude.key, status: .uncertain), at: 1)
        #expect(behavior.presentation(at: 1).animation == .working)

        director.apply(.statusChanged(claude.key, status: .ready), at: 2)
        #expect(behavior.presentation(at: 2).animation == .working)
        #expect(behavior.presentation(at: 2.5).animation == .working)
    }

    private let rexClaude = SessionIdentity(
        paneID: "blk_1", agent: "claude", detail: .rex(workspaceID: "ws_1", windowID: "win_1")
    )
    private let rexTwin = SessionIdentity(
        paneID: "w1:p1", agent: "claude", detail: .rex(workspaceID: "ws_1", windowID: "win_2")
    )

    private final class TwoMultiplexers {
        let behavior: CompanionBehavior
        let director: CompanionDirector
        let herdr = FakeMultiplexerSource(.herdr)
        let rex = FakeMultiplexerSource(.rex)
        var now: TimeInterval = 0

        init() throws {
            behavior = CompanionBehavior(catalog: try AnimationCatalog.bundled(.block), startedAt: 0)
            director = CompanionDirector(behavior: behavior, startedAt: 0)
            for source in [herdr, rex] {
                source.onEvent = { [unowned self] in director.apply($0, at: now) }
            }
        }

        func animation(at time: TimeInterval) -> CompanionAnimation {
            behavior.presentation(at: time).animation
        }
    }

    @Test func aQuestionInOneMultiplexerWavesOverWorkInTheOther() throws {
        let both = try TwoMultiplexers()

        both.herdr.goLive([.init(identity: claude, status: .working)])
        both.rex.goLive([.init(identity: rexClaude, status: .needsYou)])

        #expect(both.animation(at: 0) == .needsYou)
    }

    @Test func losingOneMultiplexerKeepsTheOthersSessions() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .working)])
        both.rex.goLive([.init(identity: rexClaude, status: .needsYou)])

        both.now = 1
        both.rex.stop()

        #expect(both.animation(at: 1) == .working)
        #expect(both.director.sessions.map(\.identity) == [claude])
    }

    @Test func restsOnlyOnceNoMultiplexerIsConnected() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .ready)])
        both.rex.goLive([.init(identity: rexClaude, status: .ready)])

        both.now = 1
        both.herdr.stop()
        #expect(both.animation(at: 1) == .idle)

        both.now = 2
        both.rex.stop()
        #expect(both.animation(at: 2) == .resting)
    }

    @Test func aConnectedMultiplexerWithNoSessionsStillRests() throws {
        let both = try TwoMultiplexers()

        both.rex.goLive([])

        #expect(both.animation(at: 0) == .resting)
    }

    @Test func oneMultiplexersBaselineLeavesTheOthersSessionsAlone() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .working)])
        both.rex.goLive([.init(identity: rexClaude, status: .working)])

        both.now = 1
        both.herdr.goLive([.init(identity: claude, status: .ready)])

        #expect(both.animation(at: 1) == .working)
        #expect(both.animation(at: 1.3) == .working)
        #expect(Set(both.director.sessions.map(\.identity.key)) == [claude.key, rexClaude.key])
    }

    @Test func aHopInOneMultiplexerWhileTheOtherKeepsWorking() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .working)])
        both.rex.goLive([.init(identity: rexClaude, status: .working)])

        both.now = 1
        both.rex.emit(.statusChanged(rexClaude.key, status: .ready))

        #expect(both.animation(at: 1) == .finished)
        #expect(both.animation(at: 4) == .working)
    }

    @Test func theWaitingSessionWinsTheClickWhicheverMultiplexerItIsIn() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .ready)])
        both.rex.goLive([.init(identity: rexClaude, status: .working)])

        both.now = 1
        both.rex.emit(.statusChanged(rexClaude.key, status: .needsYou))
        both.now = 2
        both.herdr.emit(.statusChanged(claude.key, status: .working))

        #expect(both.director.clickTarget(at: 3) == rexClaude)
    }

    @Test func anOrdinaryClickGoesToTheMostRecentlyActiveSessionAcrossMultiplexers() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .working)])
        both.rex.goLive([.init(identity: rexClaude, status: .working)])

        both.now = 10
        both.rex.emit(.statusChanged(rexClaude.key, status: .ready))
        both.now = 11
        both.herdr.emit(.statusChanged(claude.key, status: .ready))

        #expect(both.director.clickTarget(at: 20) == claude)
    }

    @Test func theSamePaneInTwoMultiplexersIsTwoSessions() throws {
        let both = try TwoMultiplexers()
        both.herdr.goLive([.init(identity: claude, status: .working)])
        both.rex.goLive([.init(identity: rexTwin, status: .working)])

        both.now = 1
        both.rex.emit(.statusChanged(rexTwin.key, status: .ready))
        #expect(both.animation(at: 1) == .finished)
        #expect(both.animation(at: 4) == .working)
        #expect(both.director.sessions.count == 2)

        both.now = 5
        both.herdr.emit(.sessionRemoved(claude.key))
        #expect(both.animation(at: 5) == .idle)
        #expect(both.director.sessions.map(\.identity) == [rexTwin])
    }
}
