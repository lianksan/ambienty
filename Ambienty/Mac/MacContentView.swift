#if os(macOS)
import SwiftUI
import WrappingHStack

/// The Mac window: a column of mixes, a column of sounds (neither can be closed), and the main
/// block with the nebula and the mix that plays.
struct MacContentView: View {
    @ObservedObject var model: AppModel
    @State private var presetEdit: PresetEdit?
    @State private var isTimerPresented = false
    @State private var isArchivePresented = false
    @State private var pillFrames = PillFrames()
    /// Everything but the background is hidden
    @State private var isAmbientMode = false

    /// The mix is on its way to the archive: shrunk into the bottom left corner, and hidden
    @State private var isFlyingToArchive = false
    @State private var isMixHidden = false
    /// How far the main block is scrolled; the further, the darker and blurrier the background
    @State private var scrollOffset: CGFloat = 0

    // The sidebars together take half the window: Mixes 40% of that, Sounds 60%
    private func mixesWidth(_ window: CGFloat) -> CGFloat { window * 0.2 }
    private func soundsWidth(_ window: CGFloat) -> CGFloat { window * 0.3 }
    /// The Sounds column is a shade lighter than the Mixes column, and the selected mix joins it
    static let soundsBackground = Color(red: 44 / 255, green: 44 / 255, blue: 46 / 255)
    private static let ambientAnimation = Animation.easeInOut(duration: 0.25)
    /// Room for the window's traffic lights, as the title bar is hidden
    private static let titleBarInset: CGFloat = 28
    private static let maxVisibleSounds = 3
    /// Below the mix, where the sounds that don't fit begin
    private static let bottomInset: CGFloat = 40
    /// Below the last sound once the rest has been scrolled up: clear of the bottom blur
    private static let endInset: CGFloat = 72
    /// Distance of the corner buttons from the top of the window
    static let cornerInset: CGFloat = 16
    /// Distance of the sidebar titles from the top
    static let titleInset: CGFloat = 44
    /// The sidebars' outer right corners follow the window's
    private static let windowCornerRadius: CGFloat = 16
    private static let sidebarShape = UnevenRoundedRectangle(bottomTrailingRadius: windowCornerRadius,
                                                              topTrailingRadius: windowCornerRadius,
                                                              style: .continuous)

    private var soundPlayer: SoundPlayer { model.soundPlayer }

    var body: some View {
        GeometryReader { proxy in
            let window = proxy.size.width
            ZStack(alignment: .topLeading) {
                // Behind the whole window, so it never resizes as the columns come and go
                CenteredNebula(meter: soundPlayer.meter, isPaused: soundPlayer.isPaused,
                          sounds: soundPlayer.activeSounds, volumes: soundPlayer.volumes,
                          envelopes: soundPlayer.envelopes,
                          glassFrames: isAmbientMode ? [] : Array(pillFrames.frames.values),
                          // Centred on the main block, or on the whole window without the sidebars
                          centerX: isAmbientMode ? window / 2 : window * 3 / 4)
                    .background(.black)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: toggleAmbientMode)

                HStack(spacing: 0) {
                    // They slide out of the way rather than leave the layout, so nothing else moves
                    HStack(spacing: 0) {
                        mixesColumn
                            .frame(width: mixesWidth(window))
                            .zIndex(1)
                        soundsColumn
                            .frame(width: soundsWidth(window))
                            .zIndex(1)
                    }
                    .offset(x: isAmbientMode ? -window / 2 : 0)
                    .opacity(isAmbientMode ? 0 : 1)
                    .allowsHitTesting(!isAmbientMode)
                    detail(window: window)
                }
            }
        }
        .frame(minWidth: 1200, minHeight: 640)
        .background(.black)
        .ignoresSafeArea()
        .onChange(of: soundPlayer.currentVolumes) { _, volumes in
            model.mixChanged(volumes)
        }
        .sheet(isPresented: $isArchivePresented) {
            MacArchiveSheet(presets: model.presets, close: { isArchivePresented = false })
                .frame(width: 560, height: 640)
                .presentationBackground(Color.sheetBackground)
        }
        .sheet(item: $presetEdit) { edit in
            MacPresetEditor(edit: edit, defaultName: model.defaultPresetName, onDone: { name, icon in
                withAnimation(.snappy) {
                    if let preset = edit.preset {
                        model.presets.rename(preset, to: name)
                        model.presets.setIcon(icon, for: preset)
                    } else {
                        let preset = model.presets.add(name: name, volumes: soundPlayer.currentVolumes)
                        model.presets.setIcon(icon, for: preset)
                        // From now on edits go to the new preset
                        model.selectedPresetID = preset.id
                    }
                }
            }, close: { presetEdit = nil })
            .frame(width: 560, height: 680)
            .presentationBackground(Color.sheetBackground)
        }
    }

    // MARK: - Columns

    private var mixesColumn: some View {
        ZStack(alignment: .bottomLeading) {
            ScrollView {
                Text("Mixes")
                    .font(MixListView.titleFont)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 30)
                    .padding(.top, Self.titleInset)
                    .padding(.bottom, 4)
                MacMixesList(presets: model.presets.presets,
                             customSounds: model.customSounds,
                             selection: Binding(get: { model.currentIndex },
                                                set: { model.select(index: $0, paging: false) }),
                             onEdit: { presetEdit = PresetEdit(preset: $0) })
                    // Room for the Create button below
                    .padding(.bottom, 16 + 44 + 16)
            }
            .scrollIndicators(.hidden)

            Button {
                withAnimation(.easeInOut(duration: 0.4)) { _ = model.createPreset() }
            } label: {
                Label("Create mix", systemImage: "plus")
                    .font(.body)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .glass(in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, 16)
            .padding(.bottom, 16)
        }
        .background(Color.sheetBackground)
    }

    private var soundsColumn: some View {
        AllSoundsSheet(soundPlayer: soundPlayer, isPanel: true)
        .clipShape(Self.sidebarShape)
        .background(Self.soundsBackground, in: Self.sidebarShape)
    }

    // MARK: - Main block

    private func detail(window: CGFloat) -> some View {
        // Once the sounds below are pulled up, the background behind them darkens and blurs
        let dim = min(scrollOffset / (MixListView.rowHeight * 2), 1)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.4))
                .opacity(isAmbientMode ? 0 : dim)
                .allowsHitTesting(false)
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        // The mix down to its third sound fills the window, sitting at the bottom;
                        // the sounds after that wait below the screen edge, to be scrolled to
                        VStack(spacing: 0) {
                            // Empty space above the mix: a click on it hides everything but the background
                            Color.clear
                                .frame(maxHeight: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture(perform: toggleAmbientMode)
                            mix(height: proxy.size.height)
                                .frame(maxWidth: ContentColumn.width)
                                // Archiving sends the mix up into the Archive button's corner
                                .scaleEffect(isFlyingToArchive ? 0.05 : 1, anchor: .bottom)
                                .offset(x: isFlyingToArchive ? window / 4 - 38 : 0,
                                        y: isFlyingToArchive ? 100 - proxy.size.height : 0)
                        }
                        // The fourth sound starts 40 pt above the bottom edge, straight under the third
                        .frame(minHeight: proxy.size.height - Self.titleBarInset - Self.bottomInset)
                        moreSounds(height: proxy.size.height)
                            .frame(maxWidth: ContentColumn.width)
                        // Scrolled to the end, the last sound rests above the blurred zone
                        Color.clear.frame(height: soundPlayer.activeSounds.count > Self.maxVisibleSounds
                                          ? Self.endInset : Self.bottomInset)
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(isMixHidden ? 0 : 1)
                    .padding(.top, Self.titleBarInset)
                }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                    scrollOffset = max(offset, 0)
                }
                .environment(\.pillFrames, pillFrames)
            }
            .opacity(isAmbientMode ? 0 : 1)
            .allowsHitTesting(!isAmbientMode)

            Button(action: toggleAmbientMode) {
                Image(systemName: "arrow.down.left.and.arrow.up.right")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glass(in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, Self.cornerInset)
            .padding(.leading, 16)
            .opacity(isAmbientMode ? 0 : 1)
            .allowsHitTesting(!isAmbientMode)
            .accessibilityLabel("Hide controls")

            // The archive, at the opposite corner and in the same style
            Button { isArchivePresented = true } label: {
                Image(systemName: "archivebox")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .glass(in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, Self.cornerInset)
            .padding(.trailing, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .opacity(isAmbientMode ? 0 : 1)
            .allowsHitTesting(!isAmbientMode)
            .accessibilityLabel("Archive")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func toggleAmbientMode() {
        withAnimation(Self.ambientAnimation) { isAmbientMode.toggle() }
    }

    private func mix(height: CGFloat) -> some View {
        let active = soundPlayer.activeSounds
        return VStack(spacing: 16) {
            // Swapped in place when another mix is picked
            header
                .transaction { $0.animation = nil }
            Group {
                actions
                sounds(active.prefix(Self.maxVisibleSounds), height: height)
            }
            .animation(.easeInOut(duration: 0.3), value: soundPlayer.activeSounds)
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            Button {
                if let preset = model.currentPreset { presetEdit = PresetEdit(preset: preset) }
            } label: {
                Image(systemName: model.icon)
                    .font(MixListView.titleFont)
                    .imageScale(.medium)
                    .frame(height: MixListView.iconHeight)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Mix icon")
            Button {
                if let preset = model.currentPreset { presetEdit = PresetEdit(preset: preset) }
            } label: {
                Text(model.title)
                    .font(MixListView.titleFont)
                    // Every name at the size Custom has; a long one is cut, not shrunk
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        // Custom's icon and name can't be changed
        .allowsHitTesting(model.currentPreset != nil)
    }

    @ViewBuilder
    private var actions: some View {
        if soundPlayer.activeSounds.isEmpty {
            VStack(spacing: 16) {
                if let preset = model.currentPreset {
                    // An empty preset can still be archived
                    Button { archive(preset) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "archivebox.fill")
                            Text("Archive")
                        }
                    }
                    .buttonStyle(PillButtonStyle(horizontalPadding: 20, tint: .archive))
                }
                Text("Select any sound")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 6) {
                Button { soundPlayer.togglePlayback() } label: {
                    Image(systemName: soundPlayer.isPaused ? "play.fill" : "pause.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PillButtonStyle(isCircle: true, isHighlighted: soundPlayer.isPaused))
                .accessibilityLabel(soundPlayer.isPaused ? "Play" : "Pause")

                Button { isTimerPresented = true } label: {
                    if let remaining = model.timer.remaining {
                        Text(remaining.timerButtonString)
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "timer")
                                .font(.callout)
                            Text("Timer")
                        }
                    }
                }
                .buttonStyle(PillButtonStyle(horizontalPadding: 20,
                                             tint: model.timer.remaining == nil ? nil : .timerActive))
                .animation(.snappy, value: model.timer.remaining)
                .popover(isPresented: $isTimerPresented, arrowEdge: .top) {
                    TimerPopover(timer: model.timer)
                }

                if let preset = model.currentPreset {
                    Button { archive(preset) } label: {
                        Image(systemName: "archivebox.fill")
                    }
                    .buttonStyle(PillButtonStyle(isCircle: true, tint: .archive))
                    .accessibilityLabel("Archive mix")
                } else {
                    Button("Save") { presetEdit = PresetEdit(preset: nil) }
                        .buttonStyle(PillButtonStyle(horizontalPadding: 20))
                }
            }
        }
    }

    /// Rows of the first sounds, which stay in the window
    private func sounds(_ shown: ArraySlice<Sound>, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(shown) { sound in
                soundRow(sound, hasSeparator: sound != soundPlayer.activeSounds.first, height: height)
            }
        }
        .padding(.top, 8)
    }

    /// Sounds from the fourth on, below the window's bottom edge
    private func moreSounds(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(soundPlayer.activeSounds.dropFirst(Self.maxVisibleSounds))) { sound in
                soundRow(sound, hasSeparator: true, height: height)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: soundPlayer.activeSounds)
    }

    private func soundRow(_ sound: Sound, hasSeparator: Bool, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            if hasSeparator {
                Rectangle()
                    .fill(Color.mixSeparator)
                    .frame(height: 1)
                    .padding(.horizontal, 16)
            }
            HStack(spacing: 0) {
                SoundVolumeRow(
                    sound: sound,
                    volume: Binding(get: { soundPlayer.volume(of: sound) },
                                    set: { soundPlayer.setVolume($0, for: sound) }),
                    // The third row stays sharp; from there to the edge the rows blur
                    bottomFadeHeight: Self.bottomInset + MixListView.rowHeight / 2 + 8,
                    windowHeight: height)
                Button {
                    withAnimation(.snappy) { soundPlayer.toggle(sound) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(sound.name)")
            }
        }
        .transition(.opacity)
    }

    /// The mix shrinks into the Archive button's corner, then the next mix fades in.
    private func archive(_ preset: Preset) {
        guard !isFlyingToArchive else { return }
        withAnimation(.easeIn(duration: 0.35)) {
            isFlyingToArchive = true
            isMixHidden = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(360))
            // The next mix takes the place while nothing is visible
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { isFlyingToArchive = false }
            withAnimation(.easeInOut(duration: 0.4)) { model.archive(preset) }
            try? await Task.sleep(for: .milliseconds(100))
            withAnimation(.easeOut(duration: 0.25)) { isMixHidden = false }
        }
    }
}

/// Sleep timer under the Timer button: pick a duration, or extend or cancel the running one.
private struct TimerPopover: View {
    @ObservedObject var timer: CountdownTimer

    var body: some View {
        VStack(spacing: 14) {
            if let remaining = timer.remaining {
                Text("Sleep timer")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(remaining.spelledDuration)
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .foregroundStyle(PillTint.timerActive.label)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: remaining)
                chips(TimerSheet.extensionOptions) { timer.add(seconds: $0) }
                Button("Cancel timer") {
                    withAnimation(.snappy) { timer.cancel() }
                }
                .buttonStyle(.plain)
                .font(.callout.weight(.medium))
                .foregroundStyle(PillTint.timerActive.label)
            } else {
                Text("Sleep timer")
                    .font(.headline)
                chips(TimerSheet.durationOptions) { seconds in
                    withAnimation(.snappy) { timer.start(seconds: seconds) }
                }
            }
        }
        .padding(18)
        .frame(width: 280)
    }

    private func chips(_ options: [(String, Int)], action: @escaping (Int) -> Void) -> some View {
        WrappingHStack(alignment: .center, horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(options, id: \.1) { option in
                Button(option.0) { action(option.1) }
                    .buttonStyle(MenuChipStyle())
            }
        }
    }
}

/// The Mixes column: Custom, a divider and the saved mixes.
/// The selected mix reaches the column's right edge in the Sounds column's colour, so the two
/// read as one surface and the sounds seem to come out of the mix.
private struct MacMixesList: View {
    let presets: [Preset]
    let customSounds: [Sound]
    /// 0 is the user's own mix, then the presets in order
    @Binding var selection: Int
    var onEdit: (Preset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(index: 0, icon: Preset.customIcon, name: "Custom", sounds: customSounds)
            divider
            ForEach(Array(presets.enumerated()), id: \.element.id) { offset, preset in
                row(index: offset + 1, icon: preset.symbol, name: preset.name, sounds: preset.sounds.map(\.sound))
                    .contextMenu {
                        Button { onEdit(preset) } label: {
                            Label("Edit name and icon", systemImage: "pencil")
                        }
                    }
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.mixSeparator)
            .frame(height: 1)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
    }

    private func row(index: Int, icon: String, name: String, sounds: [Sound]) -> some View {
        let isSelected = selection == index
        return Button {
            selection = index
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                    Text(sounds.isEmpty ? "No sounds" : sounds.map(\.name).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
            }
            .padding(.leading, 20)
            .padding(.trailing, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Rounded on the left only; the right edge runs into the Sounds column
            .background {
                if isSelected {
                    // Taller than the row by the curve's radius above and below
                    SelectedMixShape(cornerRadius: 14, flare: 16)
                        .fill(MacContentView.soundsBackground)
                        .padding(.vertical, -16)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MixRowStyle(dimsWhenPressed: !isSelected))
        .foregroundStyle(.primary)
        .padding(.leading, 10)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Row of a mix: dims while pressed, except the selected one, which gives no feedback.
private struct MixRowStyle: ButtonStyle {
    let dimsWhenPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(dimsWhenPressed && configuration.isPressed ? 0.6 : 1)
    }
}

/// Background of the selected mix: rounded on the left, and on the right it runs into the Sounds
/// column, flaring out above and below the row in a smooth curve instead of a corner.
private struct SelectedMixShape: Shape {
    let cornerRadius: CGFloat
    /// Radius of the curves where the row meets the Sounds column
    let flare: CGFloat

    func path(in rect: CGRect) -> Path {
        let k: CGFloat = 0.5523
        let r = cornerRadius, f = flare
        let top = rect.minY + f, bottom = rect.maxY - f
        let left = rect.minX, right = rect.maxX
        var p = Path()
        // Down the Sounds column's edge, curving into the row's top
        p.move(to: CGPoint(x: right, y: top - f))
        p.addCurve(to: CGPoint(x: right - f, y: top),
                   control1: CGPoint(x: right, y: top - f + k * f),
                   control2: CGPoint(x: right - f + k * f, y: top))
        p.addLine(to: CGPoint(x: left + r, y: top))
        p.addCurve(to: CGPoint(x: left, y: top + r),
                   control1: CGPoint(x: left + r - k * r, y: top),
                   control2: CGPoint(x: left, y: top + r - k * r))
        p.addLine(to: CGPoint(x: left, y: bottom - r))
        p.addCurve(to: CGPoint(x: left + r, y: bottom),
                   control1: CGPoint(x: left, y: bottom - r + k * r),
                   control2: CGPoint(x: left + r - k * r, y: bottom))
        p.addLine(to: CGPoint(x: right - f, y: bottom))
        p.addCurve(to: CGPoint(x: right, y: bottom + f),
                   control1: CGPoint(x: right - f + k * f, y: bottom),
                   control2: CGPoint(x: right, y: bottom + f - k * f))
        p.closeSubpath()
        return p
    }
}

private enum ContentColumn {
    /// Widest the mix's title, buttons and sounds get, as on iPad
    static let width: CGFloat = 520
}
#endif
