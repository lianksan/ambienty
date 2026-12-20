import SwiftUI

/// Scrollable content of the main screen: empty space, title, playback actions and the mix,
/// built as a List so sound rows get native swipe-to-delete.
struct MixListView: View {
    @ObservedObject var soundPlayer: SoundPlayer
    @ObservedObject var timer: CountdownTimer
    var topSpace: CGFloat
    var bottomSpace: CGFloat
    var title: String
    /// Icon shown above the title
    var icon: String
    /// Tapping the icon picks another one; nil for the user's own mix, whose icon is fixed
    var onIcon: (() -> Void)?
    var onTimer: () -> Void
    var onSave: () -> Void
    /// Set while a saved preset plays: tapping the title renames it
    var onRename: (() -> Void)?
    /// Where the title sits on screen, for the archive animation
    var onTitleFrame: ((CGRect) -> Void)?
    /// Set while a saved preset plays: the Save button turns into Archive
    var onArchive: (() -> Void)?
    /// Hides the title while a copy of the old one flies away from its place
    var isTitleHidden = false
    var onTapBackground: () -> Void
    /// Horizontal drag over the empty space, in screen points, while the finger moves
    var onPageDrag: (CGFloat) -> Void
    /// Drag released: translation and predicted end translation
    var onPageDragEnd: (_ translation: CGFloat, _ predicted: CGFloat) -> Void
    /// Highest the title may go once every sound shows; more sounds than fit scroll under it
    var extendedTop: CGFloat
    /// Height of the title, buttons and every sound
    var contentHeight: CGFloat
    /// Height of the list on screen
    var viewportHeight: CGFloat
    /// 0 at rest ... 1 once the sounds have scrolled up over the background
    @Binding var scrollProgress: CGFloat

    /// Counts taps on Custom's icon or name, each one shakes them
    @State private var headerWiggles = 0

    static let headerHeight: CGFloat = 53 + 16 + 56 + 20
    /// Without sounds the hint sits closer to the title and the bottom
    static let emptyHeaderHeight: CGFloat = 53 + 8 + 28 + 8
    /// Extra height the preset icon adds above the title
    static let iconHeight: CGFloat = 53
    /// Extra height the Archive button adds above the hint of a preset without sounds;
    /// the hint also loses its pull towards the title
    static let emptyArchiveHeight: CGFloat = 8 + 56 + 16
    static let rowHeight: CGFloat = 52
    /// Mix icon and name: SF Pro Bold 44 pt, larger than any text style; fixed, since the layout
    /// above is computed from `iconHeight`
    static let titleFont = Font.system(size: 44, weight: .bold)
    /// Buttons and the empty-state hint swap without overlapping: the old one goes first
    private static let swapTransition = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.15)),
        removal: .opacity.animation(.easeOut(duration: 0.15)))
    /// Blur of a row that sits at the very bottom edge
    nonisolated static let maxBottomBlur: CGFloat = 8

    /// Scroll that reveals every sound, still sitting on the bottom: the list's end, or as far as
    /// brings the title up to `extendedTop` when there are more sounds than fit on screen
    private var extendedOffset: CGFloat {
        let end = topSpace + contentHeight + bottomSpace - viewportHeight
        return max(min(end, topSpace - extendedTop), 0)
    }

    var body: some View {
        List {
            // Empty space above the controls; tapping it enters fullscreen
            Color.clear
                .frame(height: topSpace.isFinite ? max(topSpace, 0) : 0)
                // Controls glide to their new place as sounds come and go
                .animation(.easeInOut(duration: 0.4), value: topSpace)
                .contentShape(Rectangle())
                .onTapGesture(perform: onTapBackground)
                // Sideways only, so a vertical swipe here still scrolls the list
                .sidewaysPan(onChanged: onPageDrag, onEnded: onPageDragEnd)
                // Released anywhere between, the list settles showing either the first sounds or all of them
                .twoStopSnap(extendedOffset: extendedOffset)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { y in
                    // y is 0 at rest and goes negative as the content scrolls up
                    scrollProgress = min(max(-y / 240, 0), 1)
                }
                .plainListRow()

            header
                // Swiping over the title and buttons switches items too; taps still reach the buttons.
                // The shape makes the gaps between them catch the swipe as well
                .contentShape(Rectangle())
                .sidewaysPan(onChanged: onPageDrag, onEnded: onPageDragEnd)
                .plainListRow()

            let sounds = soundPlayer.activeSounds
            ForEach(sounds) { sound in
                // Separators are rows of their own between the sounds, so they stay put
                // while a sound row slides aside for its swipe actions
                if sound != sounds.first {
                    Rectangle()
                        .fill(Color.mixSeparator)
                        .frame(height: 1)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                SoundVolumeRow(
                    sound: sound,
                    volume: Binding(get: { soundPlayer.volume(of: sound) },
                                    set: { soundPlayer.setVolume($0, for: sound) }),
                    bottomFadeHeight: bottomSpace,
                    windowHeight: viewportHeight
                )
                // Full width with the padding inside, so the slider knob and the blur aren't cut
                // at the sides
                .plainListRow()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .transition(.opacity)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        withAnimation(.snappy) {
                            soundPlayer.toggle(sound)
                        }
                    } label: {
                        Label("Delete", systemImage: "trash.fill")
                    }
                }
            }

            // Room for the All sounds button, the list scrolls underneath it
            Color.clear
                .frame(height: bottomSpace)
                .plainListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
    }

    private var header: some View {
        VStack(spacing: 16) {
            VStack(spacing: 0) {
                Button {
                    if let onIcon { onIcon() } else { headerWiggles += 1 }
                } label: {
                    Image(systemName: icon)
                        // Same size as the title, in a box as tall as its line
                        .font(MixListView.titleFont)
                        .foregroundStyle(.primary)
                        .frame(height: Self.iconHeight)
                        // Switching mixes swaps the icon at once, without a transition
                        .transaction(value: icon) { $0.animation = nil }
                        .contentShape(Rectangle())
                }
                .buttonStyle(HeaderPressStyle(scales: onIcon != nil))
                .accessibilityLabel("Mix icon")
                    .accessibilityAddTraits(onIcon == nil ? [] : .isButton)
                    .accessibilityHint(onIcon == nil ? "" : "Changes the icon")

                Button {
                    if let onRename { onRename() } else { headerWiggles += 1 }
                } label: {
                    Text(title)
                        .font(MixListView.titleFont)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HeaderPressStyle(scales: onRename != nil))
                .accessibilityAddTraits(onRename == nil ? [] : .isButton)
                    .accessibilityHint(onRename == nil ? "" : "Renames the mix")
            }
            // Icon and name vanish at once under the flying copy, and fade back in once it has landed
            .opacity(isTitleHidden ? 0 : 1)
            .animation(isTitleHidden ? nil : .easeIn(duration: 0.25), value: isTitleHidden)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onTitleFrame?($0) }
            // Custom's icon and name can't be changed: a tap shakes them instead
            .keyframeAnimator(initialValue: CGFloat(0), trigger: headerWiggles) { content, x in
                content.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(8, duration: 0.07)
                    CubicKeyframe(-7, duration: 0.09)
                    CubicKeyframe(5, duration: 0.08)
                    CubicKeyframe(-3, duration: 0.07)
                    CubicKeyframe(0, duration: 0.07)
                }
            }

            if soundPlayer.activeSounds.isEmpty {
                // Nothing to play, pause or save yet
                let emptyArchive = onIcon == nil ? nil : onArchive
                VStack(spacing: 16) {
                    // An empty preset can still be archived
                    if let emptyArchive {
                        Button(action: emptyArchive) {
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
                        .frame(height: 28)
                }
                .padding(.top, emptyArchive == nil ? -8 : 0)
                .transition(Self.swapTransition)
            } else {
                HStack(spacing: 6) {
                    Button {
                        soundPlayer.togglePlayback()
                    } label: {
                        Image(systemName: soundPlayer.isPaused ? "play.fill" : "pause.fill")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(PillButtonStyle(isCircle: true, isHighlighted: soundPlayer.isPaused))
                    .accessibilityLabel(soundPlayer.isPaused ? "Play" : "Pause")

                    Button(action: onTimer) {
                        if let remaining = timer.remaining {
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
                                                 tint: timer.remaining == nil ? nil : .timerActive))
                    .animation(.snappy, value: timer.remaining)

                    if let onArchive {
                        archiveButton(action: onArchive)
                    } else {
                        Button("Save", action: onSave)
                            .buttonStyle(PillButtonStyle(horizontalPadding: 20))
                    }
                }
                .transition(Self.swapTransition)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, soundPlayer.activeSounds.isEmpty ? 8 : 20)
    }

    private func archiveButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "archivebox.fill")
        }
        .buttonStyle(PillButtonStyle(isCircle: true, tint: .archive))
        .accessibilityLabel("Archive mix")
    }
}

/// A sound in the mix with a native volume slider; swipe left to delete.
struct SoundVolumeRow: View {
    let sound: Sound
    @Binding var volume: Float
    /// Zone at the bottom of the screen where the row blurs progressively
    var bottomFadeHeight: CGFloat
    /// Height of the window: the list fills it, so the zone ends at its bottom edge
    var windowHeight: CGFloat

    /// Mute, normal and maximum volume pull the slider in when it comes close
    private static let magneticPoints: [Float] = [0, 1, SoundPlayer.maxVolume]
    private static let magneticRange: Float = 0.05

    private var snappedPoint: Float? {
        Self.magneticPoints.first { $0 == volume }
    }

    private var magneticVolume: Binding<Float> {
        Binding(get: { volume }, set: { value in
            let point = Self.magneticPoints.first { abs($0 - value) <= Self.magneticRange }
            volume = point ?? value
        })
    }

    var body: some View {
        // Name and slider split the row in half
        HStack(spacing: 4) {
            HStack(spacing: 4) {
                SoundGlyph(sound: sound)
                    .frame(width: 26)
                Text(sound.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Slider(value: magneticVolume, in: 0...SoundPlayer.maxVolume)
                .tint(.primary)
                .accessibilityLabel("\(sound.name) volume")
                .accessibilityValue("\(Int((volume * 100).rounded()))%")
                .frame(maxWidth: .infinity)
                // A light tap each time the slider settles on a magnetic point
                .sensoryFeedback(.impact(weight: .light), trigger: snappedPoint) { _, point in point != nil }
        }
        .foregroundStyle(.primary)
        // Content of rows sinking into the bottom zone blurs more the deeper they are
        .visualEffect { [bottomFadeHeight, windowHeight] content, proxy in
            // Global space is the window's, also in a resized iPad window
            let fadeTop = windowHeight - bottomFadeHeight
            // No zone, no blur
            let depth = bottomFadeHeight > 0
                ? min(max((proxy.frame(in: .global).midY - fadeTop) / bottomFadeHeight, 0), 1) : 0
            return content.blur(radius: depth * MixListView.maxBottomBlur)
        }
        // No card behind the rows: they sit straight on the darkened, blurred background.
        // Not clipped, so the knob at either end and the blur keep their edges
        .frame(height: MixListView.rowHeight)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
    }
}

extension View {
    /// Scroll settles at the first sounds or at all of them (iOS only)
    func twoStopSnap(extendedOffset: CGFloat) -> some View {
        #if os(iOS)
        background(TwoStopSnap(extendedOffset: extendedOffset))
        #else
        self
        #endif
    }

    /// Sideways pan that pages between mixes (iOS only)
    func sidewaysPan(onChanged: @escaping (CGFloat) -> Void,
                     onEnded: @escaping (_ translation: CGFloat, _ predicted: CGFloat) -> Void) -> some View {
        #if os(iOS)
        gesture(SidewaysPan(onChanged: onChanged, onEnded: onEnded))
        #else
        self
        #endif
    }
}

#if os(iOS)
/// Scroll settles either at the top (the first sounds) or at `extendedOffset` (all sounds);
/// past that, mixes too long for the screen scroll freely.
/// `List` ignores `scrollTargetBehavior`, so this works on its own UIKit scroll view: when the
/// finger lifts, it projects the throw the way UIKit does and settles at the nearer of the two.
private struct TwoStopSnap: UIViewRepresentable {
    var extendedOffset: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.isUserInteractionEnabled = false
        view.onScrollView = { [coordinator = context.coordinator] in coordinator.attach($0) }
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {
        context.coordinator.extendedOffset = extendedOffset
    }

    /// Finds the scroll view it sits in once it is on screen.
    final class FinderView: UIView {
        var onScrollView: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            if let scrollView = view as? UIScrollView { onScrollView?(scrollView) }
        }
    }

    final class Coordinator: NSObject {
        var extendedOffset: CGFloat = 0
        private weak var scrollView: UIScrollView?

        func attach(_ scrollView: UIScrollView) {
            guard scrollView !== self.scrollView else { return }
            self.scrollView?.panGestureRecognizer.removeTarget(self, action: nil)
            self.scrollView = scrollView
            scrollView.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended, let scrollView, extendedOffset > 0 else { return }
            let top = -scrollView.adjustedContentInset.top
            let offset = scrollView.contentOffset.y - top
            // Where UIKit's normal deceleration would stop
            let rate = UIScrollView.DecelerationRate.normal.rawValue
            let velocity = -pan.velocity(in: scrollView).y / 1000
            let projected = offset + velocity * rate / (1 - rate)
            // Further down a long mix it scrolls freely
            guard offset < extendedOffset || projected < extendedOffset else { return }
            let target = projected < extendedOffset / 2 ? 0 : extendedOffset
            // After UIKit starts its own deceleration, which this replaces
            DispatchQueue.main.async {
                scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: target + top), animated: true)
            }
        }
    }
}

/// Paging over the title and action buttons: a UIKit pan that only starts on sideways
/// movement, so it beats the buttons to a swipe yet leaves taps and vertical scrolling alone.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ predicted: CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        // Window space: the list moves with the drag, so local translation would feed back on itself
        let dx = recognizer.translation(in: nil).x
        switch recognizer.state {
        case .began, .changed:
            onChanged(dx)
        case .ended, .cancelled:
            // Same lookahead as SwiftUI's predicted end translation
            onEnded(dx, dx + recognizer.velocity(in: nil).x * 0.25)
        default:
            break
        }
    }
}
#endif

/// Glass capsule at the bottom that opens the full sound library (Figma "All sounds", 142:6930).
struct AllSoundsButton: View {
    /// 20 pt above and below the 28 pt Title 2 line
    static let height: CGFloat = 68
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "music.quarternote.3")
                    .font(.title3.weight(.semibold))
                Text("All sounds")
                    .font(.title2.bold())
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 32)
            .frame(height: Self.height)
            .contentShape(Capsule())
            .glass(in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct PillButtonStyle: ButtonStyle {
    var isCircle = false
    var horizontalPadding: CGFloat = 0
    /// Solid white with a dark label, e.g. the play button while paused
    var isHighlighted = false
    /// Coloured variant: label and background colour, e.g. a running timer
    var tint: PillTint?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .foregroundStyle(tint?.label ?? (isHighlighted ? Color.backgroundBase : .primary))
            .frame(width: isCircle ? 56 : nil, height: 56)
            .padding(.horizontal, isCircle ? 0 : horizontalPadding)
            .background(tint?.background ?? (isHighlighted ? Color.primary : Color.fillSystem), in: Capsule())
            // A material here can't see the background from inside the list, so the background
            // blurs itself under the button instead
            .modifier(PillBlurReporter())
            .animation(.snappy, value: tint)
            .animation(.snappy, value: isHighlighted)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Where the pill buttons are on screen, so the background behind them can blur exactly under each one.
@Observable
final class PillFrames {
    var frames: [UUID: CGRect] = [:]
}

extension EnvironmentValues {
    @Entry var pillFrames: PillFrames?
}

/// Reports a pill's frame while it is on screen.
private struct PillBlurReporter: ViewModifier {
    @Environment(\.pillFrames) private var pillFrames
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pillFrames?.frames[id] = $0 }
            .onDisappear { pillFrames?.frames[id] = nil }
    }
}

struct PillTint: Equatable {
    let label: Color
    let background: Color

    // System accents over a translucent fill of the same colour, as in the design
    static let timerActive = PillTint(label: .orange, background: .orange.opacity(0.15))
    /// Red over a translucent red fill, as before
    static let archive = PillTint(label: Color(red: 0xff / 255, green: 0x7b / 255, blue: 0x7b / 255),
                                  background: Color(red: 0xff / 255, green: 0x7a / 255, blue: 0x7a / 255).opacity(0.3))
}

extension Color {
    static let mixSeparator = Color.white.opacity(0.12)
}

extension View {
    /// Inline title of a sheet, drawn at 17 pt; the navigation title stays for VoiceOver.
    func sheetTitle(_ title: String) -> some View {
        self
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(SheetHeader.titleFont)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }

    /// Liquid Glass that reacts to touch.
    func glass<S: Shape>(in shape: S) -> some View {
        Group {
            if #available(iOS 26, macOS 26, *) {
                self.glassEffect(.regular.interactive(), in: shape)
            } else {
                // Before Liquid Glass: a frosted material
                self.background(.ultraThinMaterial, in: shape)
            }
        }
    }

    /// List row without insets, background or separator.
    func plainListRow() -> some View {
        self
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Fonts of sheet headers: Headline titles and icons, 17 pt text buttons like the system bar.
enum SheetHeader {
    static let titleFont = Font.headline
    static let buttonFont = Font.system(size: 17, weight: .medium)
    #if os(iOS)
    static let iconConfiguration = UIImage.SymbolConfiguration(textStyle: .headline)
    #endif
}

/// Text button for a sheet header.
struct SheetTextButton: View {
    let title: String
    var action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(SheetHeader.buttonFont)
        }
    }
}

/// Icon button for a sheet header.
struct SheetIconButton: View {
    let systemImage: String
    var role: ButtonRole?
    var action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            #if os(iOS)
            // The bar swaps a font for its own glyph size, but keeps a symbol configured up front
            Image(uiImage: UIImage(systemName: systemImage, withConfiguration: SheetHeader.iconConfiguration)
                  ?? UIImage())
                .renderingMode(.template)
            #else
            Image(systemName: systemImage)
            #endif
        }
    }
}

/// Close button of a sheet, with the header's icon size.
struct SheetCloseButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // A plain button, since the system close role draws its own larger glyph
        SheetIconButton(systemImage: "xmark") { dismiss() }
            .accessibilityLabel("Close")
    }
}

/// Mix icon and name in the header: they shrink a little while pressed, if they do anything.
private struct HeaderPressStyle: ButtonStyle {
    var scales: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(scales && configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.5), value: configuration.isPressed)
    }
}
