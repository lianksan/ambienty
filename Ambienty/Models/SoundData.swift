import Foundation

/// Line colour from a hex code, 0xRRGGBB
private func rgb(_ hex: UInt32) -> SIMD3<Float> {
    SIMD3(Float((hex >> 16) & 0xFF), Float((hex >> 8) & 0xFF), Float(hex & 0xFF)) / 255
}

/// Line colour from a hue 0...1 (red, yellow, green, cyan, blue, violet, back to red), kept light
private func hue(_ h: Float) -> SIMD3<Float> {
    let k = SIMD3<Float>(0, 2.0 / 3, 1.0 / 3)
    var c = SIMD3<Float>()
    for i in 0..<3 { c[i] = 0.5 + 0.5 * cos(2 * .pi * (h + k[i])) }
    return 0.25 + 0.75 * c
}

/// Looping sound from a bundled file.
private func file(_ group: String, _ name: String, _ fileName: String, _ character: ThreadCharacter, _ tint: UInt32,
                  icon: String? = nil, id: String? = nil) -> Sound {
    Sound(id: id ?? "\(group).\(name.lowercased().replacingOccurrences(of: " ", with: "-"))",
          name: name, icon: icon, source: .file(fileName), character: character, tint: rgb(tint))
}

/// Ids of sounds that were merged or renamed, so presets saved earlier still find them
let legacySoundIDs: [String: String] = [
    "rain.light": "nature.rain", "rain.steady": "nature.rain", "rain.heavy": "nature.rain"
]

private let frequencies: [Double] = [100, 200, 300, 396, 417, 432, 528, 639, 741, 852]
private let brainwaves: [(String, Double)] = [("Delta", 2), ("Theta", 6), ("Alpha", 10), ("Beta", 20), ("Gamma", 40)]

private let catalogue: [SoundCategory] = [
    SoundCategory(id: "tonal", groups: [
        SoundGroup(id: "hz", title: "Frequency-based (Hz)", icon: "waveform.path",
                   subtitle: "Low are better for rest, high – for focus", isExclusive: true,
                   sounds: frequencies.map { hz in
                       Sound(id: "hz.\(Int(hz))", name: "\(Int(hz))", icon: nil, source: .generated(.tone(hz)), character: .steady,
                             tint: hue(Float(log(hz / 100) / log(8.52)) * 0.78))
                   }),
        SoundGroup(id: "binaural", title: "Binaural Beats", icon: "airpods",
                   subtitle: "Better with headphones", isExclusive: true,
                   sounds: brainwaves.map { wave in
                       Sound(id: "binaural.\(wave.0.lowercased())", name: wave.0, icon: nil,
                             source: .generated(.binaural(carrier: 200, beat: wave.1)), character: .pulse,
                             // Deep blue for the slowest waves up to pink for the fastest
                             tint: hue(0.62 + Float(log(wave.1 / 2) / log(20)) * 0.28))
                   }),
        SoundGroup(id: "noise", title: "Colored noise", icon: "wave.3.right", isExclusive: true, sounds: [
            Sound(id: "noise.brown", name: "Brown", icon: nil, source: .generated(.noise(.brown)), character: .grain, tint: rgb(0xC98A5A)),
            Sound(id: "noise.gray", name: "Gray", icon: nil, source: .generated(.noise(.gray)), character: .grain, tint: rgb(0x9AA3B5)),
            Sound(id: "noise.white", name: "White", icon: nil, source: .generated(.noise(.white)), character: .grain, tint: rgb(0xF2F4FF))
        ])
    ]),
    SoundCategory(id: "ambient", groups: [
        // Sounds that existed under another group keep their old id, so saved presets still find them
        SoundGroup(id: "nature", title: "Nature", icon: nil, sounds: [
            file("nature", "Birds", "birds.wav", .flicker, 0xC8E86A, icon: "bird.fill"),
            file("nature", "Bee", "bee.wav", .flutter, 0xFFC233, icon: "camera.macro"),
            file("nature", "Campfire", "campfire.wav", .flicker, 0xFF6A2B, icon: "flame.fill"),
            file("nature", "Rain", "rain.wav", .grain, 0x5FA8F0, icon: "cloud.rain.fill")
        ]),
        SoundGroup(id: "water", title: "Water", icon: nil, sounds: [
            file("water", "Waves", "waves.wav", .swell, 0x2EC4C6, icon: "water.waves", id: "nature.waves"),
            file("water", "River", "river.wav", .grain, 0x4FE0D0, icon: "water.waves", id: "nature.river"),
            file("water", "Waterfall", "waterfall.wav", .grain, 0xBDF2FF, icon: "drop.fill", id: "nature.waterfall"),
            file("water", "Underwater", "underwater.wav", .swell, 0x2A5BD7, icon: "water.waves.and.arrow.down"),
            file("water", "Bubbles", "bubbles.wav", .flicker, 0x7CF5C0, icon: "bubbles.and.sparkles.fill", id: "things.bubbles"),
            file("water", "Boiling", "boiling-water.wav", .grain, 0xFFB3A6, icon: "cup.and.saucer.fill", id: "things.boiling-water")
        ]),
        SoundGroup(id: "things", title: "Things", icon: nil, sounds: [
            file("things", "Keyboard", "keyboard.wav", .flicker, 0xB79CFF, icon: "keyboard.fill"),
            file("things", "Paper", "paper.wav", .flicker, 0xE8D2A8, icon: "doc.text.fill"),
            file("things", "Vinyl", "vinyl.wav", .grain, 0xC98A5A, icon: "opticaldisc.fill"),
            file("things", "Vacuum", "vacuum.wav", .steady, 0xA8B8D8, icon: "fan.fill"),
            file("things", "Washing machine", "washing-machine.wav", .pulse, 0x7FD1FF, icon: "washer.fill")
        ]),
        SoundGroup(id: "transport", title: "Transport", icon: nil, sounds: [
            file("transport", "Train", "train.wav", .rhythm, 0xFFD166, icon: "train.side.front.car", id: "urban.train"),
            file("transport", "Helicopter", "helicopter.wav", .pulse, 0xA8C256, icon: "fanblades.fill", id: "urban.helicopter"),
            file("transport", "Engine", "engine.wav", .steady, 0xF0503C, icon: "engine.combustion.fill", id: "urban.engine")
        ]),
        SoundGroup(id: "melodies", title: "Melodies", icon: "music.note", isExclusive: true, sounds: (1...5).map { n in
            file("melodies", "Melody \(n)", "melody_\(n).wav", .swell, [0xF2B8FF, 0xFFD166, 0x7CF5C0, 0x9FB4CC, 0xFF9AA2][n - 1])
        })
    ])
]

/// The catalogue as listed above, minus file sounds whose file isn't in the app, and groups left empty
let soundCategories: [SoundCategory] = catalogue.compactMap { category in
    let groups = category.groups.compactMap { group -> SoundGroup? in
        let sounds = group.sounds.filter { sound in
            guard case .file(let fileName) = sound.source else { return true }
            return SoundStore.exists(fileName)
        }
        return sounds.isEmpty ? nil : SoundGroup(id: group.id, title: group.title, icon: group.icon,
                                                 subtitle: group.subtitle,
                                                 isExclusive: group.isExclusive, sounds: sounds)
    }
    return groups.isEmpty ? nil : SoundCategory(id: category.id, groups: groups)
}

let allGroups: [SoundGroup] = soundCategories.flatMap(\.groups)
let allSounds: [Sound] = allGroups.flatMap(\.sounds)

func category(of group: SoundGroup) -> SoundCategory? {
    soundCategories.first { $0.groups.contains { $0.id == group.id } }
}

func group(of sound: Sound) -> SoundGroup? {
    allGroups.first { $0.sounds.contains(sound) }
}
