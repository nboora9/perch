import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// What's live right now, which decides which items have something to show.
struct LiveContext: Equatable {
    var showMusic = false
    var hasEvent = false
    var hasSuggestion = false
    var hasActivity = false
    var hasAgents = false

    static func current(prefs: Preferences, media: MediaController, calendar: CalendarService) -> LiveContext {
        LiveContext(showMusic: media.hasTrack && (media.isPlaying || media.pauseLinger || prefs.keepMusicWhenPaused),
                    hasEvent: calendar.accessGranted && !calendar.events.isEmpty,
                    hasSuggestion: prefs.learnFromUsage && UsageStore.shared.suggestion != nil,
                    hasActivity: ActivityCenter.shared.top != nil,
                    hasAgents: prefs.isOn(.agents) && AgentCenter.shared.isActive)
    }

    func isVisible(_ item: Item, customs: [CustomWidget]) -> Bool {
        guard case .part(let part) = item else { return true }
        switch PartPlugin.info(for: part, customs: customs).requires {
        case .always: return true
        case .track: return showMusic
        case .event: return hasEvent
        case .brightness: return BrightnessService.isAvailable
        case .keyboard: return KeyboardBacklight.isAvailable
        case .suggestion: return hasSuggestion
        case .activity: return hasActivity
        case .agents: return hasAgents
        }
    }
}

/// Draws any item at its placed size. Parts and tiles both scale from their natural size.
struct ItemView: View {
    let item: Item
    var scale: CGFloat = 1
    var interactive = true
    /// A widget's own size, when it has been resized freely.
    var size: CGSize? = nil
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        let base = item.baseSize(customs: prefs.customWidgets)
        if case .tile(let tile) = item, let size {
            // Laid out at its real size — not scaled — so it rearranges itself to fit.
            TileView(tile: tile, size: size).allowsHitTesting(interactive)
        } else {
            scaled(base)
        }
    }

    private func scaled(_ base: CGSize) -> some View {
        Group {
            switch item {
            case .part(let part): PartView(part: part, interactive: interactive)
            case .tile(let tile): TileView(tile: tile).allowsHitTesting(interactive)
            }
        }
        .frame(width: base.width, height: base.height)
        .scaleEffect(scale)
        .frame(width: base.width * scale, height: base.height * scale)
    }
}

extension Placement {
    /// The size to lay a resized widget out at, if it has one.
    var freeSize: CGSize? { (w != nil && h != nil) ? CGSize(width: w!, height: h!) : nil }
}

/// The island in normal use: every visible item exactly where it was placed.
struct CanvasView: View {
    let placements: [Placement]
    /// Items that arrive with the hover animation rather than the usual pop.
    var entering: Set<UUID> = []
    /// How the `entering` items arrive; the Glance's style unless a moment says otherwise.
    var style: HoverStyle = Preferences.shared.hoverStyle
    var speed: Double = Preferences.shared.hoverSpeed

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(placements) { p in
                    ItemView(item: p.item, scale: p.scale, size: p.freeSize)
                        .position(x: geo.size.width / 2 + p.x, y: p.y)
                        .transition(transition(for: p))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }
}

extension CanvasView {
    /// Entering items take the chosen style; cascade staggers them left to right.
    fileprivate func transition(for p: Placement) -> AnyTransition {
        guard entering.contains(p.id) else { return .scale(scale: 0.6).combined(with: .opacity) }
        guard style == .cascade else { return .styled(style) }
        let order = placements.filter { entering.contains($0.id) }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        let index = Double(order.firstIndex { $0.id == p.id } ?? 0)
        let k = min(max(speed, 0.3), 3)
        return .asymmetric(
            insertion: AnyTransition.styled(.cascade).animation(Animation.styled(.cascade, speed: speed).delay(index * 0.09 * k)),
            removal: AnyTransition.styled(.cascade).animation(Animation.styled(.cascade, speed: speed).delay((Double(order.count) - 1 - index) * 0.05 * k))
        )
    }
}

// MARK: - Editing on the island

/// Edit mode, on the notch itself. Drag anything anywhere; drag the corner dot to resize;
/// ⊖ removes. The dashed outline is the shape the island will take. Nothing can sit on
/// the camera — drop something there and it slides off to the nearest side.
struct EditIslandView: View {
    var onOpenSettings: () -> Void = {}

    @EnvironmentObject var state: IslandState
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var bus: ActionBus

    @State private var selected: UUID?
    /// The page chip being dragged to a new place in the strip.
    @State private var draggingPage: UUID?
    /// In-flight positions while a finger is down, committed on release.
    @State private var live: [UUID: Placement] = [:]
    @State private var guides = Magnet.Guides.none
    @State private var dropHover = false
    /// The item under the pointer while it's being dragged or resized.
    @State private var lifted: UUID?
    /// Where the lifted item will land if let go now (when its spot is taken).
    @State private var ghost: Placement?
    @State private var glanceStartWidth: Double?
    /// One palette category, or nil for all of them.
    @State private var paletteFilter: String?

    private var size: CGSize { state.editSize }
    private var canvasHeight: CGFloat { size.height - IslandState.editToolbarHeight }
    private var customs: [CustomWidget] { prefs.customWidgets }
    private var bar: CGFloat { CanvasGeometry.bar(state.notchSize) }

    private var canvas: IslandCanvas {
        get {
            if state.editPage == IslandState.controlsPage { return prefs.design.controls }
            if state.editPage == IslandState.hoverPage { return prefs.design.hover }
            if state.editPage == IslandState.unlockPage { return prefs.design.unlock }
            if state.editPage == IslandState.lockPage { return prefs.design.lock }
            if state.editPage == IslandState.hoverMusicPage { return prefs.design.hoverMusic }
            if let i = state.editPage, prefs.design.pages.indices.contains(i) { return prefs.design.pages[i] }
            return prefs.design.resting
        }
        nonmutating set {
            if state.editPage == IslandState.controlsPage {
                prefs.design.controls = newValue
            } else if state.editPage == IslandState.hoverPage {
                prefs.design.hover = newValue
            } else if state.editPage == IslandState.unlockPage {
                prefs.design.unlock = newValue
            } else if state.editPage == IslandState.lockPage {
                prefs.design.lock = newValue
            } else if state.editPage == IslandState.hoverMusicPage {
                prefs.design.hoverMusic = newValue
            } else if let i = state.editPage, prefs.design.pages.indices.contains(i) {
                prefs.design.pages[i] = newValue
            } else {
                prefs.design.resting = newValue
            }
        }
    }

    private var editingHover: Bool { state.editPage == IslandState.hoverPage }

    private var editingOpenPage: Bool {
        if let p = state.editPage { return p >= 0 }
        return false
    }

    private var current: [Placement] { canvas.placements.map { live[$0.id] ?? $0 } }

    var body: some View {
        VStack(spacing: 0) {
            canvasArea
                .frame(width: size.width, height: canvasHeight)
            toolbar
                .frame(height: IslandState.editToolbarHeight)
        }
        .foregroundStyle(.primary)
        .onChange(of: state.editPage) { selected = nil; live = [:] }
    }

    // MARK: canvas

    private var canvasArea: some View {
        let outline = CanvasGeometry.size(of: editingHover ? prefs.design.resting.placements + current : current,
                                          notch: state.notchSize, physical: true,
                                          customs: customs, open: editingOpenPage)
        return ZStack(alignment: .topLeading) {
            // Tap empty space to deselect; drop palette items or Finder files here.
            Color.primary.opacity(dropHover ? 0.04 : 0.001)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.islandFast) { selected = nil } }

            // The island this arrangement produces.
            NotchShape(flare: 6, bottomRadius: prefs.cornerRadius)
                .stroke(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .frame(width: outline.width, height: min(outline.height, canvasHeight))
                .position(x: size.width / 2, y: min(outline.height, canvasHeight) / 2)
                .allowsHitTesting(false)
                .animation(lifted == nil ? .island : nil, value: outline)

            // The menu bar line, where the resting island usually sits.
            Path { p in p.move(to: CGPoint(x: 0, y: bar)); p.addLine(to: CGPoint(x: size.width, y: bar)) }
                .stroke(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                .allowsHitTesting(false)

            // The camera.
            NotchShape(flare: 0, bottomRadius: 8)
                .fill(Color(white: 0.09))
                .overlay(Circle().fill(Color(white: 0.2)).frame(width: 6, height: 6))
                .overlay(NotchShape(flare: 0, bottomRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 0.6))
                .frame(width: state.notchSize.width, height: state.notchSize.height)
                .position(x: size.width / 2, y: state.notchSize.height / 2)
                .allowsHitTesting(false)

            // Smart guides: where the moved widget lines up with something.
            ForEach(guides.x, id: \.self) { x in
                Rectangle().fill(Color.yellow.opacity(0.75)).frame(width: 1, height: canvasHeight)
                    .position(x: size.width / 2 + x, y: canvasHeight / 2)
                    .allowsHitTesting(false)
            }
            ForEach(guides.y, id: \.self) { y in
                Rectangle().fill(Color.yellow.opacity(0.75)).frame(width: size.width, height: 1)
                    .position(x: size.width / 2, y: y)
                    .allowsHitTesting(false)
            }

            if let ghost {
                let f = ghost.size(customs: customs)
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.9), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor.opacity(0.12)))
                    .frame(width: f.width + 6, height: f.height + 6)
                    .position(x: size.width / 2 + ghost.x, y: ghost.y)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // Arranging the Glance: the resting items show faintly, since they stay
            // where they are while the Hover items appear around them.
            if editingHover {
                ForEach(prefs.design.resting.placements) { p in
                    ItemView(item: p.item, scale: p.scale, interactive: false)
                        .opacity(0.3)
                        .position(x: size.width / 2 + p.x, y: p.y)
                        .allowsHitTesting(false)
                }
                hoverOptions
                    .position(x: size.width - 150, y: canvasHeight - 22)
            }

            if editingOpenPage, !arrangeOptions.isEmpty {
                arrangeBar
                    .position(x: size.width / 2, y: canvasHeight - 20)
                    .zIndex(3)
            }

            if let moment = Moment(editPage: state.editPage) {
                momentOptions(moment)
                    .position(x: size.width - 170, y: canvasHeight - 22)
            }

            ForEach(current) { p in editable(p) }

            // The selected item's handles live in their own layer, not on the item: a
            // widget re-laying itself out as it crosses a size (small → medium) rebuilds
            // its view, and a handle attached to it would lose the drag mid-resize.
            if let id = selected, let p = current.first(where: { $0.id == id }) {
                let f = p.frame(customs: customs)
                resizeHandle(p)
                    .position(x: size.width / 2 + f.maxX + 1, y: f.maxY + 1)
                    .zIndex(2)
                if p.item == .part(.glance) {
                    widthHandle(p)
                        .position(x: size.width / 2 + f.maxX + 3, y: f.midY)
                        .zIndex(2)
                }
            }

            if current.isEmpty {
                Text("Drag anything from below onto the island — anywhere you like")
                    .islandLabel(.medium, size: 12)
                    .foregroundStyle(.primary.opacity(0.45))
                    .position(x: size.width / 2, y: canvasHeight / 2 + 20)
                    .allowsHitTesting(false)
            }
        }
        .coordinateSpace(name: "edit")
        .onDrop(of: [.plainText, .utf8PlainText, .fileURL], isTargeted: $dropHover) { providers, location in
            dropped(providers, at: location)
        }
    }

    private func editable(_ p: Placement) -> some View {
        let isSelected = selected == p.id
        return ItemView(item: p.item, scale: p.scale, interactive: false, size: p.freeSize)
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(isSelected ? 0.10 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.primary.opacity(0.22),
                            style: StrokeStyle(lineWidth: isSelected ? 1.5 : 0.8, dash: isSelected ? [] : [3, 3]))
            )
            .overlay(alignment: .topLeading) {
                if isSelected {
                    Button { remove(p.id) } label: {
                        Image(systemName: "minus.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.primary, Color(white: 0.35))
                            .font(.system(size: 16))
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .offset(x: -14, y: -14)
                    .help("Remove")
                    .transition(.scale.combined(with: .opacity))
                }
            }

            .scaleEffect(lifted == p.id ? 1.06 : 1)
            .shadow(color: .black.opacity(lifted == p.id ? 0.45 : 0), radius: lifted == p.id ? 10 : 0, y: lifted == p.id ? 6 : 0)
            .animation(.islandFast, value: lifted == p.id)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.islandFast) { selected = p.id } }
            .gesture(moveGesture(p))
            .contextMenu {
                if p.isTile {
                    // Home Screen–style sizes, all on the same 12 pt rhythm so mixed
                    // widgets line up: Small is a square, Medium two Smalls wide, Tall
                    // and Large two Smalls high.
                    Button("Small · square") { resizeTile(p.id, to: CGSize(width: 132, height: 132)) }
                    Button("Medium · wide") { resizeTile(p.id, to: CGSize(width: 276, height: 132)) }
                    Button("Wide") { resizeTile(p.id, to: CGSize(width: 420, height: 132)) }
                    Button("Tall") { resizeTile(p.id, to: CGSize(width: 132, height: 220)) }
                    Button("Large") { resizeTile(p.id, to: CGSize(width: 276, height: 220)) }
                    Button("Natural size") { commit(p.id) { $0.w = nil; $0.h = nil; $0.scale = 1 } }
                } else {
                    Button("Actual size") { commit(p.id) { $0.scale = 1 } }
                    Button("Bigger") { commit(p.id) { $0.scale = min($0.scale * 1.25, $0.item.scaleRange.upperBound) } }
                    Button("Smaller") { commit(p.id) { $0.scale = max($0.scale / 1.25, $0.item.scaleRange.lowerBound) } }
                }
                Button("Centre horizontally") { commit(p.id) { $0.x = 0 } }
                Divider()
                Button("Remove", role: .destructive) { remove(p.id) }
            }
            .position(x: size.width / 2 + p.x, y: p.y)
            .zIndex(isSelected ? 1 : 0)
            // The saved size, not the live one: a tooltip that changes mid-drag rebuilds the
            // view under the pointer and cancels the resize before it can finish.
            .help(helpText(p.id))
    }

    private func resizeHandle(_ p: Placement) -> some View {
        Circle()
            .fill(Color.primary)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
            .frame(width: 12, height: 12)
            // The dot stays small; the area that grabs it is finger-sized.
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("edit"))
                    .onChanged { g in
                        let start = canvas.placements.first { $0.id == p.id } ?? p
                        let startSize = start.size(customs: customs)
                        let left = start.x - startSize.width / 2, top = start.y - startSize.height / 2
                        var next = start
                        var found = Magnet.Guides.none
                        // Widgets stretch freely — wider, taller, square — unless ⇧ keeps
                        // their proportions. Small parts always keep theirs.
                        if start.isTile && !NSEvent.modifierFlags.contains(.shift) {
                            let (snapped, guides) = Magnet.resize(left: left, top: top,
                                                                  width: startSize.width + g.translation.width,
                                                                  height: startSize.height + g.translation.height,
                                                                  id: p.id, among: canvas.placements, customs: customs)
                            next.w = min(max(snapped.width, Item.tileWidths.lowerBound), Item.tileWidths.upperBound)
                            next.h = min(max(snapped.height, Item.tileHeights.lowerBound), Item.tileHeights.upperBound)
                            found = guides
                        } else {
                            let factor = max((startSize.width + g.translation.width) / startSize.width,
                                             (startSize.height + g.translation.height) / startSize.height)
                            if start.isTile {
                                next.w = min(max(startSize.width * factor, Item.tileWidths.lowerBound), Item.tileWidths.upperBound)
                                next.h = min(max(startSize.height * factor, Item.tileHeights.lowerBound), Item.tileHeights.upperBound)
                            } else {
                                next.scale = min(max(start.scale * factor, start.item.scaleRange.lowerBound), start.item.scaleRange.upperBound)
                            }
                        }
                        let n = next.size(customs: customs)
                        next.x = left + n.width / 2
                        next.y = top + n.height / 2
                        if found != guides && (!found.x.isEmpty || !found.y.isEmpty) { tick() }
                        track(p.id, clamped(next), guides: found)
                    }
                    .onEnded { _ in finish(p.id) }
            )
            .transition(.scale.combined(with: .opacity))
            .help(p.isTile ? "Drag to resize — any shape. Hold ⇧ to keep its proportions." : "Drag to resize")
    }

    /// The Glance stretches sideways without growing taller: a bar on its right edge.
    private func widthHandle(_ p: Placement) -> some View {
        Capsule()
            .fill(Color.primary)
            .overlay(Capsule().stroke(Color.accentColor, lineWidth: 2))
            .frame(width: 6, height: 20)
            .frame(width: 22, height: 34)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("edit"))
                    .onChanged { g in
                        if glanceStartWidth == nil { glanceStartWidth = prefs.glanceWidth; lifted = p.id }
                        // The Glance stays centred where it is, so each edge moves by the drag.
                        let w = (glanceStartWidth ?? prefs.glanceWidth) + 2 * g.translation.width / max(p.scale, 0.1)
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { prefs.glanceWidth = min(max(w.rounded(), Self.glanceRange.lowerBound), Self.glanceRange.upperBound) }
                    }
                    .onEnded { _ in glanceStartWidth = nil; lifted = nil; tick() }
            )
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .transition(.scale.combined(with: .opacity))
            .help("Drag to change the Glance's width")
    }

    static let glanceRange: ClosedRange<Double> = 140...560

    /// Style, width and a live try-out, right where the Glance is being arranged.
    private var hoverOptions: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(HoverStyle.allCases) { style in
                    Button { prefs.hoverStyle = style } label: { Label(style.title, systemImage: style.symbol) }
                }
            } label: {
                Label(prefs.hoverStyle.title, systemImage: prefs.hoverStyle.symbol)
                    .islandLabel(.semibold, size: 10)
            }
            .menuStyle(.borderlessButton)
            .controlSize(.small)
            .fixedSize()
            .help("How the Glance animates in and out")
            Image(systemName: "arrow.left.and.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.primary.opacity(0.6))
            Slider(value: $prefs.glanceWidth, in: Self.glanceRange)
                .controlSize(.mini)
                .frame(width: 90)
                .help("Glance width: \(Int(prefs.glanceWidth)) pt")
            Button(action: tryHover) {
                Label("Try", systemImage: "play.fill").islandLabel(.semibold, size: 10)
                    .padding(.horizontal, 8).frame(height: 20)
                    .background(Capsule().fill(Color.primary.opacity(0.14)))
            }
            .buttonStyle(.plain)
            .help("Close the editor for a moment and play the hover")
        }
        .padding(.horizontal, 10).frame(height: 28)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    /// Style, how long it shows, and a live try-out, for the Unlock / Lock moment being arranged.
    private func momentOptions(_ moment: Moment) -> some View {
        let style = Binding<HoverStyle>(
            get: { moment.style(prefs) },
            set: { if moment == .unlock { prefs.unlockStyle = $0 } else { prefs.lockStyle = $0 } })
        let duration = Binding<Double>(
            get: { moment.duration(prefs) },
            set: { if moment == .unlock { prefs.unlockDuration = $0 } else { prefs.lockDuration = $0 } })
        return HStack(spacing: 8) {
            Menu {
                ForEach(HoverStyle.allCases) { s in
                    Button { style.wrappedValue = s } label: { Label(s.title, systemImage: s.symbol) }
                }
            } label: {
                Label(style.wrappedValue.title, systemImage: style.wrappedValue.symbol)
            }
            .menuStyle(.borderlessButton)
            .controlSize(.small)
            .fixedSize()
            .help("How the \(moment.title) moment animates")
            Image(systemName: "timer").font(.system(size: 9, weight: .bold)).foregroundStyle(.primary.opacity(0.6))
            Slider(value: duration, in: 0.6...6)
                .controlSize(.mini)
                .frame(width: 80)
            Text(String(format: "%.1fs", duration.wrappedValue))
                .islandLabel(.semibold, size: 10).monospacedDigit().foregroundStyle(.primary.opacity(0.6))
                .frame(width: 30)
            Button { tryMoment(moment) } label: {
                Label("Try", systemImage: "play.fill").islandLabel(.semibold, size: 10)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(Color.primary.opacity(0.14)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(moment == .lock ? "Plays the Lock moment without locking the Mac" : "Plays the Unlock moment")
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    /// Steps out of the editor, plays the moment, then comes back to it.
    private func tryMoment(_ moment: Moment) {
        let state = self.state
        let animation = Animation.styled(moment.style(prefs), speed: prefs.momentSpeed)
        withAnimation(.island) { state.editing = false; state.mode = .collapsed }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(animation) { state.moment = moment }
            DispatchQueue.main.asyncAfter(deadline: .now() + moment.duration(prefs)) {
                withAnimation(animation) { state.moment = nil }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    withAnimation(.island) { state.editPage = moment.editPage; state.editing = true }
                }
            }
        }
    }

    /// Steps out of edit mode, plays the hover in and out, then comes back.
    private func tryHover() {
        let state = self.state
        withAnimation(.island) { state.editing = false; state.mode = .collapsed }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            withAnimation(.hover) { state.mode = .peek }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                withAnimation(.hover) { state.mode = .collapsed }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    withAnimation(.island) { state.editPage = IslandState.hoverPage; state.editing = true }
                }
            }
        }
    }

    private func moveGesture(_ p: Placement) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("edit"))
            .onChanged { g in
                let start = canvas.placements.first { $0.id == p.id } ?? p
                var next = start
                next.x = start.x + g.translation.width
                next.y = start.y + g.translation.height
                // Magnetic: edges, centres and the standard gap pull it into line.
                let (snapped, found) = Magnet.move(next, among: canvas.placements, customs: customs, bar: bar)
                if found != guides && (!found.x.isEmpty || !found.y.isEmpty) { tick() }
                track(p.id, clamped(snapped), guides: found)
            }
            .onEnded { _ in finish(p.id) }
    }

    /// Follows the pointer exactly — no spring between the finger and the item.
    private func track(_ id: UUID, _ next: Placement, guides found: Magnet.Guides) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            if lifted != id { lifted = id; selected = id }
            live[id] = next
            guides = found
            ghost = preview(next)
        }
    }

    /// The landing spot if `p`'s current spot is taken; nil when it fits where it is.
    private func preview(_ p: Placement) -> Placement? {
        let settledSpot = settle(p, maxRings: 60)
        return abs(settledSpot.x - p.x) + abs(settledSpot.y - p.y) > 1 ? settledSpot : nil
    }

    private func tick() {
        guard prefs.hapticFeedback else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Slides an item to the nearest free spot: off the camera and clear of everything else.
    private func settle(_ p: Placement, in c: IslandCanvas? = nil, maxRings: Int = 240) -> Placement {
        var others = (c ?? canvas).placements.filter { $0.id != p.id }
        // Hover items appear alongside the resting ones, so they must keep clear of them too.
        if c == nil, editingHover { others += prefs.design.resting.placements }
        let bounds = CGRect(x: -size.width / 2 + 4, y: 0, width: size.width - 8, height: canvasHeight - 2)
        return CanvasGeometry.settled(p, among: others, notch: state.notchSize, customs: customs,
                                      bounds: bounds, maxRings: maxRings)
    }

    /// Keeps an item inside the canvas.
    private func clamped(_ p: Placement) -> Placement {
        var q = p
        let s = p.size(customs: customs)
        let halfW = size.width / 2 - 4
        q.x = min(max(q.x, -halfW + s.width / 2), halfW - s.width / 2)
        q.y = min(max(q.y, s.height / 2 + 1), canvasHeight - s.height / 2 - 2)
        return q
    }

    private func finish(_ id: UUID) {
        guard let moved = live[id] else { lifted = nil; return }
        let settled = settle(moved)
        // No free spot nearby (a widget grew into its neighbours): everything re-packs
        // in reading order with the standard spacing, rather than leaving an overlap.
        let others = canvas.placements.filter { $0.id != id }.map { $0.frame(customs: customs) }
        let f = settled.frame(customs: customs)
        let overlaps = others.contains { $0.insetBy(dx: 1, dy: 1).intersects(f) }
        if overlaps {
            var c = canvas
            if let i = c.placements.firstIndex(where: { $0.id == id }) { c.placements[i] = settled }
            let tidied = fitTidy(c, grown: id)
            withAnimation(.island) {
                canvas = tidied
                live[id] = nil
                guides = .none
                ghost = nil
                lifted = nil
            }
            tick()
            return
        }
        withAnimation(.island) {
            commit(id) { $0 = settled }
            live[id] = nil
            guides = .none
            ghost = nil
            lifted = nil
        }
        if prefs.hapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func commit(_ id: UUID, _ change: (inout Placement) -> Void) {
        var c = canvas
        guard let i = c.placements.firstIndex(where: { $0.id == id }) else { return }
        change(&c.placements[i])
        c.placements[i] = settle(clamped(c.placements[i]), in: c)
        withAnimation(.island) { canvas = c }
    }

    private func helpText(_ id: UUID) -> String {
        guard let saved = canvas.placements.first(where: { $0.id == id }) else { return "" }
        let s = saved.size(customs: customs)
        return "\(name(saved.item)) · \(Int(s.width))×\(Int(s.height))"
    }

    /// Resizes a widget keeping its top-left corner, then lets it settle clear of others.
    private func resizeTile(_ id: UUID, to new: CGSize) {
        guard let p = canvas.placements.first(where: { $0.id == id }) else { return }
        let old = p.size(customs: customs)
        var q = p
        q.w = new.width; q.h = new.height
        q.x = p.x - old.width / 2 + new.width / 2
        q.y = p.y - old.height / 2 + new.height / 2
        let settled = settle(clamped(q))
        withAnimation(.island) { commit(id) { $0 = settled } }
        tick()
    }

    /// Re-packs after a widget grew into its neighbours. It keeps as many rows as there
    /// were and stays inside the island: if the new size doesn't fit, the widget grows
    /// only as far as the room allows, instead of pushing others out of view.
    private func fitTidy(_ c: IslandCanvas, grown id: UUID) -> IslandCanvas {
        let maxWidth = size.width - 40
        func rows(_ t: IslandCanvas) -> Int { Set(t.placements.map { Int($0.frame(customs: customs).minY.rounded()) }).count }
        func bottom(_ t: IslandCanvas) -> CGFloat { t.placements.map { $0.frame(customs: customs).maxY }.max() ?? 0 }
        let before = rows(Magnet.tidy(canvas, customs: customs, maxWidth: maxWidth, bar: bar))
        var trial = c
        guard let i = trial.placements.firstIndex(where: { $0.id == id }) else { return c }
        for _ in 0..<200 {
            let t = Magnet.tidy(trial, customs: customs, maxWidth: maxWidth, bar: bar)
            if rows(t) <= before && bottom(t) <= canvasHeight - 4 { return t }
            let s = trial.placements[i].size(customs: customs)
            guard trial.placements[i].isTile, s.width > Item.tileWidths.lowerBound || s.height > Item.tileHeights.lowerBound else { return t }
            trial.placements[i].w = max(s.width - 4, Item.tileWidths.lowerBound)
            if bottom(t) > canvasHeight - 4 { trial.placements[i].h = max(s.height - 4, Item.tileHeights.lowerBound) }
            else { trial.placements[i].h = s.height }
        }
        return Magnet.tidy(trial, customs: customs, maxWidth: maxWidth, bar: bar)
    }

    /// Lines every widget up in neat, centred rows with even gaps.
    private func tidy() {
        let tidied = Magnet.tidy(canvas, customs: customs, maxWidth: size.width - 40, bar: bar)
        withAnimation(.island) { canvas = tidied }
        tick()
    }

    private func remove(_ id: UUID) {
        var c = canvas
        c.placements.removeAll { $0.id == id }
        withAnimation(.island) {
            canvas = c
            selected = nil
        }
    }

    // MARK: adding

    private func add(_ item: Item, at point: CGPoint?) {
        // A full page (Vitals, Your Mac, Today) always gets a page of its own, laid out as
        // designed; other widgets can then be added to that page.
        if case .tile(let t) = item, t.fixedSize != nil { addFullPage(t); return }
        var c = canvas
        let s = item.baseSize(customs: customs)
        var p: Placement
        if let existing = c.placements.firstIndex(where: { $0.item == item }) {
            p = c.placements.remove(at: existing)
        } else {
            p = Placement(item: item, x: 0, y: 0)
        }
        if let point {
            p.x = point.x - size.width / 2
            p.y = point.y
            p = Magnet.move(p, among: c.placements, customs: customs, bar: bar).0
        } else if p.isTile, let anchor = c.placements.filter(\.isTile).max(by: {
            let a = $0.frame(customs: customs), b = $1.frame(customs: customs)
            return (a.minY, a.maxX) < (b.minY, b.maxX)
        }) {
            // A widget joins the last row, one standard gap to the right and top-aligned —
            // or starts a new row under it when there's no room.
            let last = anchor.frame(customs: customs)
            if last.maxX + Magnet.gap + s.width <= size.width / 2 - 16 {
                p.x = last.maxX + Magnet.gap + s.width / 2
                p.y = last.minY + s.height / 2
            } else {
                let rowLeft = c.placements.filter(\.isTile).map { $0.frame(customs: customs) }
                    .filter { abs($0.minY - last.minY) < 1 }.map(\.minX).min() ?? last.minX
                p.x = rowLeft + s.width / 2
                p.y = last.maxY + Magnet.gap + s.height / 2
            }
        } else {
            // No drop point: the first free spot right of the camera on the bar, or under it.
            let cam = CanvasGeometry.camera(state.notchSize, physical: true)!
            let rightEdge = c.placements.map { $0.frame(customs: customs) }
                .filter { $0.midY < bar + 2 && $0.minX > 0 }.map(\.maxX).max() ?? cam.maxX
            if s.height <= bar && rightEdge + s.width + CanvasGeometry.itemSpacing < size.width / 2 - 8 {
                p.x = rightEdge + CanvasGeometry.itemSpacing + s.width / 2
                p.y = bar / 2
            } else {
                let bottom = c.placements.map { $0.frame(customs: customs).maxY }.max() ?? bar
                p.x = 0
                p.y = max(bottom, bar) + 6 + s.height / 2
            }
        }
        let settled = settle(clamped(p), in: c)
        c.placements.append(settled)
        // Joining a full page: everything takes the arrangement that suits it best at once;
        // the Arrange bar offers the others.
        if editingOpenPage, c.placements.contains(where: { if case .tile(let t) = $0.item { return t.fixedSize != nil }; return false }),
           let best = PageArrangement.options(for: c, customs: customs, bar: bar, maxWidth: size.width - 40,
                                              maxBottom: canvasHeight - 44).first {
            c = best.1
        }
        withAnimation(.island) {
            canvas = c
            selected = settled.id
        }
        if prefs.hapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    private func dropped(_ providers: [NSItemProvider], at location: CGPoint) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    let widget = CustomWidget(name: url.deletingPathExtension().lastPathComponent, kind: .launcher,
                                              symbol: "arrow.up.forward.app", size: .small, text: url.path)
                    prefs.customWidgets.append(widget)
                    add(.part(.custom(widget.id)), at: location)
                }
            }
            return true
        }
        _ = provider.loadObject(ofClass: NSString.self) { string, _ in
            guard let token = string as? String, let item = Item(token: token) else { return }
            DispatchQueue.main.async { add(item, at: location) }
        }
        return true
    }

    // MARK: pages

    private func isFullPage(_ item: Item) -> Bool {
        if case .tile(let t) = item { return t.fixedSize != nil }
        return false
    }

    /// A full page goes to its own page: the one it's already on, or a new one after this one
    /// (or into this page, if it's empty).
    private func addFullPage(_ t: Tile) {
        if let i = prefs.design.pages.firstIndex(where: { $0.contains(.tile(t)) }) {
            withAnimation(.island) { prefs.design.pages[i].hidden = nil; state.editPage = i }
            tick()
            return
        }
        var page = CanvasGeometry.fullPage(t)
        withAnimation(.island) {
            if let i = state.editPage, i >= 0, prefs.design.pages.indices.contains(i), prefs.design.pages[i].placements.isEmpty {
                page.id = prefs.design.pages[i].id
                prefs.design.pages[i] = page
            } else {
                // After the page being edited, never past an empty page at the end.
                let end = prefs.design.newPageIndex
                let at: Int = { if let i = state.editPage, i >= 0 { return min(i + 1, end) }; return end }()
                prefs.design.pages.insert(page, at: at)
                state.editPage = at
            }
        }
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    private func toggleHidden(_ i: Int) {
        guard prefs.design.pages.indices.contains(i) else { return }
        withAnimation(.island) { prefs.design.pages[i].hidden = prefs.design.pages[i].hidden == true ? nil : true }
        tick()
    }

    /// The feature a page belongs to, if it holds one's full page.
    private func pageFeature(_ page: IslandCanvas) -> Feature? {
        page.placements.lazy.compactMap { Feature.owning($0.item) }.first
    }

    /// What a page is called in the strip: its full page's name, else what's on it.
    private func pageTitle(_ page: IslandCanvas, index: Int) -> String {
        if let f = pageFeature(page) { return f.title }
        let tiles = page.placements.compactMap { p -> Tile? in if case .tile(let t) = p.item { return t }; return nil }
        if let first = tiles.first {
            let n = Self.tileName(first, customs: customs)
            return tiles.count > 1 ? "\(n) +\(tiles.count - 1)" : n
        }
        return page.placements.isEmpty ? "Empty" : "Page \(index + 1)"
    }

    private func pageSymbol(_ page: IslandCanvas) -> String {
        if let f = pageFeature(page) { return f.symbol }
        for p in page.placements { if case .tile(let t) = p.item { return Self.tileSymbol(t, customs: customs) } }
        return "square.grid.2x2"
    }

    /// Moves a page to where another one is, keeping the page being edited selected.
    private func movePage(_ id: UUID, to target: UUID) {
        var pages = prefs.design.pages
        guard id != target, let from = pages.firstIndex(where: { $0.id == id }),
              let to = pages.firstIndex(where: { $0.id == target }) else { return }
        let editing = state.editPage.flatMap { $0 >= 0 && pages.indices.contains($0) ? pages[$0].id : nil }
        let page = pages.remove(at: from)
        pages.insert(page, at: to)
        // An empty page stays last.
        pages = IslandDesign.emptyLast(pages)
        withAnimation(.islandFast) {
            prefs.design.pages = pages
            if let editing, let i = pages.firstIndex(where: { $0.id == editing }) { state.editPage = i }
        }
        tick()
    }

    private func pageChip(_ page: IslandCanvas) -> some View {
        let i = prefs.design.pages.firstIndex { $0.id == page.id } ?? 0
        let on = state.editPage == i
        let hidden = page.hidden == true
        let feature = pageFeature(page)
        let important = feature.map(prefs.isImportant) ?? false
        let off = feature.map { !prefs.isOn($0) } ?? false
        return HStack(spacing: 4) {
            Image(systemName: pageSymbol(page)).font(.system(size: 9, weight: .bold))
            Text(pageTitle(page, index: i)).islandLabel(.semibold, size: 10).lineLimit(1).fixedSize()
            if important { Image(systemName: "star.fill").font(.system(size: 7, weight: .bold)).foregroundStyle(on ? Color.orange : Color.yellow) }
            if hidden || off { Image(systemName: "eye.slash").font(.system(size: 8, weight: .bold)) }
        }
        .foregroundStyle(on ? .black : .primary.opacity(hidden || off ? 0.4 : 0.8))
        .padding(.horizontal, 9).frame(height: 24)
        .background(Capsule().fill(on ? Color.primary : Color.clear))
        .opacity(draggingPage == page.id ? 0.4 : 1)
        .contentShape(Capsule())
        .onTapGesture { withAnimation(.island) { state.editPage = i } }
        .onDrag {
            draggingPage = page.id
            return NSItemProvider(object: "page:\(page.id.uuidString)" as NSString)
        }
        .onDrop(of: [.plainText, .utf8PlainText], delegate: PageDrop(target: page.id, dragging: $draggingPage, move: movePage))
        .contextMenu {
            Button(hidden ? "Show on the Island" : "Hide from the Island") { toggleHidden(i) }
            if let feature, feature.canAlert {
                Button(important ? "Don't Interrupt Me" : "Mark Important") { prefs.setImportant(feature, !important) }
            }
            Divider()
            Button("Move Left") { if i > 0 { movePage(page.id, to: prefs.design.pages[i - 1].id) } }.disabled(i == 0)
            Button("Move Right") { if i + 1 < prefs.design.pages.count { movePage(page.id, to: prefs.design.pages[i + 1].id) } }
                .disabled(i + 1 >= prefs.design.pages.count)
            Divider()
            Button("Delete Page", role: .destructive) {
                withAnimation(.island) { prefs.design.pages.removeAll { $0.id == page.id }; state.editPage = nil }
            }
        }
        .help(off ? "\(feature!.title) is switched off in Settings › Features"
              : hidden ? "Hidden from the island. Drag to reorder" : "Drag to reorder · right-click for more")
    }

    // MARK: arranging a page

    private var movableCount: Int {
        canvas.placements.filter { $0.isTile || $0.frame(customs: customs).minY >= bar - 1 }.count
    }

    /// The arrangements that fit this page, best first; none when there's nothing to choose.
    private var arrangeOptions: [(PageArrangement, IslandCanvas)] {
        guard lifted == nil, movableCount > 0 else { return [] }
        let options = PageArrangement.options(for: canvas, customs: customs, bar: bar,
                                              maxWidth: size.width - 40, maxBottom: canvasHeight - 44)
        // One widget already centred: nothing to offer.
        if options.count == 1, options[0].1 == canvas { return [] }
        return options
    }

    private var arrangeBar: some View {
        let options = arrangeOptions
        return HStack(spacing: 4) {
            Image(systemName: "rectangle.3.group").font(.system(size: 10, weight: .bold))
                .foregroundStyle(.primary.opacity(0.55)).padding(.leading, 4)
            ForEach(Array(options.enumerated()), id: \.element.0) { n, option in
                let current = option.1 == canvas
                Button {
                    withAnimation(.island) { canvas = option.1; selected = nil }
                    tick()
                } label: {
                    HStack(spacing: 5) {
                        ArrangeThumb(frames: thumbFrames(option.1))
                            .frame(width: 30, height: 18)
                        Text(option.0.title).islandLabel(.semibold, size: 10).lineLimit(1).fixedSize()
                        if n == 0 && !current {
                            Text("BEST").font(.system(size: 7, weight: .heavy)).tracking(0.4)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 8).frame(height: 26)
                    .background(Capsule().fill(current ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(current ? Color.accentColor : .clear, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(current ? "This page is laid out \(option.0.title.lowercased())" : "Lay this page out \(option.0.title.lowercased())")
            }
        }
        .padding(3)
        .background(Capsule().fill(Color(white: 0.1).opacity(0.92)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6))
        .fixedSize()
    }

    private func thumbFrames(_ c: IslandCanvas) -> [CGRect] {
        c.placements.filter { $0.isTile || $0.frame(customs: customs).minY >= bar - 1 }.map { $0.frame(customs: customs) }
    }

    // MARK: toolbar

    private var toolbar: some View {
        // Two rows: what's being arranged (and Tidy / Done), then the palette — so the
        // palette keeps its full width however many pages there are.
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                // The page being edited is always in view, however many pages there are.
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) { canvasPicker }
                        .onAppear { scrollToEdited(proxy) }
                        .onChange(of: state.editPage) { scrollToEdited(proxy) }
                }
                Spacer(minLength: 0)
                tidyButton
                doneButton
            }
            HStack(spacing: 10) {
                paletteRow
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
    }

    private var paletteRow: some View {
        HStack(spacing: 10) {
            Menu {
                Button("All") { paletteFilter = nil }
                Divider()
                ForEach(paletteGroups.map(\.title), id: \.self) { t in Button(t) { paletteFilter = t } }
            } label: {
                Label(paletteFilter ?? "All", systemImage: "line.3.horizontal.decrease")
                    .islandLabel(.semibold, size: 10)
            }
            .menuStyle(.borderlessButton)
            .controlSize(.small)
            .fixedSize()
            .help("Show one category")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(paletteGroups.filter { paletteFilter == nil || $0.title == paletteFilter }, id: \.title) { group in
                        Text(group.title.uppercased())
                            .font(.system(size: 9, weight: .bold)).tracking(0.6)
                            .foregroundStyle(.primary.opacity(0.4))
                            .padding(.leading, 6)
                            .fixedSize()
                        ForEach(group.items, id: \.self) { paletteChip($0) }
                        if group.title == "Pages" {
                            ForEach(Feature.allCases.filter(\.comingSoon)) { comingSoonChip($0) }
                        }
                    }
                    Button(action: onOpenSettings) {
                        Label("Build your own", systemImage: "plus")
                            .islandLabel(.semibold, size: 10)
                            .padding(.horizontal, 8).frame(height: 24)
                            .background(Capsule().strokeBorder(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .buttonStyle(.plain)
                    .help("Make your own widget in Settings")
                }
                .padding(.vertical, 4)
            }
            // Chips fade out where the strip scrolls, rather than being cut off.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.92),
                                         .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))

        }
    }

    private func scrollToEdited(_ proxy: ScrollViewProxy) {
        guard let i = state.editPage, i >= 0, prefs.design.pages.indices.contains(i) else { return }
        let id = prefs.design.pages[i].id
        DispatchQueue.main.async { withAnimation(.islandFast) { proxy.scrollTo(id, anchor: .center) } }
    }

    private var tidyButton: some View {
        Button(action: tidy) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(ScaleButtonStyle())
        .help("Tidy up: line everything up in neat rows with even spacing")
    }

    private var doneButton: some View {
        Button {
            withAnimation(.island) {
                state.editing = false
                state.mode = .collapsed
            }
        } label: {
            Text("Done")
                .islandLabel(.bold, size: 12)
                .foregroundStyle(.background)
                .padding(.horizontal, 14).frame(height: 26)
                .background(Capsule().fill(Color.primary))
        }
        .buttonStyle(ScaleButtonStyle())
        .keyboardShortcut(.defaultAction)
    }

    private var canvasPicker: some View {
        HStack(spacing: 2) {
            pickerButton("Resting", target: nil)
            pickerButton("Hover", target: IslandState.hoverPage)
            pickerButton("Hover ♪", target: IslandState.hoverMusicPage)
            pickerButton("Controls", target: IslandState.controlsPage)
            pickerButton("Unlock", target: IslandState.unlockPage)
            pickerButton("Lock", target: IslandState.lockPage)
            Text("Pages").islandLabel(.medium, size: 9).foregroundStyle(.primary.opacity(0.5))
                .padding(.leading, 4).fixedSize()
            ForEach(prefs.design.pages) { page in pageChip(page).id(page.id) }
            Button {
                withAnimation(.island) {
                    // One empty page, always last: a second + goes to the one already there.
                    if prefs.design.pages.last?.placements.isEmpty != true { prefs.design.pages.append(IslandCanvas()) }
                    state.editPage = prefs.design.pages.count - 1
                }
            } label: {
                Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Add a page to the open island")
            if let page = state.editPage, page >= 0, prefs.design.pages.indices.contains(page) {
                let hidden = prefs.design.pages[page].hidden == true
                Button { toggleHidden(page) } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye").font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(hidden ? "Show this page on the island" : "Hide this page from the island. It stays here, as you arranged it")
                if let f = pageFeature(prefs.design.pages[page]), f.canAlert {
                    let important = prefs.isImportant(f)
                    Button { prefs.setImportant(f, !important); tick() } label: {
                        Image(systemName: important ? "star.fill" : "star").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(important ? Color.yellow : Color.primary)
                            .frame(width: 26, height: 26).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(important ? "Important: \(f.title) may open the notch to tell you something. Click to keep it quiet"
                                    : "Mark Important: let \(f.title) open the notch to alert you")
                }
                Button {
                    withAnimation(.island) {
                        prefs.design.pages.remove(at: page)
                        state.editPage = nil
                    }
                } label: {
                    Image(systemName: "trash").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Delete this page")
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
        .fixedSize()
        .layoutPriority(1)
    }

    private func pickerButton(_ title: String, target: Int?) -> some View {
        let on = state.editPage == target
        return Button {
            withAnimation(.island) { state.editPage = target }
        } label: {
            Text(title)
                .islandLabel(.semibold, size: 10)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(on ? .black : .primary.opacity(0.8))
                .padding(.horizontal, 9).frame(height: 24)
                .background(Capsule().fill(on ? Color.primary : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// The palette in categories; in each, the full widgets first — the most capable
    /// leading — then the small pieces.
    private var paletteGroups: [(title: String, items: [Item])] {
        func parts(_ list: [Part]) -> [Item] { list.map(Item.part) }
        var groups: [(String, [Item])] = [
            ("Pages", [.tile(.vitals), .tile(.agents), .tile(.mac), .tile(.today)]),
            ("Smart", [.tile(.smartStack), .tile(.rings)] + parts([.agents, .liveActivity, .glance, .suggestedApp, .lockGlyph])),
            ("Music", [.tile(.media)] + parts([.trackInfo, .artwork, .playPause, .previous, .next, .visualizer, .title])),
            ("System", [.tile(.system), .tile(.network), .tile(.speedTest), .tile(.batteryHealth), .tile(.storage), .tile(.battery)]
                + parts([.deviceBatteries, .batteryGauge, .battery])),
            ("Health", [.tile(.health)] + parts([.macRings])),
            ("Time", [.tile(.clock), .tile(.calendar), .tile(.focus), .tile(.meeting)] + parts([.analogClock, .clock, .date, .calendarIcon, .nextEvent])),
            ("Controls", [.tile(.controls)] + parts([.brightnessSlider, .volumeSlider, .keyboardSlider, .timerButton, .muteButton, .awakeButton,
                                .darkModeButton, .lockButton, .voiceButton, .volumeGauge, .brightnessGauge, .editButton, .settingsButton])),
            ("Files", [.tile(.shelf), .tile(.clipboard)]),
        ]
        // Anything new that isn't sorted above still shows up.
        let listed = Set(groups.flatMap(\.1))
        let rest = palette.filter { !listed.contains($0) && !($0.isCustom) }
        if !rest.isEmpty { groups.append(("More", rest)) }
        let yours = customs.map { Item.tile(.custom($0.id)) } + customs.map { Item.part(.custom($0.id)) }
        if !yours.isEmpty { groups.append(("Yours", yours)) }
        return groups.map { (title: $0.0, items: $0.1) }
    }

    private var palette: [Item] {
        PartPlugin.all.map { Item.part($0.part) }
            + customs.map { Item.part(.custom($0.id)) }
            + Tile.builtIns.map(Item.tile)
            + customs.map { Item.tile(.custom($0.id)) }
    }

    @ViewBuilder
    private func paletteChip(_ item: Item) -> some View {
        if let f = Feature.owning(item), !prefs.isOn(f) {
            // Switched off: still listed, so it can be found, and it says where to turn it on.
            Button { bus.openSettings(.features) } label: {
                HStack(spacing: 5) {
                    Image(systemName: f.symbol).font(.system(size: 10, weight: .semibold))
                    Text(f.title).islandLabel(.semibold, size: 10).lineLimit(1)
                    Text("Off").islandLabel(.bold, size: 8.5).foregroundStyle(.primary.opacity(0.6))
                }
                .padding(.horizontal, 9).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .opacity(0.55)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(f.title) is switched off. Click to turn it on in Settings › Features")
        } else {
            liveChip(item)
        }
    }

    /// A feature on its way: listed so people know, but nothing to add yet.
    private func comingSoonChip(_ f: Feature) -> some View {
        HStack(spacing: 5) {
            Image(systemName: f.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(f.tint)
            Text(f.title).islandLabel(.semibold, size: 10).lineLimit(1)
            Text("SOON").font(.system(size: 7.5, weight: .heavy)).tracking(0.4)
                .padding(.horizontal, 4).frame(height: 13)
                .background(Capsule().fill(f.tint.opacity(0.25)))
        }
        .padding(.horizontal, 9).frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
        .opacity(0.6)
        .help("\(f.title) is coming: \(f.summary.lowercased())")
    }

    private func liveChip(_ item: Item) -> some View {
        let used = canvas.contains(item) || (isFullPage(item) && prefs.design.pages.contains { $0.contains(item) })
        let isWidget: Bool = { if case .tile = item { return true }; return false }()
        return HStack(spacing: 5) {
            Image(systemName: symbol(item)).font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isWidget ? Color.accentColor : Color.primary)
            Text(name(item).replacingOccurrences(of: " widget", with: "")).islandLabel(.semibold, size: 10).lineLimit(1)
        }
        .padding(.horizontal, 9).frame(height: 24)
        .background(
            // Widgets read as little cards; small pieces as plain pills.
            RoundedRectangle(cornerRadius: isWidget ? 7 : 12, style: .continuous)
                .fill(isWidget ? Color.accentColor.opacity(used ? 0.08 : 0.18) : Color.primary.opacity(used ? 0.06 : 0.14))
        )
        .opacity(used ? 0.5 : 1)
        .contentShape(Capsule())
        .onDrag { NSItemProvider(object: item.token as NSString) }
        .onTapGesture { add(item, at: nil) }
        .help(isFullPage(item) ? (used ? "\(name(item)) has its own page — click to go to it" : "Adds \(name(item)) as a page of its own")
              : used ? "\(name(item)) is placed — click to move it to a free spot" : "Drag onto the island, or click to add")
    }

    private func name(_ item: Item) -> String {
        switch item {
        case .part(let p): return PartPlugin.info(for: p, customs: customs).name
        case .tile(let t): return Self.tileName(t, customs: customs) + " widget"
        }
    }

    private func symbol(_ item: Item) -> String {
        switch item {
        case .part(let p): return PartPlugin.info(for: p, customs: customs).symbol
        case .tile(let t): return Self.tileSymbol(t, customs: customs)
        }
    }

    static func tileName(_ tile: Tile, customs: [CustomWidget]) -> String {
        switch tile {
        case .media: return "Now Playing"
        case .calendar: return "Calendar"
        case .clock: return "Clock"
        case .battery: return "Battery"
        case .shelf: return "Shelf"
        case .rings: return "Screen Time"
        case .smartStack: return "Smart Stack"
        case .system: return "System"
        case .network: return "Network"
        case .speedTest: return "Speed Test"
        case .batteryHealth: return "Battery Health"
        case .storage: return "Storage"
        case .health: return "Activity"
        case .vitals: return "Vitals"
        case .mac: return "Your Mac"
        case .today: return "Today"
        case .controls: return "Controls Panel"
        case .agents: return "AI Agents"
        case .focus: return "Focus"
        case .meeting: return "Meeting mode"
        case .clipboard: return "Clipboard"
        case .custom(let id): return customs.first { $0.id == id }?.name ?? "Widget"
        }
    }

    static func tileSymbol(_ tile: Tile, customs: [CustomWidget]) -> String {
        switch tile {
        case .media: return "music.note"
        case .calendar: return "calendar"
        case .clock: return "clock.fill"
        case .battery: return "battery.100"
        case .shelf: return "tray.full"
        case .rings: return "hourglass"
        case .smartStack: return "square.stack.fill"
        case .system: return "cpu"
        case .network: return "wifi"
        case .speedTest: return "speedometer"
        case .batteryHealth: return "battery.100percent"
        case .storage: return "internaldrive.fill"
        case .health: return "heart.fill"
        case .vitals: return "waveform.path.ecg"
        case .mac: return "laptopcomputer"
        case .today: return "sun.max.fill"
        case .controls: return "switch.2"
        case .agents: return "sparkles"
        case .focus: return "brain.head.profile"
        case .meeting: return "phone.fill"
        case .clipboard: return "doc.on.clipboard"
        case .custom(let id): return customs.first { $0.id == id }?.symbol ?? "square"
        }
    }
}

/// Live reordering in the page strip: a page moves as soon as it's dragged over another.
private struct PageDrop: DropDelegate {
    let target: UUID
    @Binding var dragging: UUID?
    let move: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }
    func dropEntered(info: DropInfo) {
        if let dragging, dragging != target { move(dragging, target) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { dragging = nil; return true }
}

/// A tiny picture of an arrangement: each widget as a rounded block.
struct ArrangeThumb: View {
    let frames: [CGRect]

    var body: some View {
        GeometryReader { g in
            let minX = frames.map(\.minX).min() ?? 0, minY = frames.map(\.minY).min() ?? 0
            let w = max((frames.map(\.maxX).max() ?? 1) - minX, 1), h = max((frames.map(\.maxY).max() ?? 1) - minY, 1)
            let k = min(g.size.width / w, g.size.height / h)
            let ox = (g.size.width - w * k) / 2, oy = (g.size.height - h * k) / 2
            ZStack(alignment: .topLeading) {
                ForEach(frames.indices, id: \.self) { i in
                    let f = frames[i]
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Color.primary.opacity(i == 0 ? 0.75 : 0.5))
                        .frame(width: max(f.width * k - 1.5, 2), height: max(f.height * k - 1.5, 2))
                        .offset(x: ox + (f.minX - minX) * k, y: oy + (f.minY - minY) * k)
                }
            }
        }
    }
}
