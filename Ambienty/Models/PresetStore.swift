import Foundation

/// A saved mix: which sounds play and how loud.
struct Preset: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    /// SF Symbol shown above the name; nil for presets saved before icons existed
    var icon: String?
    /// Sound id → volume (older presets used sound names, which still resolve)
    var volumes: [String: Float]
    /// Set while the preset sits in the archive; archived presets are hidden from the picker
    var archivedAt: Date?

    /// Sounds of the preset in a stable order, skipping ones that no longer exist.
    var sounds: [(sound: Sound, volume: Float)] {
        allSounds.compactMap { sound in (volumes[sound.id] ?? volumes[sound.name]).map { (sound, $0) } }
    }

    /// Icon to show, falling back for presets without one
    var symbol: String { icon ?? Self.defaultIcon }

    static let defaultIcon = "sparkles"
    /// Fixed icon of the user's own mix (Custom), which is not a saved preset
    static let customIcon = "hammer.fill"

    /// Icons to pick from, grouped as the picker shows them: places, weather and moods that
    /// suit a mix of ambient sound. The starter presets' icons and the default are among them
    static let iconSections: [(title: String, icons: [String])] = [
        ("Nature", ["tree.fill", "leaf.fill", "mountain.2.fill", "tent.fill", "flame.fill"]),
        ("Animals", ["bird.fill", "ladybug.fill", "fish.fill"]),
        ("Weather", ["cloud.rain.fill", "cloud.bolt.rain.fill", "cloud.fog.fill", "snowflake", "wind", "sun.max.fill",
                     "sunrise.fill", "sunset.fill", "moon.fill", "moon.stars.fill"]),
        ("Water", ["drop.fill", "water.waves", "bubbles.and.sparkles.fill", "sailboat.fill", "beach.umbrella.fill"]),
        ("Places & travel", ["house.fill", "bed.double.fill", "fireplace.fill", "cup.and.saucer.fill", "books.vertical.fill",
                             "building.2.fill", "tram.fill", "airplane"]),
        ("Focus", ["book.fill", "laptopcomputer", "brain.head.profile", "lightbulb.fill", "target", "hourglass"]),
        ("Calm & mood", ["figure.mind.and.body", "zzz", "heart.fill", "star.fill", "sparkles", "infinity"]),
        ("Music", ["headphones", "music.note", "waveform", "pianokeys", "opticaldisc.fill"])
    ]

    /// What VoiceOver calls an icon in the picker
    static func iconName(_ icon: String) -> String { iconNames[icon] ?? icon }
    private static let iconNames = [
        "tree.fill": "Tree", "leaf.fill": "Leaf", "mountain.2.fill": "Mountains", "tent.fill": "Tent",
        "flame.fill": "Flame", "bird.fill": "Bird", "ladybug.fill": "Ladybug", "fish.fill": "Fish",
        "cloud.rain.fill": "Rain", "cloud.bolt.rain.fill": "Thunderstorm", "cloud.fog.fill": "Fog",
        "snowflake": "Snowflake", "wind": "Wind", "sun.max.fill": "Sun", "sunrise.fill": "Sunrise",
        "sunset.fill": "Sunset", "moon.fill": "Moon", "moon.stars.fill": "Moon and stars",
        "drop.fill": "Drop", "water.waves": "Waves", "bubbles.and.sparkles.fill": "Bubbles",
        "sailboat.fill": "Sailboat", "beach.umbrella.fill": "Beach umbrella", "house.fill": "House",
        "bed.double.fill": "Bed", "fireplace.fill": "Fireplace", "cup.and.saucer.fill": "Cup",
        "books.vertical.fill": "Books", "building.2.fill": "City", "tram.fill": "Tram",
        "airplane": "Airplane", "book.fill": "Open book", "laptopcomputer": "Laptop",
        "brain.head.profile": "Mind", "lightbulb.fill": "Light bulb", "target": "Target",
        "hourglass": "Hourglass", "figure.mind.and.body": "Meditation", "zzz": "Sleep", "heart.fill": "Heart",
        "star.fill": "Star", "sparkles": "Sparkles", "infinity": "Infinity", "headphones": "Headphones",
        "music.note": "Music note", "waveform": "Sound wave", "pianokeys": "Piano",
        "opticaldisc.fill": "Record"
    ]
}

/// Saved presets, persisted in UserDefaults.
final class PresetStore: ObservableObject {
    @Published private var all: [Preset] {
        didSet { persist() }
    }

    /// Presets available in the picker
    var presets: [Preset] { all.filter { $0.archivedAt == nil } }
    /// Archived presets, most recently archived first
    var archived: [Preset] {
        all.filter { $0.archivedAt != nil }.sorted { $0.archivedAt! > $1.archivedAt! }
    }

    private let key = "presets"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Preset].self, from: data) {
            all = saved.map(Self.migrated)
        } else {
            all = Self.starters
        }
    }

    /// Moves volumes stored under an old sound id to its current one, keeping the louder of two
    private static func migrated(_ preset: Preset) -> Preset {
        var preset = preset
        for (old, new) in legacySoundIDs {
            guard let volume = preset.volumes.removeValue(forKey: old) else { continue }
            preset.volumes[new] = max(volume, preset.volumes[new] ?? 0)
        }
        return preset
    }

    @discardableResult
    func add(name: String, volumes: [String: Float]) -> Preset {
        let preset = Preset(name: name, volumes: volumes)
        all.append(preset)
        return preset
    }

    /// Stores the preset's new mix; edits to a playing preset apply right away.
    func update(_ preset: Preset, volumes: [String: Float]) {
        guard let index = all.firstIndex(where: { $0.id == preset.id }), all[index].volumes != volumes else { return }
        all[index].volumes = volumes
    }

    func rename(_ preset: Preset, to name: String) {
        guard let index = all.firstIndex(where: { $0.id == preset.id }) else { return }
        all[index].name = name
    }

    func setIcon(_ icon: String, for preset: Preset) {
        guard let index = all.firstIndex(where: { $0.id == preset.id }) else { return }
        all[index].icon = icon
    }

    func archive(_ preset: Preset) {
        setArchived(preset, at: .now)
    }

    func restore(_ preset: Preset) {
        setArchived(preset, at: nil)
    }

    /// Removes the preset for good.
    func delete(_ preset: Preset) {
        all.removeAll { $0.id == preset.id }
    }

    private func setArchived(_ preset: Preset, at date: Date?) {
        guard let index = all.firstIndex(where: { $0.id == preset.id }) else { return }
        all[index].archivedAt = date
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static let starters = [
        Preset(name: "Summer forest", icon: "tree.fill", volumes: ["nature.waterfall": 0.6, "nature.birds": 0.4, "noise.brown": 0.3]),
        Preset(name: "Chill rain", icon: "cloud.rain.fill", volumes: ["nature.rain": 1.0, "noise.brown": 0.5]),
        Preset(name: "Vinyl night", icon: "opticaldisc.fill", volumes: ["things.vinyl": 0.8, "nature.rain": 0.5])
    ]
}
