import SwiftUI
import UniformTypeIdentifiers

/// Everything the island ever shows, in one view. The window never resizes — only this
/// does — which is what keeps the transitions smooth.
struct NotchRootView: View {
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var shelf: ShelfStore
    /// Agents' counts change the resting island's size.
    @ObservedObject private var agents = AgentCenter.shared

    @State private var isDropTarget = false
    @State private var hoverWork: DispatchWorkItem?
    /// The skin moment playing now, if any (see SkinMoments).
    @State private var momentRun: SkinMomentRun?
    /// When the island last opened: a page change in the same breath is part of opening.
    @State private var openedAt = Date.distantPast

    var onSizeChange: (CGSize) -> Void = { _ in }
    var onOpenSettings: () -> Void = {}
    var onGesture: (GestureKind) -> Void = { _ in }

    @EnvironmentObject var voice: VoiceService
    @EnvironmentObject var center: ActivityCenter

    private var live: LiveContext {
        LiveContext.current(prefs: prefs, media: media, calendar: calendar)
    }

    private var size: CGSize {
        state.size(prefs: prefs, live: live, isDropTarget: isDropTarget)
    }

    private var resting: [Placement] { state.restingShown(prefs: prefs, live: live) }
    private var hoverItems: [Placement] { state.hoverShown(resting: resting, prefs: prefs, live: live) }
    private var controlItems: [Placement] { state.shown(prefs.design.controls, prefs: prefs, live: live) }
    private var pageItems: [Placement] {
        state.currentPage(prefs: prefs).map { state.shown($0, prefs: prefs, live: live) } ?? []
    }

    /// Canvases place their own items; the HUDs, alerts and hints get the standard inset.
    private var usesCanvas: Bool {
        if state.editing || state.showsVoice { return true }
        guard !isDropTarget, !state.fileDragNear, state.transient == nil || state.isOpenPanel else { return false }
        if state.agentCard != nil || state.pagePrompt != nil, !state.isOpenPanel { return true }
        if state.moment != nil || state.mode == .activity || state.mode == .agents { return true }
        if state.mode == .collapsed, state.agentsTakeOver(prefs: prefs, live: live) { return false }
        if state.mode == .collapsed, state.takeover(prefs: prefs) != nil { return false }
        return state.mode == .expanded || state.mode == .controls || state.mode == .peek || !resting.isEmpty
    }

    /// Plays the skin's moment for `event`, unless motion is reduced, the island is quiet or
    /// being edited, or the skin has nothing to say. A newer moment replaces an older one.
    private func playMoment(_ event: SkinEvent) {
        guard prefs.skinMoments, !prefs.reduceMotion, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              state.quiet == nil || state.summoned, !state.editing,
              let effect = Skin.find(prefs.skinID)?.effect(for: event) else { return }
        let run = SkinMomentRun(effect: effect)
        momentRun = run
        DispatchQueue.main.asyncAfter(deadline: .now() + effect.duration + 0.05) {
            if momentRun?.id == run.id { momentRun = nil }
        }
    }

    private func startEditing(page: Int?) {
        withAnimation(.island) {
            state.editPage = page
            state.editing = true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            island
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The skin's moment, free to reach past the island across the window; never takes a click.
        .overlay {
            if let run = momentRun {
                GeometryReader { g in
                    SkinMomentView(run: run, island: CGRect(x: (g.size.width - size.width) / 2, y: 0, width: size.width, height: size.height))
                }
                .id(run.id)
                .allowsHitTesting(false)
            }
        }
        .onChange(of: state.mode) { old, new in
            let opened: Set<IslandMode> = [.expanded, .controls, .activity, .agents]
            if opened.contains(new), !opened.contains(old) { openedAt = Date(); playMoment(.open) }
            else if new == .collapsed, opened.contains(old) { playMoment(.close) }
        }
        .onChange(of: state.page) { old, new in
            if state.mode == .expanded, Date().timeIntervalSince(openedAt) > 0.5 { playMoment(.page(forward: new > old)) }
        }
        .onChange(of: state.transient?.id) { _, id in
            guard id != nil, let kind = state.transient?.kind else { return }
            switch kind {
            case .alert, .charging, .device: playMoment(.alert)
            case .volume, .brightness: break   // levels change constantly; a moment each time would be noise
            }
        }
        // Quiet: the island steps aside unless something you asked for is showing.
        // Reaching for the top edge calls it back, as the menu bar comes back in full screen.
        .opacity(state.steppedAside ? 0 : 1)
        .animation(.easeInOut(duration: 0.25), value: state.quiet)
        .animation(.easeInOut(duration: 0.2), value: state.summoned)
    }

    private var currentShape: NotchShape {
        NotchShape(flare: state.mode == .collapsed && state.transient == nil && !state.editing ? 6 : 10,
                   bottomRadius: state.mode == .expanded || state.editing ? prefs.cornerRadius + 6 : prefs.cornerRadius)
    }

    private var island: some View {
        ZStack(alignment: .top) {
            IslandBackgroundView(shape: currentShape, raised: state.mode == .expanded || state.editing || state.transient != nil)

            // The shape's flared corners make its body narrower than its bounding
            // frame, so content is clipped to the same shape as the background —
            // otherwise anything positioned near an edge floats outside the visible
            // black area instead of being contained by it.
            content
                .padding(.horizontal, usesCanvas ? 0 : Transient.edgeInset)
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(currentShape)
                .clearLegibility(prefs.background == .clear)

            // Open island: volume, brightness and alerts appear in the camera row along
            // its top edge, so changing a level never closes what you were looking at.
            if let transient = state.transient, state.isOpenPanel {
                TransientView(transient: transient, singleLine: true)
                    .padding(.horizontal, 20)
                    .frame(width: size.width, height: max(state.notchSize.height, 32))
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .islandTheme(prefs.theme)
        .environment(\.islandAccent, Skin.find(prefs.skinID)?.accent ?? .blue)
        // A skin's lettering for everything on the island; SF Rounded without one.
        .fontDesign(Skin.find(prefs.skinID)?.fontDesign ?? .rounded)
        .fontWidth(Skin.find(prefs.skinID)?.fontWidth ?? .standard)
        // Widgets read the skin's palette when they draw; a new skin redraws them all.
        .id(prefs.skinID)
        .contentShape(Rectangle())
        .onHover { inside in
            state.log("hover \(inside) mode=\(state.mode)")
            guard prefs.expandOnHover, !state.editing else { return }
            hoverWork?.cancel()
            if inside {
                // Not while the strip rule says a hover-opened Glance no longer counts the pointer as inside.
                if state.pointerInside() || state.mode != .peek { state.cancelCollapse() }
                // Back inside before the grace period ran out: nothing to do.
                guard state.mode == .collapsed else { return }
                // A short rest before acting, so sweeping past the menu bar doesn't make
                // the island twitch. What resting does is up to Settings › Gestures.
                let work = DispatchWorkItem {
                    if state.mode == .collapsed { onGesture(.hover) }
                }
                hoverWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + prefs.hoverDelay, execute: work)
            } else {
                // Leaving gets a moment's grace, like the Dynamic Island: skimming the
                // edge doesn't snap it shut. Pages you work with — the Shelf, Controls —
                // stay longer (Settings › Shelf), and nothing folds mid-drag.
                state.scheduleCollapse(after: state.lingers(prefs: prefs) ? prefs.lingerTime : prefs.hoverGrace, prefs: prefs)
            }
        }
        .gesture(tapGestures, including: state.editing ? .subviews : .all)
        .gesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in onGesture(.longPress) },
            including: state.editing ? .subviews : .all
        )
        .gesture(
            DragGesture(minimumDistance: 8)
                .onEnded { value in
                    let dy = value.translation.height
                    let dx = value.translation.width
                    // A click-drag is the mouse's swipe: pull down, push up, fling sideways.
                    let needed = 110 - 90 * prefs.swipeSensitivity
                    if abs(dy) > abs(dx), abs(dy) > needed * 0.5 {
                        // Pulling down from the island's right end: Controls, as on iPhone.
                        let onRight = CanvasGeometry.pullsControls(atX: value.startLocation.x, islandWidth: size.width)
                        onGesture(dy > 0 ? (onRight ? .swipeDownRight : .swipeDown) : .swipeUp)
                    } else if abs(dx) > needed {
                        state.swipeEdge = dx < 0 ? .trailing : .leading
                        onGesture(dx < 0 ? .swipeLeft : .swipeRight)
                        state.swipeEdge = nil
                    }
                },
            including: state.editing ? .subviews : .all
        )
        .contextMenu {
            if !state.editing {
                Button("Controls") { onGesture(.swipeDownRight) }
                Menu("Timer") {
                    ForEach([1, 5, 10, 15, 25], id: \.self) { m in
                        Button("\(m) minute\(m == 1 ? "" : "s")") { center.startTimer(minutes: Double(m)) }
                    }
                    Divider()
                    Button("Pomodoro") { center.startPomodoro() }
                    if center.hasTimer { Button("Stop Timer") { center.cancelTimer() } }
                    if center.hasPomodoro { Button("End Pomodoro") { center.stopPomodoro() } }
                }
                Button("Edit Island…") { startEditing(page: nil) }
                if state.mode == .expanded {
                    Button("Arrange This Page…") { startEditing(page: state.page) }
                }
                Divider()
                Button("Settings…", action: onOpenSettings)
            }
        }
        .onDrop(of: [UTType.fileURL, UTType.image, UTType.pdf, UTType.movie], isTargeted: dropTargetBinding) { providers in
            handleDrop(providers)
        }
        .onChange(of: size) { _, new in onSizeChange(new) }
        .onAppear { onSizeChange(size) }
        .animation(state.mode == .peek || state.previousMode == .peek ? .hover : .island, value: state.mode)
        .animation(.island, value: state.transient)
        .animation(.island, value: isDropTarget)
        .animation(.island, value: state.fileDragNear)
        .animation(.islandFast, value: media.shownTitle)
        .animation(.island, value: state.editing)
        .animation(.island, value: state.showsVoice)
        .animation(.styled(state.moment?.style(prefs) ?? .swell, speed: prefs.momentSpeed), value: state.moment)
        .animation(.island, value: voice.phase)
        .animation(.island, value: live)
        .animation(.island, value: center.top?.id)
        .animation(.island, value: prefs.design)
        .animation(.island, value: prefs.background)
        .animation(.island, value: prefs.theme)
    }

    /// Single click, or — only when double-click is mapped to something — double-click
    /// first, so a single click doesn't have to wait for nothing.
    private var tapGestures: AnyGesture<Void> {
        if prefs.action(for: .doubleClick) != .none {
            return AnyGesture(
                TapGesture(count: 2).onEnded { onGesture(.doubleClick) }
                    .exclusively(before: TapGesture().onEnded { onGesture(.click) })
                    .map { _ in () }
            )
        }
        return AnyGesture(TapGesture().onEnded { onGesture(.click) })
    }

    private var dropTargetBinding: Binding<Bool> {
        Binding(get: { isDropTarget }, set: { value in
            guard !state.editing, prefs.dropAnywhere || prefs.design.pageIndex(containing: .tile(.shelf)) != nil else { return }
            withAnimation(.island) { isDropTarget = value }
        })
    }

    @ViewBuilder
    private var content: some View {
        if state.editing {
            EditIslandView(onOpenSettings: onOpenSettings)
                .transition(.islandMorph)
        } else if state.showsVoice {
            VoiceView()
                .transition(.islandMorph)
        } else if isDropTarget || state.fileDragNear {
            DropZoneView(targeted: isDropTarget)
                .transition(.islandMorph)
        } else if let transient = state.transient, !state.isOpenPanel {
            TransientView(transient: transient)
                .transition(.islandMorph)
        } else if let prompt = state.pagePrompt, !state.isOpenPanel {
            PagePromptView(prompt: prompt)
                .id(prompt.id)
                .transition(.islandMorph)
        } else if let card = state.agentCard, !state.isOpenPanel {
            AgentCardView(card: card) { state.dismissAgentCard(card.id) }
                .id(card.id)
                .transition(.islandMorph)
        } else if let moment = state.moment {
            let items = state.shown(moment.canvas(prefs.design), prefs: prefs, live: live)
            CanvasView(placements: items, entering: Set(items.map(\.id)),
                       style: moment.style(prefs), speed: prefs.momentSpeed)
                .id(moment)
                .transition(.styled(moment.style(prefs)))
        } else {
            switch state.mode {
            case .collapsed where state.agentsTakeOver(prefs: prefs, live: live):
                AgentCompactView()
                    .transition(.islandMorph)
            case .agents:
                AgentsPanelView().transition(.islandMorph)
            case .collapsed where state.takeover(prefs: prefs) != nil:
                ActivityCompactView(activity: state.takeover(prefs: prefs)!)
                    .transition(.islandMorph)
            case .activity:
                if let a = center.top {
                    ActivityDetailView(activity: a).transition(.islandMorph)
                } else {
                    Color.clear.onAppear { withAnimation(.island) { state.mode = .collapsed } }
                }
            case .collapsed, .peek:
                // One canvas for both, so the resting items hold still while the
                // Hover items come and go around them.
                if state.mode == .peek, let music = state.musicGlance(prefs: prefs, live: live) {
                    // Music is playing: the music Glance takes the whole island.
                    CanvasView(placements: music, entering: Set(music.map(\.id)))
                        .transition(.hover)
                } else if state.mode == .peek || !resting.isEmpty {
                    CanvasView(placements: state.mode == .peek ? resting + hoverItems : resting,
                               entering: Set(prefs.design.hover.placements.map(\.id)))
                        .transition(.islandMorph)
                } else if !state.hasPhysicalNotch {
                    VirtualClock()
                } else {
                    Color.clear
                }
            case .controls:
                // Unfolds from the right, where it was pulled from — like Control Center.
                CanvasView(placements: controlItems)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.6, anchor: .topTrailing).combined(with: .opacity),
                        removal: .scale(scale: 0.6, anchor: .topTrailing).combined(with: .opacity)))
            case .expanded:
                ExpandedView(placements: pageItems, onOpenSettings: onOpenSettings,
                             onEdit: { startEditing(page: state.page) })
                    .transition(.islandMorph)
            }
        }
    }

    /// Anything dropped anywhere on the island goes onto the Shelf.
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        // Shelf items dragged out and let go back over the island: they're already here.
        if ShelfDragging.active { ShelfDragging.droppedOnIsland = true; return true }
        let collector = URLCollector()
        let group = DispatchGroup()
        let owned = URLCollector()
        for provider in providers {
            group.enter()
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                // A real file (Finder, the desktop): the shelf just remembers where it is.
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { collector.append(url) }
                    group.leave()
                }
            } else if let type = [UTType.png, .jpeg, .heic, .tiff, .pdf, .movie, .image]
                        .first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
                // A promise or bare data — a screenshot's floating thumbnail, a Photos or
                // browser image. It has no file of its own, so the shelf keeps one: it's
                // written into Perch's Shelf folder and deleted when removed from the shelf.
                _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { temp, _ in
                    defer { group.leave() }
                    guard let temp else { return }
                    let name = provider.suggestedName.map { $0 + "." + (temp.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "png") : temp.pathExtension) }
                        ?? temp.lastPathComponent
                    let dest = ShelfStore.newSlot().appendingPathComponent(name)
                    if (try? FileManager.default.copyItem(at: temp, to: dest)) != nil { owned.append(dest) }
                }
            } else {
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let urls = collector.drain()
            let kept = owned.drain()
            guard !urls.isEmpty || !kept.isEmpty else { return }
            shelf.add(urls)
            shelf.add(kept, owned: true)
            if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            withAnimation(.island) { state.fileDragNear = false }
            if prefs.openShelfAfterDrop, let shelfPage = prefs.shownPageIndex(containing: .tile(.shelf)) {
                withAnimation(.island) {
                    state.page = shelfPage
                    state.mode = .expanded
                }
                // You're likely still near it; it folds once the pointer has gone.
                state.scheduleCollapse(after: max(prefs.lingerTime, 1.5), prefs: prefs)
            } else {
                let n = urls.count
                state.present(Transient(kind: .alert(
                    symbol: "tray.and.arrow.down.fill",
                    title: "Shelf",
                    detail: n == 1 ? urls[0].lastPathComponent : "\(n) items added",
                    tint: .blue
                ), duration: 2))
            }
        }
        return true
    }
}

/// Drop callbacks land on arbitrary threads, so gather the URLs behind a lock.
private final class URLCollector: @unchecked Sendable {
    private var urls: [URL] = []
    private let lock = NSLock()

    func append(_ url: URL) {
        lock.lock(); urls.append(url); lock.unlock()
    }

    func drain() -> [URL] {
        lock.lock(); defer { urls = []; lock.unlock() }
        return urls
    }
}

// MARK: - Glance

/// What hovering the island reveals: the one thing that matters most right now —
/// what's playing (with controls), the next event, or the date, battery and time.
struct GlanceStrip: View {
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var power: PowerModel
    @EnvironmentObject var time: TimeService

    var body: some View {
        Group {
            if media.hasTrack {
                HStack(spacing: 10) {
                    TrackArtwork(size: 28, radius: 7)
                        .onTapGesture { media.openPlayer() }
                    .accessibilityElement()
                    .accessibilityLabel("Open \(media.now.app.isEmpty ? "the player" : media.now.app)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { media.openPlayer() }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(media.shownTitle).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(media.shownArtist.isEmpty ? media.now.app : media.shownArtist)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                    }
                    .opensPlayer(media)
                    Spacer(minLength: 6)
                    HStack(spacing: 14) {
                        Button(action: media.previous) { Image(systemName: "backward.fill") }.accessibilityLabel("Previous track")
                        Button(action: media.playPause) {
                            Image(systemName: media.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 15, weight: .bold))
                                .contentTransition(.symbolEffectIfAvailable)
                        }
                        .accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                        Button(action: media.next) { Image(systemName: "forward.fill") }.accessibilityLabel("Next track")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .buttonStyle(ScaleButtonStyle())
                }
            } else if let next = calendar.events.first {
                HStack(spacing: 8) {
                    Capsule().fill(Color(hex: next.colorHex)).frame(width: 4, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(next.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(next.start, style: .relative).font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.55))
                    }
                    Spacer()
                    Text(next.start, style: .time).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack(spacing: 10) {
                        CalendarIcon(date: time.now, timeZone: time.timeZone, size: 26)
                        Text(time.now, format: Date.FormatStyle(timeZone: time.timeZone).weekday(.wide).day().month(.wide))
                            .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Spacer()
                        HStack(spacing: 4) {
                            Text(power.hasBattery ? "\(power.percentage)%" : "AC").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            BatteryGlyph(level: Double(power.percentage) / 100, charging: power.isCharging, width: 22)
                        }
                        Text(time.now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: time.timeZone))
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    }
                }
            }
        }
        .foregroundStyle(.primary)
    }
}

// MARK: - Resting fallbacks

/// A notch-less screen with nothing live: show the time so the pill isn't a blank bar.
private struct VirtualClock: View {
    @EnvironmentObject var time: TimeService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Text(time.now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: time.timeZone))
                .islandLabel(.semibold, size: 12)
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.75))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Shared pieces

struct ArtworkView: View {
    let image: NSImage?
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.primary.opacity(0.18), Color.primary.opacity(0.06)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.65))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.primary.opacity(0.18), lineWidth: 0.75)
        )
    }
}

struct Visualizer: View {
    var bars: Int = 14
    var color: Color = .white
    @ObservedObject private var audio = AudioLevels.shared
    private var levels: [Double] { audio.bands }

    /// The spectrum folded into `bars` columns, with the low end (where the beat lives)
    /// given more room, and a floor so silence still reads as a quiet line of dots.
    private var values: [Double] {
        guard !levels.isEmpty else { return Array(repeating: 0.08, count: bars) }
        return (0..<bars).map { i in
            let t0 = pow(Double(i) / Double(bars), 1.35), t1 = pow(Double(i + 1) / Double(bars), 1.35)
            let a = min(Int(t0 * Double(levels.count)), levels.count - 1)
            let z = max(min(Int(t1 * Double(levels.count)), levels.count), a + 1)
            let v = levels[a..<z].max() ?? 0
            return max(0.08, min(1, v))
        }
    }

    var body: some View {
        // One Canvas draws every bar in a single pass: a few hundred times cheaper than
        // a stack of animated, shadowed capsules being re-laid-out 40 times a second.
        let values = self.values
        Canvas { context, size in
            let spacing = max(1.5, size.width / CGFloat(bars) * 0.42)
            let width = max(1.5, (size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars))
            var path = Path()
            for (i, v) in values.enumerated() {
                let h = max(width, size.height * CGFloat(v))
                let rect = CGRect(x: CGFloat(i) * (width + spacing), y: (size.height - h) / 2, width: width, height: h)
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: width / 2, height: width / 2))
            }
            // Brighter through the centre line, like a meter's glow.
            context.fill(path, with: .linearGradient(
                Gradient(colors: [color.opacity(0.6), color, color.opacity(0.6)]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
        }
        // The audio tap only runs while some visualizer is on screen.
        .onAppear { audio.attach() }
        .onDisappear { audio.detach() }
    }
}
