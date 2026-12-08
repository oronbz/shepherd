import Foundation
@testable import Shepherd

final class FakeLoginItem: LoginItemService {
    struct Refused: Error {}

    var status: LoginItemStatus = .notRegistered
    var statusAfterRegistering: LoginItemStatus = .enabled
    var refusesChanges = false
    private(set) var registrations = 0
    private(set) var unregistrations = 0
    private(set) var settingsOpenings = 0

    func register() throws {
        registrations += 1
        if refusesChanges { throw Refused() }
        status = statusAfterRegistering
    }

    func unregister() throws {
        unregistrations += 1
        if refusesChanges { throw Refused() }
        status = .notRegistered
    }

    func openSystemSettings() {
        settingsOpenings += 1
    }
}
