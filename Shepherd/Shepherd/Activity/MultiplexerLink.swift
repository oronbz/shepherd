import Foundation

/// Remembers whether the owner wants Shepherd watching multiplexers. Off
/// survives automatic retry, plugin startup hooks and relaunches; only the
/// menu or the plugin's explicit Connect action turns it back on.
final class ConnectionPreferenceStore {
    private static let key = "connectionEnabled"
    private static let herdrKey = "herdrConnectionEnabled"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: Self.key) == nil, let herdr = defaults.object(forKey: Self.herdrKey) as? Bool {
            defaults.set(herdr, forKey: Self.key)
        }
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.key) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.key) }
    }
}

final class MultiplexerLink {
    private let sources: [MultiplexerSource]
    private let preference: ConnectionPreferenceStore
    private let takeConnectRequest: () -> Bool

    init(
        sources: [MultiplexerSource],
        preference: ConnectionPreferenceStore = ConnectionPreferenceStore(),
        takeConnectRequest: @escaping () -> Bool
    ) {
        self.sources = sources
        self.preference = preference
        self.takeConnectRequest = takeConnectRequest
    }

    var isEnabled: Bool { preference.isEnabled }

    /// Launch and every plugin reopen: a startup hook only refreshes
    /// connections the owner still wants; the Connect action's marker
    /// overrides a disconnect.
    func activate() {
        if takeConnectRequest() {
            connect()
        } else if preference.isEnabled {
            sources.forEach { $0.refresh() }
        }
    }

    func connect() {
        preference.isEnabled = true
        sources.forEach { $0.refresh() }
    }

    func disconnect() {
        preference.isEnabled = false
        sources.forEach { $0.stop() }
    }
}
