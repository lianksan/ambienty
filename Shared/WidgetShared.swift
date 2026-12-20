import Foundation
import Security
import AppIntents

/// What the app and its widgets share: the list of mixes and what plays, kept in the App Group, and
/// the intents the widgets' toggles run.
enum SharedConfig {
    /// The App Group of the Mac app and its widgets; on macOS the id starts with the Team ID
    static let macAppGroup = "VYJFY9P3W4.com.liankevich.FocusTimeApp"
    /// Kinds of the widgets, to reload them by name
    static let mixesWidgetKind = "com.liankevich.FocusTimeApp.mixes"
    static let mixControlKind = "com.liankevich.FocusTimeApp.mixControl"
}

struct WidgetMix: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var symbol: String
}

/// The app's state as the widgets see it.
struct WidgetSnapshot: Codable, Equatable {
    var mixes: [WidgetMix]
    /// The mix that is selected: a preset's id, or `WidgetStore.customID`
    var selectedID: String
    var isPlaying: Bool

    static let placeholder = WidgetSnapshot(
        mixes: [WidgetMix(id: WidgetStore.customID, name: "Custom", symbol: "hammer.fill")],
        selectedID: WidgetStore.customID, isPlaying: false)

    func isOn(_ id: String) -> Bool { isPlaying && selectedID == id }
}

/// A widget's toggle on its way to the app.
struct PendingToggle: Codable {
    var id: String
    var on: Bool
    var date: Date
}

/// Kept in the keychain's shared access group, which, unlike an App Group, a free developer account may
/// use. The first group in the entitlement is the default, so items need no explicit group.
enum WidgetStore {
    static let customID = "custom"
    private static let snapshotKey = "widgetSnapshot"
    private static let pendingKey = "widgetPendingToggle"

    #if os(macOS)
    // The app and its widgets share the App Group's container
    private static var folder: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedConfig.macAppGroup)
            ?? URL.applicationSupportDirectory.appendingPathComponent("AmbientyShared")
    }

    private static func load(_ key: String) -> Data? { try? Data(contentsOf: folder.appendingPathComponent(key)) }

    private static func save(_ data: Data?, _ key: String) {
        let url = folder.appendingPathComponent(key)
        guard let data else { try? FileManager.default.removeItem(at: url); return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
    #else
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "ambienty.widgets",
         kSecAttrAccount as String: key]
    }

    private static func load(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    private static func save(_ data: Data?, _ key: String) {
        SecItemDelete(query(key) as CFDictionary)
        guard let data else { return }
        var q = query(key)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
    #endif

    static func read() -> WidgetSnapshot {
        guard let data = load(snapshotKey),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .placeholder }
        return snapshot
    }

    static func write(_ snapshot: WidgetSnapshot) {
        save(try? JSONEncoder().encode(snapshot), snapshotKey)
    }

    /// A toggle that arrived before the app was ready for it; the app takes it up on launch
    static func setPending(id: String, on: Bool) {
        save(try? JSONEncoder().encode(PendingToggle(id: id, on: on, date: .now)), pendingKey)
    }
    /// Tells a running app, from whichever process, that a toggle is waiting
    static let pendingNotification = "com.liankevich.ambienty.pendingToggle"
    static func notifyPending() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(pendingNotification as CFString), nil, nil, true)
    }
    static func takePending() -> PendingToggle? {
        guard let data = load(pendingKey) else { return nil }
        save(nil, pendingKey)
        guard let toggle = try? JSONDecoder().decode(PendingToggle.self, from: data) else { return nil }
        // A pause nobody was running to hear must not silence the app when it is opened later
        return toggle.on || toggle.date.timeIntervalSinceNow > -30 ? toggle : nil
    }
}

/// Entry points the app installs; the intents call them when they run in the app's process.
enum AppHooks {
    /// Plays the mix (true) or pauses it (false)
    nonisolated(unsafe) static var setMix: ((String, Bool) -> Void)?
}

// MARK: - Entity

struct MixEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mix"
    static let defaultQuery = MixQuery()

    var id: String
    var name: String
    var symbol: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }

    init(_ mix: WidgetMix) {
        id = mix.id
        name = mix.name
        symbol = mix.symbol
    }
}

struct MixQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [MixEntity] {
        WidgetStore.read().mixes.filter { identifiers.contains($0.id) }.map(MixEntity.init)
    }

    func suggestedEntities() async throws -> [MixEntity] {
        WidgetStore.read().mixes.map(MixEntity.init)
    }
}

// MARK: - Intents

/// A mix's toggle on a home screen widget or in Control Center.
struct SetMixIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play mix"
    static let isDiscoverable = false

    @Parameter(title: "Mix") var mixID: String
    @Parameter(title: "Playing") var value: Bool

    init() {}
    init(mixID: String) { self.mixID = mixID }
    init(mixID: String, value: Bool) { self.mixID = mixID; self.value = value }

    func perform() async throws -> some IntentResult {
        if let set = AppHooks.setMix {
            set(mixID, value)
        } else {
            // Not in the app's process (as on the Mac): the app picks it up
            if !value {
                // Should the app be gone, the widget still stops claiming that it plays
                var snapshot = WidgetStore.read()
                snapshot.isPlaying = false
                WidgetStore.write(snapshot)
            }
            WidgetStore.setPending(id: mixID, on: value)
            WidgetStore.notifyPending()
        }
        return .result()
    }
}
