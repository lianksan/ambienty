import Foundation
import Network

/// Which sound files are on the device. On iOS every file is an On-Demand Resource, tagged with its
/// own name, that downloads the first time it is wanted; elsewhere the files are simply bundled.
final class SoundStore: ObservableObject {
    static let shared = SoundStore()

    /// Off: every sound is bundled and always ready. On: sounds download on demand, except the few
    /// the default mixes need; the project must be built with `scripts/sync-sound-tags.py`.
    static let usesOnDemandResources = true

    enum Connection { case offline, free, metered }

    /// Files on the device
    @Published private(set) var downloaded: Set<String> = []
    /// File name → 0...1 while downloading
    @Published private(set) var progress: [String: Double] = [:]
    /// Offline until the monitor's first report, so nothing downloads before its cost is known
    @Published private(set) var connection = Connection.offline

    #if os(iOS)
    private let lock = NSLock()
    /// Files that came with the app, as opposed to the On-Demand Resources
    private let bundled: Set<String>
    /// Holding a request keeps its resources on the device
    private var requests: [String: NSBundleResourceRequest] = [:]
    private let monitor = NWPathMonitor()
    #endif

    private static let skipDayKey = "sounds.skipDownloadPromptDay"

    private init() {
        #if os(iOS)
        bundled = Set(soundFileSizes.keys.filter { Bundle.main.url(forResource: $0, withExtension: nil) != nil })
        monitor.pathUpdateHandler = { [weak self] path in
            let connection: Connection =
                path.status != .satisfied ? .offline
                : (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)) && !path.isExpensive ? .free
                : .metered
            DispatchQueue.main.async { self?.connection = connection }
        }
        monitor.start(queue: DispatchQueue(label: "SoundStore.network"))
        if Self.usesOnDemandResources { for fileName in soundFileSizes.keys where !bundled.contains(fileName) { restore(fileName) } }
        #endif
    }

    /// Whether the sound's file is in the catalogue at all, downloaded or not
    static func exists(_ fileName: String) -> Bool {
        soundFileSizes[fileName] != nil || Bundle.main.url(forResource: fileName, withExtension: nil) != nil
    }

    static func size(of fileName: String) -> Int64? {
        soundFileSizes[fileName]
    }

    func isReady(_ sound: Sound) -> Bool {
        guard case .file(let fileName) = sound.source else { return true }
        #if os(iOS)
        return !Self.usesOnDemandResources || bundled.contains(fileName) || downloaded.contains(fileName)
        #else
        return true
        #endif
    }

    func isDownloading(_ sound: Sound) -> Bool {
        guard case .file(let fileName) = sound.source else { return false }
        return progress[fileName] != nil
    }

    // MARK: - Prompt

    /// "Don't ask anymore today" holds until midnight
    var skipsPromptToday: Bool {
        get {
            guard let day = UserDefaults.standard.object(forKey: Self.skipDayKey) as? Date else { return false }
            return Calendar.current.isDateInToday(day)
        }
        set {
            UserDefaults.standard.set(newValue ? Date() : nil, forKey: Self.skipDayKey)
        }
    }

    // MARK: - Download

    #if os(iOS)
    private static func tag(_ fileName: String) -> String {
        (fileName as NSString).deletingPathExtension
    }

    /// Re-pins a file that was downloaded in an earlier session
    private func restore(_ fileName: String) {
        let request = NSBundleResourceRequest(tags: [Self.tag(fileName)])
        request.conditionallyBeginAccessingResources { [weak self] available in
            guard available, let self else { return }
            self.lock.lock(); self.requests[fileName] = request; self.lock.unlock()
            DispatchQueue.main.async { self.downloaded.insert(fileName) }
        }
    }

    /// Makes sure the file can be opened, waiting for the system to hand it over; for the load queue.
    func waitUntilAccessible(_ fileName: String) {
        guard Self.usesOnDemandResources, Bundle.main.url(forResource: fileName, withExtension: nil) == nil else { return }
        let request = NSBundleResourceRequest(tags: [Self.tag(fileName)])
        let done = DispatchSemaphore(value: 0)
        request.conditionallyBeginAccessingResources { [weak self] available in
            if available, let self {
                self.lock.lock(); self.requests[fileName] = request; self.lock.unlock()
            }
            done.signal()
        }
        done.wait()
    }

    /// Downloads the file; `completion` gets whether it succeeded.
    func download(_ sound: Sound, completion: @escaping (Bool) -> Void = { _ in }) {
        guard Self.usesOnDemandResources else { completion(true); return }
        guard case .file(let fileName) = sound.source, progress[fileName] == nil else { return }
        let request = NSBundleResourceRequest(tags: [Self.tag(fileName)])
        request.loadingPriority = NSBundleResourceRequestLoadingPriorityUrgent
        progress[fileName] = 0
        var observation: NSKeyValueObservation?
        observation = request.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            DispatchQueue.main.async { if self?.progress[fileName] != nil { self?.progress[fileName] = progress.fractionCompleted } }
        }
        request.beginAccessingResources { [weak self] error in
            observation?.invalidate()
            DispatchQueue.main.async {
                guard let self else { return }
                self.progress[fileName] = nil
                if error == nil {
                    self.lock.lock(); self.requests[fileName] = request; self.lock.unlock()
                    self.downloaded.insert(fileName)
                }
                completion(error == nil)
            }
        }
    }
    #else
    func waitUntilAccessible(_ fileName: String) {}
    func download(_ sound: Sound, completion: @escaping (Bool) -> Void = { _ in }) { completion(true) }
    #endif
}

extension Int64 {
    /// "12.3 MB"
    var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
