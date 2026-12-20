import SwiftUI
import WrappingHStack

/// Full sound library. Tap a sound to add it to the mix, tap again to take it
/// out. Sounds that aren't on the device yet are drawn as an outline and download first.
struct AllSoundsSheet: View {
    @ObservedObject var soundPlayer: SoundPlayer
    @ObservedObject private var store = SoundStore.shared
    /// Sound waiting for the go-ahead to download over a connection that may cost data
    @State private var pendingDownload: Sound?
    @State private var downloadMessage: String?
    /// The "Sounds" block of the iPad sidebar rather than a sheet: a header with Clear, then the
    /// list at full height, scrolled by the sidebar itself
    var isPanel = false
    /// What Clear removed, until something new plays
    @State private var clearedMix: [(sound: Sound, volume: Float)]?
    /// Whether the cleared mix was playing; Undo brings a paused mix back paused
    @State private var wasPlayingBeforeClear = true

    var body: some View {
        Group {
            if isPanel {
                panel
                    .onChange(of: soundPlayer.activeSounds) { _, sounds in
                        if !sounds.isEmpty { withAnimation { clearedMix = nil } }
                    }
            } else {
                sheet
            }
        }
        .sheet(item: $pendingDownload) { sound in
            DownloadPrompt(sound: sound) { startDownload(sound) }
        }
        .alert("Can't download", isPresented: Binding(get: { downloadMessage != nil },
                                                      set: { if !$0 { downloadMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(downloadMessage ?? "")
        }
    }

    /// Plays ready sounds; otherwise downloads first, asking when the connection isn't free
    private func tap(_ sound: Sound) {
        guard !store.isReady(sound) else {
            withAnimation(.snappy) { soundPlayer.select(sound) }
            return
        }
        guard !store.isDownloading(sound) else { return }
        switch store.connection {
        case .offline:
            downloadMessage = "Need internet connection to download"
        case .metered where !store.skipsPromptToday:
            pendingDownload = sound
        default:
            startDownload(sound)
        }
    }

    private func startDownload(_ sound: Sound) {
        store.download(sound) { success in
            if success {
                // One already in the mix was only missing its file; the player starts it by itself
                guard !soundPlayer.isActive(sound) else { return }
                withAnimation(.snappy) { soundPlayer.select(sound) }
            } else {
                downloadMessage = store.connection == .offline
                    ? "Need internet connection to download"
                    : "\(sound.name) couldn't be downloaded. Try again in a moment."
            }
        }
    }

    @ViewBuilder
    private var panel: some View {
        #if os(macOS)
        // Clear stays in the corner, the same 16 pt from the edges as the full-screen button, while
        // the list scrolls under it
        ZStack(alignment: .topTrailing) {
            ScrollView {
                VStack(spacing: 0) {
                    Text("Sounds")
                        .font(MixListView.titleFont)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.leading, 20)
                        .padding(.trailing, 112)
                        .padding(.top, 44)
                    soundsContent
                }
            }
            .scrollIndicators(.hidden)
            clearControls
                .padding(.top, 16)
                .padding(.trailing, 16)
        }
        #else
        VStack(spacing: 0) {
            HStack {
                Text("Sounds")
                    .font(MixListView.titleFont)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                clearControls
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.primary)
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 4)
            soundsContent
        }
        #endif
    }

    /// Clear, or Undo (just its icon) once something was cleared
    @ViewBuilder
    private var clearControls: some View {
        #if os(macOS)
        if clearedMix != nil {
            Button(action: undoClear) {
                Image(systemName: "arrow.uturn.backward")
                    .modifier(GlassCapsuleLabel(isCircle: true))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Undo clear")
        } else {
            Button(action: clear) {
                Text("Clear")
                    .modifier(GlassCapsuleLabel(isCircle: false))
                    .opacity(soundPlayer.activeSounds.isEmpty ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .disabled(soundPlayer.activeSounds.isEmpty)
        }
        #else
        if clearedMix != nil {
            Button(action: undoClear) {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel("Undo clear")
        } else {
            Button("Clear", action: clear)
                .disabled(soundPlayer.activeSounds.isEmpty)
        }
        #endif
    }

    private func clear() {
        let mix = soundPlayer.activeSounds.map { (sound: $0, volume: soundPlayer.volume(of: $0)) }
        wasPlayingBeforeClear = !soundPlayer.isPaused
        withAnimation(.snappy) { soundPlayer.clear() }
        withAnimation { clearedMix = mix }
    }

    private func undoClear() {
        guard let mix = clearedMix else { return }
        withAnimation(.snappy) { soundPlayer.apply(mix, startPlaying: wasPlayingBeforeClear) }
    }

    private var sheet: some View {
        NavigationStack {
            sounds
                .sheetTitle("All sounds")
                .toolbar {
                    ToolbarItem(placement: .sheetLeading) {
                        SheetCloseButton()
                    }
                    // Clear and Undo are separate items, so the toolbar swaps them with its own
                    // standard transition instead of morphing one label into the other
                    if clearedMix != nil {
                        ToolbarItem(id: "undo", placement: .sheetTrailing) {
                            SheetIconButton(systemImage: "arrow.uturn.backward", action: undoClear)
                                .accessibilityLabel("Undo clear")
                        }
                    } else {
                        ToolbarItem(id: "clear", placement: .sheetTrailing) {
                            SheetTextButton("Clear", action: clear)
                                .disabled(soundPlayer.activeSounds.isEmpty)
                        }
                    }
                }
                .onChange(of: soundPlayer.activeSounds) { _, sounds in
                    // Once anything plays again the cleared mix can't come back
                    if !sounds.isEmpty { withAnimation { clearedMix = nil } }
                }
        }
    }

    private var sounds: some View {
        ScrollView(.vertical, showsIndicators: false) {
            soundsContent
        }
    }

    private var soundsContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            let groups = allGroups
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                // Divider wherever the kind of sound changes between neighbours
                if index > 0, category(of: groups[index - 1])?.id != category(of: group)?.id {
                    Rectangle()
                        .fill(Color.separatorLine)
                        .frame(height: 1)
                        .padding(.horizontal, 16)
                }
                groupView(group)
            }
        }
        .padding(.top, 12)
        #if os(macOS)
        .padding(.bottom, 56)
        #else
        .padding(.bottom, 28)
        #endif
    }

    private func groupView(_ group: SoundGroup) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if let icon = group.icon {
                    Image(systemName: icon)
                        .font(.callout)
                }
                Text(group.title)
                    .font(.title3.weight(.semibold))
            }
            .padding(.horizontal, 16)

            if let subtitle = group.subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }

            // Every group wraps onto as many lines as it needs
            WrappingHStack(alignment: .leading, horizontalSpacing: 4, verticalSpacing: 4) {
                chips(group)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
        }
        .foregroundStyle(.primary)
    }

    private func chips(_ group: SoundGroup) -> some View {
        ForEach(group.sounds) { sound in
            SoundChip(sound: sound,
                      shape: group.isExclusive ? .rounded : .capsule,
                      isActive: soundPlayer.isActive(sound),
                      isDownloaded: store.isReady(sound),
                      progress: sound.fileName.flatMap { store.progress[$0] }) {
                tap(sound)
            }
        }
    }
}

#if os(macOS)
/// Label of the Clear and Undo buttons: a glass capsule 44 pt tall, like the full-screen button.
private struct GlassCapsuleLabel: ViewModifier {
    let isCircle: Bool

    func body(content: Content) -> some View {
        content
            .font(isCircle ? .headline : .body)
            .foregroundStyle(.primary)
            .padding(.horizontal, isCircle ? 0 : 20)
            .frame(width: isCircle ? 44 : nil, height: 44)
            .glass(in: Capsule())
            .contentShape(Capsule())
    }
}
#endif

/// A sound in the library.
private struct SoundChip: View {
    enum Shape { case capsule, rounded }

    let sound: Sound
    let shape: Shape
    let isActive: Bool
    var isDownloaded = true
    /// 0...1 while the file downloads
    var progress: Double?
    var action: () -> Void

    /// In the catalogue, but the file isn't on the device yet
    private var needsDownload: Bool { !isDownloaded }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = sound.icon {
                    Image(systemName: icon)
                        .font(.callout)
                }
                Text(sound.name)
                    .font(.body)
            }
            .foregroundStyle(isActive ? Color.black : .primary)
            .opacity(needsDownload ? (progress != nil ? 0.9 : 0.65) : 1)
            .frame(height: 44)
            .padding(.horizontal, 12)
            .background { background }
            .contentShape(chipShape)
        }
        .buttonStyle(.plain)
        .accessibilityValue(needsDownload ? (progress != nil ? "Downloading" : "Not downloaded")
                            : (isActive ? "Playing" : ""))
    }

    private var chipShape: AnyShape {
        shape == .capsule ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder
    private var background: some View {
        if needsDownload {
            // Outline; while the file downloads it fills from left to right
            chipShape
                .stroke(Color.fillQuaternary, lineWidth: 2)
                .clipShape(chipShape)
                .overlay(alignment: .leading) {
                    if let progress {
                        GeometryReader { proxy in
                            Rectangle()
                                .fill(Color.fillTertiary)
                                .frame(width: proxy.size.width * min(max(progress, 0), 1))
                                .animation(.linear(duration: 0.25), value: progress)
                        }
                        .clipShape(chipShape)
                    }
                }
        } else {
            chipShape.fill(isActive ? Color.white : Color.fillQuaternary)
        }
    }
}

/// Asks before downloading a sound over a connection that isn't Wi-Fi, showing how big it is.
private struct DownloadPrompt: View {
    let sound: Sound
    var onDownload: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var skipsToday = false

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("Download “\(sound.name)”?")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                skipsToday.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: skipsToday ? "checkmark.square.fill" : "square")
                    Text("Don't ask anymore today")
                }
                .font(.body)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(skipsToday ? .isSelected : [])
            HStack(spacing: 8) {
                Button("Cancel") { dismiss() }
                    .buttonStyle(TimerChipStyle())
                Button("Download") {
                    SoundStore.shared.skipsPromptToday = skipsToday
                    dismiss()
                    onDownload()
                }
                .buttonStyle(TimerChipStyle(tint: PillTint(label: .white, background: .accentColor)))
            }
        }
        .foregroundStyle(.primary)
        .padding(24)
        .frame(maxWidth: .infinity)
        .presentationDetents([.height(260)])
        .presentationDragIndicator(.hidden)
    }

    private var detail: String {
        let size = sound.fileName.flatMap(SoundStore.size(of:))?.fileSizeText
        return [size, "You're not on Wi-Fi, so this may use mobile data."].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Sleep timer: pick a duration, or extend / cancel the running one.
struct TimerSheet: View {
    @ObservedObject var timer: CountdownTimer
    /// Height of the content, so the sheet can size itself to it
    @Binding var contentHeight: CGFloat

    /// Durations to start the timer with, and the steps to extend a running one by
    static let durationOptions: [(String, Int)] = [
        ("5m", 5 * 60), ("10m", 10 * 60), ("15m", 15 * 60), ("30m", 30 * 60),
        ("1h", 60 * 60), ("3h", 3 * 60 * 60), ("5h", 5 * 60 * 60)
    ]
    static let extensionOptions: [(String, Int)] = [("+5m", 5 * 60), ("+15m", 15 * 60), ("+30m", 30 * 60)]
    private let durations = TimerSheet.durationOptions
    private let extensions = TimerSheet.extensionOptions

    @Environment(\.dismiss) private var dismiss

    /// Space the sheet adds for its navigation bar, beyond what the system already reserves
    static let barHeight: CGFloat = 36
    /// Room for two rows of duration chips, which is also enough for the countdown and its chips
    private static let optionsHeight: CGFloat = 56 * 2 + 6 + 8

    var body: some View {
        NavigationStack {
            content
                .sheetTitle("Sleep timer")
                .toolbar {
                    ToolbarItem(placement: .sheetLeading) {
                        SheetCloseButton()
                    }
                    ToolbarItem(placement: .sheetTrailing) {
                        if timer.remaining != nil {
                            SheetTextButton("Cancel") {
                                withAnimation(.snappy) { timer.cancel() }
                            }
                        }
                    }
                }
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            if let remaining = timer.remaining {
                Text(remaining.spelledDuration)
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: remaining)
                chips(extensions) { timer.add(seconds: $0) }
            } else {
                chips(durations) { seconds in
                    withAnimation(.snappy) { timer.start(seconds: seconds) }
                }
            }
        }
        // Both states get the same height, so the sheet doesn't jump when the timer starts or stops
        .frame(height: Self.optionsHeight)
        .foregroundStyle(.primary)
        .padding(.horizontal, 20)
        // The sheet keeps ~18 pt of its own below the content, so the top gets that much
        // more padding; the visible space above and below then comes out equal
        .padding(.top, 26)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func chips(_ options: [(String, Int)], action: @escaping (Int) -> Void) -> some View {
        WrappingHStack(alignment: .center, horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(options, id: \.1) { option in
                Button(option.0) { action(option.1) }
                    .buttonStyle(TimerChipStyle())
            }
        }
    }
}

/// Rounded chip of the timer sheet.
private struct TimerChipStyle: ButtonStyle {
    var tint: PillTint?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .foregroundStyle(tint?.label ?? .primary)
            .frame(height: 56)
            .padding(.horizontal, 20)
            .background(tint?.background ?? Color.fillTertiary, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension Int {
    /// Duration as "2h 15m 13s", leaving out leading zero units.
    var spelledDuration: String {
        let h = self / 3600, m = (self % 3600) / 60, s = self % 60
        if h > 0 { return "\(h)h \(m)m \(s)s" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }
}

// MARK: - Sounds

/// Small icon of a sound for lists: its own symbol, or its group's for generated sounds that have none.
struct SoundGlyph: View {
    let sound: Sound

    var body: some View {
        Image(systemName: sound.icon ?? group(of: sound)?.icon ?? "speaker.wave.2.fill")
            .font(.callout)
    }
}
