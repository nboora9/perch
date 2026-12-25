import AppKit
import SwiftUI

/// The macOS lock screen covers every app window, the island's included. SkyLight (private)
/// can give a window its own space above the lock screen; that's how the island stays on
/// the notch while the Mac is locked. Looked up at runtime: if a macOS release removes any
/// of these calls, the lock-screen island simply doesn't appear (Feature Health says so).
enum SkyLight {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func fn<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }
    private static let mainConnection = fn("SLSMainConnectionID", MainConnection.self)
    private static let spaceCreate = fn("SLSSpaceCreate", SpaceCreate.self)
    private static let spaceSetLevel = fn("SLSSpaceSetAbsoluteLevel", SpaceSetLevel.self)
    private static let showSpaces = fn("SLSShowSpaces", ShowSpaces.self)
    private static let addWindows = fn("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self)

    static var isAvailable: Bool {
        mainConnection != nil && spaceCreate != nil && spaceSetLevel != nil && showSpaces != nil && addWindows != nil
    }

    /// One space above the lock screen, made the first time a window needs it.
    private static let lockSpace: (connection: Int32, space: UInt64)? = {
        guard isAvailable, let mainConnection, let spaceCreate, let spaceSetLevel, let showSpaces else { return nil }
        let connection = mainConnection()
        let space = spaceCreate(connection, 1, 0)
        guard space != 0 else { return nil }
        _ = spaceSetLevel(connection, space, 100)
        _ = showSpaces(connection, [space] as CFArray)
        return (connection, space)
    }()

    /// Moves `window` into the space above the lock screen. False if that isn't possible.
    @discardableResult
    static func placeAboveLockScreen(_ window: NSWindow) -> Bool {
        guard let lockSpace, let addWindows else { return false }
        return addWindows(lockSpace.connection, lockSpace.space, [window.windowNumber] as CFArray, 7) == 0
    }
}

/// What the island may show on the lock screen: only what macOS shows there itself. Anyone
/// can see a locked Mac, so the Shelf, calendar, alert contents and personal widgets stay off.
final class LockIslandModel: ObservableObject {
    @Published var visible = false
    @Published var expanded = false
}

/// The island on the lock screen, one per display with an island.
final class LockIsland {
    let window: NotchWindow
    let host: HitTestHostingView<AnyView>
    let model = LockIslandModel()
    private let state: IslandState
    /// The controller owns the window's click-through (ClickThrough.shouldIgnore); it hears of region changes here.
    var onRegionChange: (() -> Void)?
    var isShown: Bool { model.visible }

    init(screen: NSScreen, state: IslandState, environment: (AnyView) -> AnyView) {
        self.state = state
        host = HitTestHostingView(rootView: AnyView(EmptyView()))
        host.autoresizingMask = [.width, .height]
        window = NotchWindow(screen: screen, content: host)
        window.isLockScreenIsland = true
        let model = self.model
        host.rootView = environment(AnyView(LockIslandView(onSize: { [weak self] size in self?.updateHitRegion(size) })
            .environmentObject(model)))
        window.alphaValue = 0
        window.orderFrontRegardless()
        SkyLight.placeAboveLockScreen(window)
    }

    func show(_ shown: Bool) {
        model.expanded = false
        model.visible = shown
        window.alphaValue = shown ? 1 : 0
        // The controller decides whether a shown copy takes clicks; hiding always lets them through.
        if !shown { window.ignoresMouseEvents = true }
        if shown { window.orderFrontRegardless() }
    }

    private func updateHitRegion(_ size: CGSize) {
        let bounds = window.frame.size
        host.interactiveFrame = CGRect(x: (bounds.width - size.width) / 2, y: bounds.height - size.height,
                                       width: size.width, height: size.height)
        onRegionChange?()
    }
}

/// The lock-screen island: levels and charging as they change, AirPods connecting, a running
/// timer, and Now Playing with its controls (a click opens them out).
struct LockIslandView: View {
    var onSize: (CGSize) -> Void = { _ in }
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var model: LockIslandModel
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var center: ActivityCenter
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var calendar: CalendarService

    private enum Content: Equatable { case none, transient, timer, music, musicOpen }

    /// Only these may show on a locked Mac: no alert text, nothing from the Shelf or calendar.
    private var safeTransient: Transient? {
        guard let t = state.transient else { return nil }
        switch t.kind {
        case .volume, .brightness, .charging, .device: return t
        case .alert: return nil
        }
    }
    private var timer: LiveActivity? {
        center.activities.first { $0.kind == .timer || $0.kind == .pomodoro }
    }
    private var content: Content {
        if safeTransient != nil { return .transient }
        if media.hasTrack { return model.expanded ? .musicOpen : .music }
        if timer != nil { return .timer }
        return .none
    }

    private var size: CGSize {
        let notch = state.notchSize
        let bar = max(notch.height, 32)
        let wing: CGFloat = 40 + Transient.alertChrome
        switch content {
        case .none: return state.hasPhysicalNotch ? notch : .zero
        case .transient: return state.size(prefs: prefs, live: .current(prefs: prefs, media: media, calendar: calendar), isDropTarget: false)
        case .timer, .music: return CGSize(width: notch.width + 2 * wing, height: bar)
        case .musicOpen: return CGSize(width: max(notch.width + 2 * wing, 360), height: bar + 78)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.visible { island }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: size) { _, s in onSize(s) }
        .onChange(of: model.visible) { _, _ in onSize(size) }
        .onAppear { onSize(size) }
    }

    private var shape: NotchShape {
        NotchShape(flare: content == .none ? 6 : 10, bottomRadius: content == .musicOpen ? prefs.cornerRadius + 6 : prefs.cornerRadius)
    }

    private var island: some View {
        ZStack(alignment: .top) {
            IslandBackgroundView(shape: shape, raised: content != .none)
            Group {
                switch content {
                case .none: EmptyView()
                case .transient:
                    if let t = safeTransient { TransientView(transient: t).padding(.horizontal, Transient.edgeInset) }
                case .timer:
                    if let timer { ActivityCompactView(activity: timer).padding(.horizontal, Transient.edgeInset) }
                case .music: musicWings
                case .musicOpen:
                    VStack(spacing: 6) {
                        musicWings
                        nowPlaying
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .islandTheme(prefs.theme)
        .fontDesign(Skin.find(prefs.skinID)?.fontDesign ?? .rounded)
        .contentShape(Rectangle())
        .onTapGesture {
            guard content == .music || content == .musicOpen else { return }
            withAnimation(.island) { model.expanded.toggle() }
        }
        .animation(.island, value: content)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(Brand.name) on the lock screen")
    }

    /// Artwork beside the camera on the left, the music's pulse on the right.
    private var musicWings: some View {
        HStack(spacing: 0) {
            TrackArtwork(size: 20, radius: 5)
            Spacer(minLength: 0)
            Visualizer(bars: 5, color: media.accent.map { Color(nsColor: $0) } ?? .primary.opacity(0.85))
                .frame(width: 22, height: 15)
        }
        .padding(.horizontal, Transient.edgeInset)
        .frame(height: max(state.notchSize.height, 32))
    }

    /// Opened: the song, and the same controls macOS puts on its own lock screen.
    private var nowPlaying: some View {
        VStack(spacing: 8) {
            VStack(spacing: 1) {
                Text(media.shownTitle).islandLabel(.semibold, size: 13).lineLimit(1)
                Text(media.shownArtist).islandLabel(.medium, size: 11).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 28) {
                button("backward.fill", label: "Previous", action: media.previous)
                button(media.isPlaying ? "pause.fill" : "play.fill", label: media.isPlaying ? "Pause" : "Play", action: media.playPause)
                button("forward.fill", label: "Next", action: media.next)
            }
        }
        .padding(.horizontal, 24)
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .frame(width: 32, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
