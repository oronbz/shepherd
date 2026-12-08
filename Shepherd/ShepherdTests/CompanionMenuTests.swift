import AppKit
import Testing
@testable import Shepherd

@MainActor
@Suite(.serialized)
struct CompanionMenuTests {
    private final class Harness {
        let transport = FakeHerdrTransport()
        let scheduler = ManualScheduler()
        let loginItem = FakeLoginItem()
        let behavior: CompanionBehavior
        let director: CompanionDirector
        let defaults: UserDefaults
        let suite = "shepherd-menu-\(UUID().uuidString)"
        let link: MultiplexerLink
        let rex = FakeMultiplexerSource(.rex)
        let menu: CompanionMenuController
        let avatars: AvatarPreferenceStore
        let sparkles: SparklePreferenceStore
        var quits = 0
        var chosenAvatars: [Avatar] = []

        init() throws {
            behavior = CompanionBehavior(catalog: try AnimationCatalog.bundled(.block), startedAt: 0)
            director = CompanionDirector(behavior: behavior, startedAt: 0)
            defaults = UserDefaults(suiteName: suite)!
            let connection = HerdrConnection(transport: transport, scheduler: scheduler) { "/tmp/herdr.sock" }
            link = MultiplexerLink(sources: [connection, rex], preference: ConnectionPreferenceStore(defaults: defaults)) { false }
            avatars = AvatarPreferenceStore(defaults: defaults)
            sparkles = SparklePreferenceStore(defaults: defaults)
            menu = CompanionMenuController(
                link: link,
                avatars: avatars,
                sparkles: sparkles,
                avatarNames: try Avatar.allCases.map { ($0, try AnimationCatalog.bundled($0).name) },
                loginItem: loginItem
            )
            menu.onChooseAvatar = { [unowned self] in chosenAvatars.append($0) }
            connection.onEvent = { [unowned self] event in director.apply(event, at: scheduler.now) }
            menu.onQuit = { [unowned self] in quits += 1 }
            link.activate()
        }

        deinit { defaults.removePersistentDomain(forName: suite) }

        var animation: CompanionAnimation { behavior.presentation(at: scheduler.now).animation }

        var titles: [String] {
            menu.menu.update()
            return menu.menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        }

        func item(_ prefix: String) throws -> NSMenuItem {
            menu.menu.update()
            return try #require(menu.menu.items.first { $0.title.hasPrefix(prefix) })
        }

        func choose(_ prefix: String) throws {
            let item = try self.item(prefix)
            menu.menu.performActionForItem(at: menu.menu.index(of: item))
        }

        func avatarItems() throws -> [NSMenuItem] {
            let submenu = try #require(try item("Avatar").submenu)
            submenu.update()
            return submenu.items
        }

        func chooseAvatar(_ name: String) throws {
            let submenu = try #require(try item("Avatar").submenu)
            let item = try #require(submenu.items.first { $0.title == name })
            submenu.performActionForItem(at: submenu.index(of: item))
        }

        func goLive(agents: [String]) throws {
            let lifecycle = try #require(transport.liveLifecycle)
            lifecycle.acknowledge()
            scheduler.advance(by: HerdrConnection.flushDelay)
            transport.answerSnapshot(with: agents)
        }
    }

    private let working = HerdrFixtures.agent(pane: "w1:p1", terminal: "term_a", status: "working", session: "sess-a", seq: 40)

    @Test func offersOnlyAvatarSparklesConnectionOpenAtLoginAndQuit() throws {
        let harness = try Harness()

        let titles = harness.titles.filter { !$0.contains("development") }

        #expect(titles == ["Avatar", "Sparkles", "Disconnect", "Open at Login", "Quit Shepherd"])
    }

    @Test func sparklesAreOffByDefault() throws {
        let harness = try Harness()

        #expect(try harness.item("Sparkles").state == .off)
        #expect(!harness.sparkles.isEnabled)
    }

    @Test func togglingSparklesIsRemembered() throws {
        let harness = try Harness()

        try harness.choose("Sparkles")
        #expect(try harness.item("Sparkles").state == .on)
        #expect(SparklePreferenceStore(defaults: harness.defaults).isEnabled)

        try harness.choose("Sparkles")
        #expect(try harness.item("Sparkles").state == .off)
        #expect(!SparklePreferenceStore(defaults: harness.defaults).isEnabled)
    }

    @Test func theAvatarMenuListsEveryAvatarAndChecksRamByDefault() throws {
        let harness = try Harness()

        let items = try harness.avatarItems()

        #expect(items.map(\.title) == ["Ram", "Block", "Soft Spark", "Catpuccino", "Unicorn", "Squishy", "Butter Stick", "Boba Buddy", "Gopher"])
        #expect(items.first?.state == .on)
        #expect(items.dropFirst().allSatisfy { $0.state == .off })
    }

    @Test(arguments: [Avatar.softSpark, .bobaBuddy, .gopher])
    func choosingAnAvatarSwapsHimAndIsRemembered(_ avatar: Avatar) throws {
        let harness = try Harness()
        let name = try AnimationCatalog.bundled(avatar).name

        try harness.chooseAvatar(name)

        #expect(harness.chosenAvatars == [avatar])
        #expect(try harness.avatarItems().map(\.state) == Avatar.allCases.map { $0 == avatar ? .on : .off })
        #expect(AvatarPreferenceStore(defaults: harness.defaults).avatar == avatar)
    }

    @Test func disconnectAndConnectSwapPlacesAndPauseEveryMultiplexer() throws {
        let harness = try Harness()
        try harness.goLive(agents: [working])
        #expect(harness.rex.isRunning)

        try harness.choose("Disconnect")
        #expect(harness.animation == .resting)
        #expect(!harness.rex.isRunning)
        #expect(harness.titles.contains("Connect"))
        #expect(!harness.titles.contains("Disconnect"))

        try harness.choose("Connect")
        try harness.goLive(agents: [working])
        #expect(harness.animation == .working)
        #expect(harness.rex.isRunning)
        #expect(harness.titles.contains("Disconnect"))
    }

    @Test(arguments: [LoginItemStatus.notRegistered, .notFound])
    func openAtLoginIsOffWhileHeIsNotALoginItem(_ status: LoginItemStatus) throws {
        let harness = try Harness()
        harness.loginItem.status = status

        let item = try harness.item("Open at Login")

        #expect(item.title == "Open at Login")
        #expect(item.state == .off)
        #expect(harness.loginItem.registrations == 0)
    }

    @Test func turningOpenAtLoginOnRegistersHimAndOffUnregistersHim() throws {
        let harness = try Harness()

        try harness.choose("Open at Login")
        #expect(harness.loginItem.registrations == 1)
        #expect(harness.loginItem.status == .enabled)
        #expect(try harness.item("Open at Login").state == .on)

        try harness.choose("Open at Login")
        #expect(harness.loginItem.unregistrations == 1)
        #expect(harness.loginItem.status == .notRegistered)
        #expect(try harness.item("Open at Login").state == .off)
    }

    @Test func openAtLoginFollowsTheSystemRegistration() throws {
        let harness = try Harness()

        harness.loginItem.status = .enabled
        #expect(try harness.item("Open at Login").state == .on)

        harness.loginItem.status = .notRegistered
        #expect(try harness.item("Open at Login").state == .off)
    }

    @Test func aRegistrationAwaitingApprovalIsShownAsSuchAndOpensSystemSettings() throws {
        let harness = try Harness()
        harness.loginItem.statusAfterRegistering = .requiresApproval

        try harness.choose("Open at Login")

        let item = try harness.item("Open at Login")
        #expect(item.title == "Open at Login (Needs Approval)")
        #expect(item.state == .off)
        #expect(harness.loginItem.settingsOpenings == 1)
    }

    @Test func choosingOpenAtLoginWhileAwaitingApprovalOpensSystemSettings() throws {
        let harness = try Harness()
        harness.loginItem.status = .requiresApproval

        try harness.choose("Open at Login")

        #expect(harness.loginItem.settingsOpenings == 1)
        #expect(harness.loginItem.registrations == 0)
        #expect(harness.loginItem.unregistrations == 0)
    }

    @Test func aRefusedRegistrationLeavesOpenAtLoginOff() throws {
        let harness = try Harness()
        harness.loginItem.refusesChanges = true

        try harness.choose("Open at Login")

        #expect(harness.loginItem.registrations == 1)
        #expect(try harness.item("Open at Login").state == .off)
    }

    @Test func quitAsksTheAppToQuitOnce() throws {
        let harness = try Harness()

        try harness.choose("Quit")

        #expect(harness.quits == 1)
    }
}
