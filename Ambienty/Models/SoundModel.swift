import Foundation

/// Where a sound's audio comes from.
enum SoundSource: Equatable {
    /// Looping file in the bundle
    case file(String)
    /// Synthesised in real time
    case generated(Signal)
}

/// How a sound's lines behave in the background nebula. The shape of a line is always the
/// sound's real loudness over the last second; the character sets how strongly that shows
/// and how the line sways on its own. `ThreadProfile` holds the numbers.
enum ThreadCharacter {
    /// Calm: tones, hums, engines
    case steady
    /// Even beats: binaural beats, rotors, machines
    case pulse
    /// Fine texture: rain, noise, running water
    case grain
    /// Wide slow sway: sea waves, wind, deep water
    case swell
    /// Restless: insects
    case flutter
    /// Knocks: trains, clockwork
    case rhythm
    /// Sparse bursts: fire, birds, typing, bubbles
    case flicker
}

struct Sound: Identifiable, Equatable, Hashable {
    /// Stable across launches ("nature.river"); presets store it
    let id: String
    let name: String
    let icon: String?
    let source: SoundSource
    /// How this sound's lines move in the background
    var character: ThreadCharacter = .steady
    /// Colour of this sound's lines in the background, RGB 0...1
    var tint = SIMD3<Float>(0.75, 0.85, 1)

    /// Name of the bundled file, for sounds that come from one
    var fileName: String? {
        if case .file(let name) = source { return name }
        return nil
    }

    static func == (lhs: Sound, rhs: Sound) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct SoundGroup: Identifiable {
    let id: String
    let title: String
    let icon: String?
    /// Short hint under the title
    var subtitle: String? = nil
    /// Only one sound of the group plays at a time (shown as squarer chips)
    var isExclusive = false
    let sounds: [Sound]
}

/// Groups shown together; the sheet draws a divider between categories.
struct SoundCategory: Identifiable {
    let id: String
    let groups: [SoundGroup]
}
