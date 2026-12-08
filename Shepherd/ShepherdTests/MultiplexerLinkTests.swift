import Foundation
import Testing
@testable import Shepherd

struct MultiplexerLinkTests {
    private final class Harness {
        let transport = FakeHerdrTransport()
        let scheduler = ManualScheduler()
        let behavior: CompanionBehavior
        let director: CompanionDirector
        let defaults: UserDefaults
        let suite = "shepherd-link-\(UUID().uuidString)"
        var socketPath = "/tmp/herdr.sock"
        var connectRequested = false
        var requestsTaken = 0
        private(set) var rex = FakeMultiplexerSource(.rex)
        private(set) var link: MultiplexerLink!

        init() throws {
            behavior = CompanionBehavior(catalog: try AnimationCatalog.bundled(.block), startedAt: 0)
            director = CompanionDirector(behavior: behavior, startedAt: 0)
            defaults = UserDefaults(suiteName: suite)!
            link = makeLink()
        }

        deinit { defaults.removePersistentDomain(forName: suite) }

        func relaunch() { link = makeLink() }

        private func makeLink() -> MultiplexerLink {
            let connection = HerdrConnection(transport: transport, scheduler: scheduler) { [unowned self] in socketPath }
            rex = FakeMultiplexerSource(.rex)
            for source: MultiplexerSource in [connection, rex] {
                source.onEvent = { [unowned self] event in director.apply(event, at: scheduler.now) }
            }
            return MultiplexerLink(
                sources: [connection, rex],
                preference: ConnectionPreferenceStore(defaults: defaults),
                takeConnectRequest: { [unowned self] in
                    requestsTaken += 1
                    defer { connectRequested = false }
                    return connectRequested
                }
            )
        }

        var animation: CompanionAnimation { behavior.presentation(at: scheduler.now).animation }

        func goLive(agents: [String]) throws {
            let lifecycle = try #require(transport.liveLifecycle)
            lifecycle.acknowledge()
            scheduler.advance(by: HerdrConnection.flushDelay)
            transport.answerSnapshot(with: agents)
        }
    }

    private let working = HerdrFixtures.agent(pane: "w1:p1", terminal: "term_a", status: "working", session: "sess-a", seq: 40)
    private let ready = HerdrFixtures.agent(pane: "w1:p1", terminal: "term_a", status: "idle", session: "sess-a", seq: 41)

    @Test func watchesFromTheFirstLaunch() throws {
        let harness = try Harness()

        harness.link.activate()

        #expect(harness.link.isEnabled)
        try harness.goLive(agents: [working])
        #expect(harness.animation == .working)
    }

    @Test func disconnectingRestsAndOutlivesRetryAndStartupHooks() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [working])

        harness.link.disconnect()

        #expect(harness.animation == .resting)
        #expect(!harness.link.isEnabled)
        harness.scheduler.advance(by: 60)
        #expect(harness.transport.liveLifecycle == nil)

        harness.link.activate()
        #expect(harness.transport.liveLifecycle == nil)
        #expect(harness.animation == .resting)
    }

    @Test func thePluginsConnectActionReconnectsAndShowsCurrentActivityWithoutAHop() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [working])
        harness.link.disconnect()

        harness.connectRequested = true
        harness.link.activate()

        #expect(harness.link.isEnabled)
        try harness.goLive(agents: [ready])
        #expect(harness.animation == .idle)
        #expect(harness.animation != .finished)
    }

    @Test func connectingFromTheMenuRestoresCurrentActivity() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [ready])
        harness.link.disconnect()

        harness.link.connect()

        #expect(harness.link.isEnabled)
        try harness.goLive(agents: [working])
        #expect(harness.animation == .working)
    }

    @Test func aDisconnectIsRememberedAcrossRelaunch() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [working])
        harness.link.disconnect()

        harness.relaunch()
        harness.link.activate()

        #expect(!harness.link.isEnabled)
        #expect(harness.transport.liveLifecycle == nil)
    }

    @Test func aConnectRequestAtLaunchOverridesARememberedDisconnect() throws {
        let harness = try Harness()
        harness.link.activate()
        harness.link.disconnect()

        harness.relaunch()
        harness.connectRequested = true
        harness.link.activate()

        #expect(harness.link.isEnabled)
        #expect(harness.transport.liveLifecycle != nil)
    }

    @Test func reopeningWhileConnectedFollowsTheSocketThePluginNames() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [working])

        harness.socketPath = "/tmp/named/herdr.sock"
        harness.link.activate()

        #expect(harness.transport.liveLifecycle?.socketPath == "/tmp/named/herdr.sock")
        #expect(harness.animation == .resting)
    }

    @Test func connectingTwiceOpensOneConnection() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [working])
        let subscriptions = harness.transport.subscriptions.count

        harness.link.connect()
        harness.link.activate()

        #expect(harness.transport.subscriptions.count == subscriptions)
        #expect(harness.animation == .working)
    }

    private let rexWorking = SessionRecord(
        identity: SessionIdentity(paneID: "blk_1", agent: "claude", detail: .rex(workspaceID: "ws_1", windowID: "win_1")),
        status: .working
    )

    @Test func disconnectingPausesEveryMultiplexerAndConnectingResumesThem() throws {
        let harness = try Harness()
        harness.link.activate()
        try harness.goLive(agents: [ready])
        harness.rex.goLive([rexWorking])
        #expect(harness.animation == .working)

        harness.link.disconnect()

        #expect(!harness.rex.isRunning)
        #expect(harness.transport.liveLifecycle == nil)
        #expect(harness.animation == .resting)

        harness.link.connect()

        #expect(harness.rex.isRunning)
        #expect(harness.transport.liveLifecycle != nil)
    }

    @Test func aStartupHookRefreshesEveryMultiplexer() throws {
        let harness = try Harness()

        harness.link.activate()
        harness.link.activate()

        #expect(harness.rex.refreshes == 2)
        #expect(harness.transport.liveLifecycle != nil)
    }

    @Test func aDisconnectFromHerdrBeforeUpgradingIsKept() throws {
        let harness = try Harness()
        harness.defaults.set(false, forKey: "herdrConnectionEnabled")

        harness.relaunch()
        harness.link.activate()

        #expect(!harness.link.isEnabled)
        #expect(!harness.rex.isRunning)
        #expect(harness.transport.liveLifecycle == nil)
    }

    @Test func connectingAfterUpgradingOutlivesTheOldHerdrDisconnect() throws {
        let harness = try Harness()
        harness.defaults.set(false, forKey: "herdrConnectionEnabled")
        harness.relaunch()

        harness.link.connect()
        harness.relaunch()

        #expect(harness.link.isEnabled)
    }

    @Test func theConnectActionResumesEveryMultiplexerAfterAnOldHerdrDisconnect() throws {
        let harness = try Harness()
        harness.defaults.set(false, forKey: "herdrConnectionEnabled")
        harness.relaunch()

        harness.connectRequested = true
        harness.link.activate()

        #expect(harness.link.isEnabled)
        #expect(harness.rex.isRunning)
        #expect(harness.transport.liveLifecycle != nil)
    }
}
