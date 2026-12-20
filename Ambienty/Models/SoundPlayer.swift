import Foundation
import AVFoundation
import Combine
import MediaPlayer

/// Plays a mix of looping sounds through one engine.
final class SoundPlayer: ObservableObject {
    @Published private(set) var activeSounds: [Sound] = []
    @Published private(set) var isPaused: Bool = true
    @Published private(set) var volumes: [Sound.ID: Float] = [:]
    /// Set while an applied empty mix stands in for one that was playing
    private var resumesWithNextMix = false
    /// Whether the mix was playing when an interruption (a call, Siri) began
    private var resumesAfterInterruption = false
    /// Volume range of a sound; new sounds start at 1
    static let maxVolume: Float = 1.5
    /// Levels of the whole mix, for the background
    let meter = LoudnessMeter()
    /// Each playing sound's own level, for the background
    var envelopes: [Sound.ID: EnvelopeMeter] { channels.mapValues(\.envelope) }

    private final class Channel {
        let node: AVAudioNode & AVAudioMixing
        /// Set for file sounds; generated ones render whenever the engine runs
        let player: AVAudioPlayerNode?
        let generator: SignalGenerator?
        /// Gain above 100%, which the node's own volume can't reach
        let boost = AVAudioUnitEQ(numberOfBands: 0)
        /// This sound's own level, for the background
        let envelope = EnvelopeMeter()
        var isConnected = false
        /// Whether the sound's file is being read right now
        var isLoading = false

        /// 0...1 goes to the node volume, anything above to the boost in decibels
        func apply(volume: Float) {
            node.volume = min(volume, 1)
            boost.globalGain = volume > 1 ? 20 * log10(volume) : 0
        }

        init(player: AVAudioPlayerNode) {
            node = player
            self.player = player
            generator = nil
        }

        init(generator: SignalGenerator) {
            node = generator.makeNode()
            player = nil
            self.generator = generator
        }
    }

    private let engine = AVAudioEngine()
    private var channels: [Sound.ID: Channel] = [:]
    private let loadQueue = DispatchQueue(label: "SoundPlayer.load", qos: .userInitiated)
    private let sounds: [Sound]
    private let commandCenter = MPRemoteCommandCenter.shared()
    private var cancellables = Set<AnyCancellable>()

    /// What the lock screen and Control Center call the playing item: the name of the mix
    var mixTitle: () -> String = { "" }
    /// The lock screen's forward and back buttons switch mixes
    var onNextMix: (() -> Void)?
    var onPreviousMix: (() -> Void)?

    /// Brings the lock screen's card up to date, e.g. after the mix was renamed or another one picked
    func refreshNowPlaying() {
        updateNowPlayingInfo()
    }

    #if os(iOS)
    /// Activating the session can block for a while, so it never runs on the main thread
    private static func activateSession() {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                print("Failed to activate audio session: \(error)")
            }
        }
    }
    #endif

    init(sounds: [Sound]) {
        self.sounds = sounds
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            print("Failed to set audio session: \(error)")
        }
        Self.activateSession()
        #endif
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [meter] buffer, _ in
            meter.process(buffer)
        }
        setupRemoteCommands()
        observeSession()
        observeStore()
    }

    // MARK: - Mix

    func isActive(_ sound: Sound) -> Bool {
        activeSounds.contains(sound)
    }

    func volume(of sound: Sound) -> Float {
        volumes[sound.id] ?? 1
    }

    /// Adds the sound to the mix, or removes it if it is already playing.
    func toggle(_ sound: Sound) {
        if isActive(sound) {
            remove(sound)
        } else {
            add(sound)
        }
    }

    /// Library tap: adds the sound (replacing others of an exclusive group), or removes it if it
    /// is already in the mix.
    func select(_ sound: Sound) {
        if isActive(sound) {
            remove(sound)
            return
        }
        add(sound)
        if let group = group(of: sound), group.isExclusive {
            for other in activeSounds where other != sound && group.sounds.contains(other) {
                remove(other)
            }
        }
    }

    /// Stops and removes every sound.
    func clear() {
        activeSounds.forEach(remove)
    }

    /// Replaces the whole mix with a single sound.
    func playOnly(_ sound: Sound) {
        for other in activeSounds where other != sound {
            remove(other)
        }
        if isActive(sound) {
            if isPaused { resume() }
        } else {
            add(sound)
        }
    }

    func playRandom() {
        let candidates = sounds.filter { SoundStore.shared.isReady($0) && (!activeSounds.contains($0) || activeSounds.count > 1) }
        guard let random = (candidates.isEmpty ? sounds : candidates).randomElement() else { return }
        playOnly(random)
    }

    /// Replaces the mix with these sounds at these volumes.
    /// - startPlaying: false keeps a paused player paused
    func apply(_ mix: [(sound: Sound, volume: Float)], startPlaying: Bool = true) {
        // An empty mix pauses the engine, but only for lack of sounds: the next mix plays on
        let shouldPlay = startPlaying || !isPaused || resumesWithNextMix
        let wanted = Set(mix.map(\.sound.id))
        for sound in activeSounds where !wanted.contains(sound.id) {
            remove(sound)
        }
        resumesWithNextMix = mix.isEmpty && shouldPlay
        for (sound, volume) in mix {
            setVolume(volume, for: sound)
            if !isActive(sound) { add(sound, startPlaying: shouldPlay) }
        }
        if shouldPlay, isPaused { resume() }
    }

    /// Current mix as sound id → volume, the form presets are stored in.
    var currentVolumes: [String: Float] {
        Dictionary(uniqueKeysWithValues: activeSounds.map { ($0.id, volume(of: $0)) })
    }

    func setVolume(_ volume: Float, for sound: Sound) {
        let volume = min(max(volume, 0), Self.maxVolume)
        volumes[sound.id] = volume
        channels[sound.id]?.apply(volume: volume)
    }

    private func add(_ sound: Sound, startPlaying: Bool = true) {
        activeSounds.append(sound)
        if startPlaying { isPaused = false }
        updateNowPlayingInfo()

        switch sound.source {
        case .generated(let signal):
            let generator = SignalGenerator(signal: signal)
            let channel = Channel(generator: generator)
            attach(channel, for: sound)
            connect(channel, format: generator.format)
            if !isPaused { startPlayback() }
        case .file(let fileName):
            let player = AVAudioPlayerNode()
            let channel = Channel(player: player)
            attach(channel, for: sound)
            load(fileName, for: sound, into: channel)
        }
    }

    /// Reads the sound's file and starts it. A sound whose file isn't on the device stays in the mix,
    /// silent, so a saved mix doesn't lose it; it starts once the file is downloaded.
    private func load(_ fileName: String, for sound: Sound, into channel: Channel) {
        guard let player = channel.player, !channel.isConnected, !channel.isLoading else { return }
        channel.isLoading = true
        let wasReady = SoundStore.shared.isReady(sound)
        loadQueue.async { [weak self] in
            SoundStore.shared.waitUntilAccessible(fileName)
            let buffer = Self.loadBuffer(named: fileName)
            DispatchQueue.main.async {
                channel.isLoading = false
                // The sound may have been removed while loading
                guard let self, self.channels[sound.id] === channel else { return }
                guard let buffer else {
                    if SoundStore.shared.isReady(sound) {
                        // Downloaded while this attempt was failing
                        if !wasReady { self.load(fileName, for: sound, into: channel) }
                    } else {
                        self.downloadIfFree(sound)
                    }
                    return
                }
                self.connect(channel, format: buffer.format)
                player.scheduleBuffer(buffer, at: nil, options: .loops)
                if !self.isPaused { self.startPlayback() }
            }
        }
    }

    /// Fetches a missing file of the mix unasked only where it costs nothing; over a metered
    /// connection the sound library asks first
    private func downloadIfFree(_ sound: Sound) {
        let store = SoundStore.shared
        guard store.connection == .free, !store.isReady(sound), !store.isDownloading(sound) else { return }
        store.download(sound)
    }

    /// Sounds of the mix that are silent for want of their file start when it arrives
    private func observeStore() {
        // Published values arrive before they are stored; the main queue's next turn sees them in place
        SoundStore.shared.$downloaded.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            for sound in self.activeSounds {
                guard case .file(let fileName) = sound.source, SoundStore.shared.isReady(sound),
                      let channel = self.channels[sound.id] else { continue }
                self.load(fileName, for: sound, into: channel)
            }
        }.store(in: &cancellables)
        SoundStore.shared.$connection.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            for sound in self.activeSounds {
                // One still being read may be on the device after all; if not, its load asks for it
                guard let channel = self.channels[sound.id], !channel.isConnected, !channel.isLoading else { continue }
                self.downloadIfFree(sound)
            }
        }.store(in: &cancellables)
    }

    private func attach(_ channel: Channel, for sound: Sound) {
        channel.apply(volume: volume(of: sound))
        channels[sound.id] = channel
        engine.attach(channel.node)
        engine.attach(channel.boost)
    }

    private func connect(_ channel: Channel, format: AVAudioFormat) {
        engine.connect(channel.node, to: channel.boost, format: format)
        engine.connect(channel.boost, to: engine.mainMixerNode, format: format)
        channel.boost.installTap(onBus: 0, bufferSize: 1024, format: nil) { [envelope = channel.envelope] buffer, _ in
            envelope.process(buffer)
        }
        channel.isConnected = true
    }

    private func remove(_ sound: Sound) {
        activeSounds.removeAll { $0 == sound }
        // Added again later, it starts over at the default volume
        volumes[sound.id] = nil
        if let channel = channels.removeValue(forKey: sound.id) {
            channel.player?.stop()
            if channel.isConnected { channel.boost.removeTap(onBus: 0) }
            engine.detach(channel.node)
            engine.detach(channel.boost)
        }
        if activeSounds.isEmpty {
            pause()
        } else {
            updateNowPlayingInfo()
        }
    }

    // MARK: - Playback

    func pause() {
        channels.values.forEach { $0.player?.pause() }
        engine.pause()
        isPaused = true
        resumesWithNextMix = false
        updateNowPlayingInfo()
    }

    func resume() {
        guard !activeSounds.isEmpty else { return }
        isPaused = false
        startPlayback()
        updateNowPlayingInfo()
    }

    func togglePlayback() {
        isPaused ? resume() : pause()
    }

    private func startPlayback() {
        // Player nodes can only play once they are connected and the engine runs
        let ready = channels.values.filter(\.isConnected)
        guard !ready.isEmpty else { return }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                print("Failed to start audio engine: \(error)")
                return
            }
        }
        ready.forEach { $0.player?.play() }
    }

    private static func loadBuffer(named fileName: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: fileName, withExtension: nil) else {
            print("Sound file \(fileName) not found")
            return nil
        }
        do {
            let file = try AVAudioFile(forReading: url)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
            try file.read(into: buffer)
            return buffer
        } catch {
            print("Failed to load sound: \(error)")
            return nil
        }
    }

    private func observeSession() {
        let center = NotificationCenter.default
        #if os(iOS)
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            switch type {
            case .began:
                self.resumesAfterInterruption = !self.isPaused
                self.isPaused = true
                self.updateNowPlayingInfo()
            case .ended:
                // After a call or Siri the system says whether the app may carry on
                let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
                if self.resumesAfterInterruption, options.contains(.shouldResume) {
                    Self.activateSession()
                    self.resume()
                }
                self.resumesAfterInterruption = false
            @unknown default:
                break
            }
        }
        // Headphones unplugged or out of reach: pause rather than play on through the speaker
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self.resumesAfterInterruption = false
            self.pause()
        }
        #endif
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, !self.isPaused else { return }
            self.startPlayback()
        }
    }

    // MARK: - Remote commands

    private func setupRemoteCommands() {
        commandCenter.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayback()
            return .success
        }
        commandCenter.nextTrackCommand.isEnabled = true
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            guard let handler = self?.onNextMix else { return .noActionableNowPlayingItem }
            handler()
            return .success
        }
        commandCenter.previousTrackCommand.isEnabled = true
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            guard let handler = self?.onPreviousMix else { return .noActionableNowPlayingItem }
            handler()
            return .success
        }
        commandCenter.changePlaybackPositionCommand.isEnabled = false
    }

    private func updateNowPlayingInfo() {
        guard !activeSounds.isEmpty else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: mixTitle(),
            MPMediaItemPropertyArtist: "Ambienty",
            MPNowPlayingInfoPropertyPlaybackRate: isPaused ? 0 : 1
        ]
    }
}
