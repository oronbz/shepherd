import Foundation
import Testing
@testable import Shepherd

struct ClickNavigationTests {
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

    private final class Harness {
        let behavior: CompanionBehavior
        let director: CompanionDirector
        let host = FakeNavigationHost()
        let navigator: ClickNavigator
        var outcomes: [NavigationOutcome] = []

        init() throws {
            behavior = CompanionBehavior(catalog: try AnimationCatalog.bundled(.block), startedAt: 0)
            director = CompanionDirector(behavior: behavior, startedAt: 0)
            navigator = ClickNavigator(director: director, host: host)
            navigator.onOutcome = { [unowned self] in outcomes.append($0) }
        }

        func connected(_ records: [SessionRecord], at now: TimeInterval = 0) {
            director.apply(.connected(.herdr, records), at: now)
        }

        func animation(at now: TimeInterval) -> CompanionAnimation {
            behavior.presentation(at: now).animation
        }
    }

    @Test func activityAndHoverNeverNavigate() throws {
        let harness = try Harness()
        harness.connected([.init(identity: claude, status: .working)])

        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 2)
        harness.behavior.setHovering(true, at: 3)
        harness.behavior.setHovering(false, at: 4)

        #expect(harness.host.focusedPanes.isEmpty)
        #expect(harness.host.terminalActivations == 0)
    }

    @Test func clickingGoesToTheWorkingSessionAndBringsItsTerminalForward() throws {
        let harness = try Harness()
        harness.connected([.init(identity: claude, status: .working)])

        harness.navigator.click(at: 1)

        #expect(harness.host.focusedPanes == [claude.paneID])
        #expect(harness.host.terminalActivations == 1)
        #expect(harness.outcomes == [.focusedPane(claude.key)])
    }

    @Test func aSessionNeedingYouWinsOverAWorkingOne() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)

        harness.navigator.click(at: 2)

        #expect(harness.host.focusedPanes == [codex.paneID])
    }

    @Test func theMostRecentlyAskedRemainingQuestionWinsOnceThePinnedOneIsAnswered() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
            .init(identity: sibling, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)
        harness.director.apply(.statusChanged(sibling.key, status: .needsYou), at: 3)
        harness.director.apply(.statusChanged(codex.key, status: .working), at: 4)

        harness.navigator.click(at: 5)

        #expect(harness.host.focusedPanes == [sibling.paneID])
    }

    @Test func clickingTheHopOpensTheSessionThatJustFinished() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 10)

        harness.navigator.click(at: 10.5)

        #expect(harness.host.focusedPanes == [claude.paneID])
    }

    @Test func afterTheHopAnOrdinaryClickGoesToTheMostRecentlyActiveSession() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 10)
        harness.director.apply(.statusChanged(codex.key, status: .ready), at: 11)
        harness.director.apply(.statusChanged(codex.key, status: .working), at: 12)

        harness.navigator.click(at: 20)

        #expect(harness.host.focusedPanes == [codex.paneID])
    }

    @Test func aHopHiddenBehindNeedsYouStillTargetsTheQuestion() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .needsYou),
        ])
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 1)

        harness.navigator.click(at: 1.2)

        #expect(harness.host.focusedPanes == [codex.paneID])
    }

    @Test func twoPanesInOneProjectStayDistinct() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: sibling, status: .working),
        ])
        harness.director.apply(.statusChanged(sibling.key, status: .ready), at: 1)

        harness.navigator.click(at: 1.5)

        #expect(harness.host.focusedPanes == [sibling.paneID])
    }

    @Test func aFinishedSessionThatVanishedDoesNotSendYouElsewhere() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 1)
        harness.director.apply(.sessionRemoved(claude.key), at: 1.2)

        harness.navigator.click(at: 1.5)

        #expect(harness.host.focusedPanes.isEmpty)
        #expect(harness.host.terminalActivations == 1)
        #expect(harness.outcomes == [.activatedHost])
    }

    @Test func aReplacedOccupantIsNotTheSessionThatFinished() throws {
        let harness = try Harness()
        harness.connected([.init(identity: claude, status: .working)])
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 1)
        let replacement = SessionIdentity.herdr(
            paneID: claude.paneID, terminalID: "term_a", workspaceID: "w1",
            tabID: "w1:t1", agent: "claude", agentSession: "sess-z"
        )
        harness.director.apply(.sessionAppeared(.init(identity: replacement, status: .ready)), at: 1.2)

        harness.navigator.click(at: 1.5)

        #expect(harness.host.focusedPanes.isEmpty)
        #expect(harness.outcomes == [.activatedHost])
    }

    @Test func aPaneGoneAtNavigationTimeFallsBackToTheHost() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .ready),
        ])
        harness.host.paneExists = { _ in false }

        harness.navigator.click(at: 1)

        #expect(harness.host.focusedPanes == [claude.paneID])
        #expect(harness.host.terminalActivations == 1)
        #expect(harness.outcomes == [.activatedHost])
    }

    @Test func nothingToShowActivatesTheKnownHost() throws {
        let harness = try Harness()
        harness.connected([])

        harness.navigator.click(at: 1)

        #expect(harness.host.focusedPanes.isEmpty)
        #expect(harness.outcomes == [.activatedHost])
    }

    @Test func withNoReliableTargetHeReactsPlayfullyInstead() throws {
        let harness = try Harness()
        harness.host.terminalReachable = false

        harness.navigator.click(at: 1)

        #expect(harness.outcomes == [.unavailable])
        #expect(harness.animation(at: 1) == .hover)
        #expect(harness.animation(at: 1.5) == .hover)
        #expect(harness.animation(at: 3) == .resting)
    }

    @Test func aSecondClickWhileHerdrIsStillAnsweringIsIgnored() throws {
        let harness = try Harness()
        harness.connected([.init(identity: claude, status: .working)])
        harness.host.answersImmediately = false

        harness.navigator.click(at: 1)
        harness.navigator.click(at: 1.1)
        harness.host.answerPending()

        #expect(harness.host.focusedPanes == [claude.paneID])
        #expect(harness.outcomes == [.focusedPane(claude.key)])

        harness.navigator.click(at: 5)
        harness.host.answerPending()
        #expect(harness.host.focusedPanes == [claude.paneID, claude.paneID])
    }

    @Test func disconnectedHerdrLeavesNoSessionTarget() throws {
        let harness = try Harness()
        harness.connected([.init(identity: claude, status: .working)])
        harness.director.apply(.disconnected(.herdr), at: 1)

        harness.navigator.click(at: 2)

        #expect(harness.host.focusedPanes.isEmpty)
    }

    @Test func aSecondQuestionMidPoseKeepsTheClickOnTheFirst() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)

        harness.navigator.click(at: 3)

        #expect(harness.host.focusedPanes == [codex.paneID])
    }

    @Test func aRepeatedQuestionEventNeitherRetargetsNorWavesAgain() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 3)

        harness.navigator.click(at: 3.1)

        #expect(harness.host.focusedPanes == [codex.paneID])
        #expect(harness.behavior.presentation(at: 3.1).frameID == 2)
    }

    @Test func answeringThePinnedQuestionMovesTheClickToTheNextOne() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)
        harness.director.apply(.statusChanged(codex.key, status: .working), at: 4)

        harness.navigator.click(at: 5)

        #expect(harness.host.focusedPanes == [claude.paneID])
        #expect(harness.animation(at: 5) == .needsYou)
    }

    @Test func aPinnedQuestionWhosePaneClosesMovesToTheRemainingOne() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)
        harness.director.apply(.sessionRemoved(codex.key), at: 4)

        harness.navigator.click(at: 5)

        #expect(harness.host.focusedPanes == [claude.paneID])
    }

    @Test func aPinnedQuestionWhoseOccupantChangesMovesToTheRemainingOne() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 2)
        let replacement = SessionIdentity.herdr(
            paneID: codex.paneID, terminalID: "term_b", workspaceID: "w1",
            tabID: "w1:t1", agent: "codex", agentSession: "sess-z"
        )
        harness.director.apply(.sessionAppeared(.init(identity: replacement, status: .working)), at: 4)

        harness.navigator.click(at: 5)

        #expect(harness.host.focusedPanes == [claude.paneID])
    }

    @Test func aQuestionAskedAfterThePoseEndedIsPinnedAfresh() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.statusChanged(codex.key, status: .working), at: 2)
        harness.director.apply(.statusChanged(claude.key, status: .needsYou), at: 3)
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 4)

        harness.navigator.click(at: 5)

        #expect(harness.host.focusedPanes == [claude.paneID])
    }

    @Test func aReconnectPinsWhateverHerdrNowReportsAsWaiting() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
        ])
        harness.director.apply(.statusChanged(codex.key, status: .needsYou), at: 1)
        harness.director.apply(.disconnected(.herdr), at: 2)
        harness.connected([
            .init(identity: claude, status: .needsYou),
            .init(identity: codex, status: .working),
        ], at: 3)

        harness.navigator.click(at: 4)

        #expect(harness.host.focusedPanes == [claude.paneID])
    }

    @Test func clickingTheLatestOfTwoQuickHopsOpensTheLatestFinishedSession() throws {
        let harness = try Harness()
        harness.connected([
            .init(identity: claude, status: .working),
            .init(identity: codex, status: .working),
            .init(identity: sibling, status: .working),
        ])
        harness.director.apply(.statusChanged(claude.key, status: .ready), at: 1)
        harness.director.apply(.statusChanged(codex.key, status: .ready), at: 1.2)

        harness.navigator.click(at: 1.5)

        #expect(harness.host.focusedPanes == [codex.paneID])
        #expect(harness.animation(at: 1.5) == .finished)
        #expect(harness.animation(at: 6) == .working)
    }

    @Test func aPaneIsFocusedThroughTheMultiplexerThatOwnsIt() throws {
        let herdr = FakeMultiplexerSource(.herdr)
        let rex = FakeMultiplexerSource(.rex)
        let host = MultiplexerNavigationHost(sources: [herdr, rex], terminals: FakeTerminalApps())
        let rexTwin = SessionIdentity(paneID: claude.paneID, agent: "claude", detail: .rex(workspaceID: "ws_1", windowID: "win_1"))
        var outcomes: [Bool] = []

        host.focusPane(of: rexTwin) { outcomes.append($0) }

        #expect(rex.focused == [rexTwin])
        #expect(herdr.focused.isEmpty)
        #expect(outcomes == [true])
    }

    @Test func clickingAHerdrSessionHostedInRexFocusesItsPaneAndRaisesRex() throws {
        let harness = try Harness()
        let herdr = FakeMultiplexerSource(.herdr)
        let terminals = FakeTerminalApps()
        terminals.herdrHost = .rex
        let navigator = ClickNavigator(
            director: harness.director,
            host: MultiplexerNavigationHost(sources: [herdr], terminals: terminals)
        )
        var outcomes: [NavigationOutcome] = []
        navigator.onOutcome = { outcomes.append($0) }
        harness.connected([.init(identity: claude, status: .working)])

        navigator.click(at: 1)

        #expect(herdr.focused == [claude])
        #expect(terminals.rexRaises == 1)
        #expect(terminals.ghosttyActivations == 0)
        #expect(outcomes == [.focusedPane(claude.key)])
    }

    @Test func aHerdrClientHostedInGhosttyBringsItsGhosttyTerminalForward() {
        let terminals = FakeTerminalApps()
        terminals.herdrHost = .ghostty
        let host = MultiplexerNavigationHost(sources: [FakeMultiplexerSource(.herdr)], terminals: terminals)
        var activated: [Bool] = []

        host.activateTerminal(for: claude) { activated.append($0) }

        #expect(terminals.ghosttyActivations == 1)
        #expect(terminals.rexRaises == 0)
        #expect(activated == [true])
    }

    @Test func withNoHerdrClientInAnyKnownTerminalNothingIsRaised() {
        let terminals = FakeTerminalApps()
        let host = MultiplexerNavigationHost(sources: [FakeMultiplexerSource(.herdr)], terminals: terminals)
        var activated: [Bool] = []

        host.activateTerminal(for: nil) { activated.append($0) }

        #expect(terminals.ghosttyActivations == 0)
        #expect(terminals.rexRaises == 0)
        #expect(activated == [false])
    }

    @Test func withNoTargetAndNoHerdrClientARunningRexIsRaised() throws {
        let rig = try MultiplexerRig()
        rig.terminals.herdrHost = nil
        rig.terminals.rexRunning = true

        rig.navigator.click(at: 1)

        #expect(rig.terminals.rexRaises == 1)
        #expect(rig.terminals.ghosttyActivations == 0)
        #expect(rig.outcomes == [.activatedHost])
        #expect(rig.harness.animation(at: 1) != .hover)
    }

    @Test func withNoTargetAHerdrClientInGhosttyStillWinsOverRex() throws {
        let rig = try MultiplexerRig()
        rig.terminals.rexRunning = true

        rig.navigator.click(at: 1)

        #expect(rig.terminals.ghosttyActivations == 1)
        #expect(rig.terminals.rexRaises == 0)
        #expect(rig.outcomes == [.activatedHost])
    }

    @Test func clickingARexSessionFocusesItsBlockAndRaisesRex() throws {
        let rig = try MultiplexerRig()
        rig.rex.goLive([.init(identity: rexClaude, status: .working)])

        rig.navigator.click(at: 1)

        #expect(rig.rex.focused == [rexClaude])
        #expect(rig.terminals.rexRaises == 1)
        #expect(rig.terminals.ghosttyActivations == 0)
        #expect(rig.outcomes == [.focusedPane(rexClaude.key)])
    }

    @Test func aFailedRexFocusStillRaisesRex() throws {
        let rig = try MultiplexerRig()
        rig.rex.goLive([.init(identity: rexClaude, status: .working)])
        rig.rex.focusSucceeds = false

        rig.navigator.click(at: 1)

        #expect(rig.terminals.rexRaises == 1)
        #expect(rig.terminals.ghosttyActivations == 0)
        #expect(rig.outcomes == [.activatedHost])
    }

    @Test func whenRexCannotBeRaisedEitherHeReactsPlayfully() throws {
        let rig = try MultiplexerRig()
        rig.rex.goLive([.init(identity: rexClaude, status: .working)])
        rig.rex.focusSucceeds = false
        rig.terminals.raises = false

        rig.navigator.click(at: 1)

        #expect(rig.outcomes == [.unavailable])
        #expect(rig.harness.animation(at: 1) == .hover)
    }

    @Test func aRexSessionNeedingYouWinsTheClickOverAWorkingHerdrSession() throws {
        let rig = try MultiplexerRig()
        rig.herdr.goLive([.init(identity: claude, status: .working)])
        rig.rex.goLive([.init(identity: rexClaude, status: .working)])
        rig.rex.emit(.statusChanged(rexClaude.key, status: .needsYou))

        rig.navigator.click(at: 2)

        #expect(rig.rex.focused == [rexClaude])
        #expect(rig.herdr.focused.isEmpty)
        #expect(rig.terminals.rexRaises == 1)
        #expect(rig.terminals.ghosttyActivations == 0)
    }

    private let rexClaude = SessionIdentity.rex(
        blockID: "block:01a254d8-42b5-7be2-988c-2cc6cd8bd246", agent: "claude-code",
        workspaceID: "session:01a254d8-42b5-7a7b-9e48-a3267bd91083", windowID: nil
    )

    /// A navigator over the real multiplexer host, with a Herdr client in Ghostty.
    private final class MultiplexerRig {
        let harness: Harness
        let herdr = FakeMultiplexerSource(.herdr)
        let rex = FakeMultiplexerSource(.rex)
        let terminals = FakeTerminalApps()
        let navigator: ClickNavigator
        var outcomes: [NavigationOutcome] = []

        init() throws {
            harness = try Harness()
            terminals.herdrHost = .ghostty
            navigator = ClickNavigator(
                director: harness.director,
                host: MultiplexerNavigationHost(sources: [herdr, rex], terminals: terminals)
            )
            navigator.onOutcome = { [unowned self] in outcomes.append($0) }
            for source in [herdr, rex] {
                source.onEvent = { [unowned harness] in harness.director.apply($0, at: 1) }
            }
        }
    }
}
