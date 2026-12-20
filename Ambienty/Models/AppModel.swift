import Foundation
import Combine
import WidgetKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// State shared by every window and by the macOS menu bar: what plays, the timer, the saved mixes
/// and which of them is selected.
final class AppModel: ObservableObject {
    /// The one model of the process: the widgets' intents reach it too
    static let shared = AppModel()

    let soundPlayer = SoundPlayer(sounds: allSounds)
    let timer = CountdownTimer()
    let presets = PresetStore()

    /// The preset that plays and receives edits to the mix; nil is the user's own mix (Custom)
    @Published var selectedPresetID: UUID? {
        didSet { soundPlayer.refreshNowPlaying() }
    }
    /// The user's own mix, kept while a preset plays so it can be switched back to
    @Published private(set) var customMix: [String: Float] = [:]
    private static let customMixKey = "customMix"

    /// The mix the app started by itself on launch
    private var launchMix: [String: Float] = [:]

    private var cancellables = Set<AnyCancellable>()

    init() {
        // Views read the three objects through the model, so their changes are the model's too
        soundPlayer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        timer.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        presets.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        // The lock screen shows the mix's name and its forward and back buttons switch mixes
        soundPlayer.mixTitle = { [weak self] in self?.title ?? "Custom" }
        soundPlayer.onNextMix = { [weak self] in self?.step(by: 1) }
        soundPlayer.onPreviousMix = { [weak self] in self?.step(by: -1) }
        // A rename shows up there too
        presets.objectWillChange
            .debounce(for: .milliseconds(100), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.soundPlayer.refreshNowPlaying() }
            .store(in: &cancellables)

        // The widgets' toggles run here, and the widgets get this state back
        // (the intents may call from any thread; the player and the views live on the main one)
        AppHooks.setMix = { [weak self] id, on in DispatchQueue.main.async { self?.setMix(id: id, on: on) } }
        objectWillChange
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.publishWidgetState() }
            .store(in: &cancellables)

        timer.onFinish = { [weak self] in
            guard let player = self?.soundPlayer, !player.isPaused else { return }
            player.pause()
        }
        // Custom as the user left it; until they have made one, something at random
        let savedMix = Self.mix(from: Self.loadCustomMix())
        if savedMix.isEmpty { soundPlayer.playRandom() } else { soundPlayer.apply(savedMix) }
        // Custom starts as what plays now, so it can be switched back to before any view has seen it
        customMix = soundPlayer.currentVolumes
        launchMix = customMix

        // A toggle that came in while the app was still starting, or that a widget left for the running app
        applyPending()
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        Unmanaged.passUnretained(self).toOpaque(), { _, observer, _, _, _ in
            guard let observer else { return }
            let model = Unmanaged<AppModel>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { model.applyPending() }
        }, WidgetStore.pendingNotification as CFString, nil, .deliverImmediately)
        publishWidgetState()

        // Nothing plays once the app is gone, and the widgets would go on saying it does
        #if os(macOS)
        let willTerminate = NSApplication.willTerminateNotification
        #else
        let willTerminate = UIApplication.willTerminateNotification
        #endif
        NotificationCenter.default.publisher(for: willTerminate)
            .sink { [weak self] _ in self?.publishWidgetState(isTerminating: true) }
            .store(in: &cancellables)
    }

    // MARK: - Widgets

    private func applyPending() {
        guard let toggle = WidgetStore.takePending() else { return }
        setMix(id: toggle.id, on: toggle.on)
        // The widget may have changed the shared state on its own
        lastPublished = nil
        publishWidgetState()
    }

    private var selectedMixID: String { currentPreset?.id.uuidString ?? WidgetStore.customID }

    /// Plays the mix (on) or pauses it
    func setMix(id: String, on: Bool) {
        if on {
            if id == WidgetStore.customID {
                select(index: 0, paging: false)
            } else if let index = presets.presets.firstIndex(where: { $0.id.uuidString == id }) {
                select(index: index + 1, paging: false)
            } else {
                return
            }
            // An empty Custom has nothing to play: start something, as the app does on launch
            if soundPlayer.activeSounds.isEmpty, id == WidgetStore.customID {
                soundPlayer.playRandom()
                customMix = soundPlayer.currentVolumes
            }
            if soundPlayer.isPaused { soundPlayer.resume() }
        } else if selectedMixID == id || playsLaunchSound {
            // The second case: the app was gone while the widget still showed the mix playing. The tap
            // launched the app, which started playing Custom, but what was asked for is silence
            soundPlayer.pause()
        }
    }

    /// Whether the mix is still the one the app started by itself
    private var playsLaunchSound: Bool {
        currentPreset == nil && soundPlayer.currentVolumes == launchMix
    }

    private var lastPublished: WidgetSnapshot?

    /// Tells the widgets which mixes there are and which one plays
    private func publishWidgetState(isTerminating: Bool = false) {
        let mixes = [WidgetMix(id: WidgetStore.customID, name: "Custom", symbol: Preset.customIcon)]
            + presets.presets.map { WidgetMix(id: $0.id.uuidString, name: $0.name, symbol: $0.symbol) }
        let snapshot = WidgetSnapshot(mixes: mixes, selectedID: selectedMixID,
                                      isPlaying: !isTerminating && !soundPlayer.isPaused && !soundPlayer.activeSounds.isEmpty)
        guard snapshot != lastPublished else { return }
        lastPublished = snapshot
        WidgetStore.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }

    // MARK: - Mixes

    var currentPreset: Preset? {
        presets.presets.first { $0.id == selectedPresetID }
    }

    /// Items to switch between: 0 is the user's mix, then the presets in order.
    var currentIndex: Int {
        guard let preset = currentPreset,
              let offset = presets.presets.firstIndex(where: { $0.id == preset.id }) else { return 0 }
        return offset + 1
    }

    var title: String { currentPreset?.name ?? "Custom" }
    var icon: String { currentPreset?.symbol ?? Preset.customIcon }
    var defaultPresetName: String { "Mix \(presets.presets.count + 1)" }

    /// Sounds of the user's own mix, in library order
    var customSounds: [Sound] {
        allSounds.filter { customMix[$0.id] != nil }
    }

    /// Any change to the mix is saved to whatever is selected.
    func mixChanged(_ volumes: [String: Float]) {
        if let preset = currentPreset {
            presets.update(preset, volumes: volumes)
        } else if volumes != customMix {
            // Only the user's own changes are kept for the next launch, not the sound it started with
            customMix = volumes
            UserDefaults.standard.set(try? JSONEncoder().encode(volumes), forKey: Self.customMixKey)
        }
    }

    private static func loadCustomMix() -> [String: Float] {
        UserDefaults.standard.data(forKey: customMixKey)
            .flatMap { try? JSONDecoder().decode([String: Float].self, from: $0) } ?? [:]
    }

    /// Stored volumes as sounds in library order, skipping ones that no longer exist
    private static func mix(from volumes: [String: Float]) -> [(sound: Sound, volume: Float)] {
        allSounds.compactMap { sound in volumes[sound.id].map { (sound: sound, volume: $0) } }
    }

    /// Plays the item at this index (0 is Custom).
    /// - paging: true keeps a paused player paused, as when swiping between items
    func select(index: Int, paging: Bool) {
        let index = min(max(index, 0), presets.presets.count)
        guard index != currentIndex else { return }
        if index == 0 {
            selectedPresetID = nil
            soundPlayer.apply(Self.mix(from: customMix), startPlaying: !paging)
        } else {
            let preset = presets.presets[index - 1]
            selectedPresetID = preset.id
            soundPlayer.apply(preset.sounds, startPlaying: !paging)
        }
    }

    /// Next or previous item, wrapping around at the ends.
    func step(by offset: Int) {
        let count = presets.presets.count + 1
        select(index: (currentIndex + offset + count) % count, paging: false)
    }

    /// Starts an empty preset and clears the mix to fill it.
    @discardableResult
    func createPreset() -> Preset {
        let preset = presets.add(name: defaultPresetName, volumes: [:])
        // Selected first, so emptying the mix below goes to the new preset, not the user's own
        selectedPresetID = preset.id
        soundPlayer.clear()
        return preset
    }

    /// Moves a preset to the archive and plays what takes its place: the mix after it, or the one
    /// before it if it was the last; Custom only once no saved mixes are left.
    /// - applying: wraps the switch of the sounds alone, to animate it without the selection
    func archive(_ preset: Preset, applying: (() -> Void) -> Void = { $0() }) {
        let index = presets.presets.firstIndex { $0.id == preset.id } ?? 0
        let wasPlaying = !soundPlayer.isPaused
        presets.archive(preset)
        let remaining = presets.presets
        let mix: [(sound: Sound, volume: Float)]
        if remaining.isEmpty {
            selectedPresetID = nil
            mix = Self.mix(from: customMix)
        } else {
            let next = remaining[min(index, remaining.count - 1)]
            selectedPresetID = next.id
            mix = next.sounds
        }
        applying { soundPlayer.apply(mix, startPlaying: wasPlaying) }
    }
}
