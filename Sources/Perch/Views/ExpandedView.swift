import SwiftUI
import QuickLookThumbnailing

/// The open island: the current page's items wherever they were placed, plus page dots.
struct ExpandedView: View {
    let placements: [Placement]
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var prefs: Preferences

    var onOpenSettings: () -> Void = {}
    var onEdit: () -> Void = {}

    var body: some View {
        ZStack(alignment: .bottom) {
            if placements.isEmpty {
                Button(action: onEdit) {
                    VStack(spacing: 6) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(.primary.opacity(0.35))
                        Text("Empty page — click to arrange it")
                            .islandLabel(.medium, size: 11)
                            .foregroundStyle(.primary.opacity(0.45))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(.plain)
            } else {
                CanvasView(placements: placements)
                    .id(state.page)
                    .transition(prefs.pageEffect.transition(from: state.pageEdge))
            }
            // Inset by the bottom corner's radius, so the dots and buttons sit inside the
            // curve rather than drifting into it.
            footer
                .padding(.horizontal, max(prefs.cornerRadius + 6, 16))
                .padding(.bottom, 6)
        }
        .foregroundStyle(.primary)
    }

    private var footer: some View {
        ZStack {
            // Page dots centred, as on iPhone and in Control Center.
            let count = prefs.shownPages.count
            if count > 1 {
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { index in
                        Button {
                            state.show(page: index)
                        } label: {
                            Capsule()
                                .fill(Color.primary.opacity(state.page == index ? 0.85 : 0.28))
                                .frame(width: state.page == index ? 14 : 6, height: 6)
                                .frame(width: state.page == index ? 24 : 16, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Page \(index + 1)")
                    }
                }
                .animation(.islandFast, value: state.page)
            }
            HStack(spacing: 2) {
                Spacer()
                FooterButton(symbol: "slider.horizontal.3", help: "Arrange this page", action: onEdit)
                FooterButton(symbol: "gearshape.fill", help: "\(Brand.name) settings", action: onOpenSettings)
            }
        }
        .frame(height: 26)
    }
}

/// A small icon with a generous, visible-on-hover target, so it doesn't take a sharp aim.
struct FooterButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary.opacity(hovering ? 0.9 : 0.5))
                .frame(width: 28, height: 26)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.12 : 0)).frame(width: 26, height: 26))
                .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .onHover { hovering = $0 }
        .animation(.islandFast, value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Media

struct MediaWidget: View {
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var prefs: Preferences
    @State private var scrubbing: Double?
    @State private var showRecent = false
    @ObservedObject private var devices = DeviceBatteries.shared
    @Environment(\.tileSize) private var tileSize
    private var fit: TileFit { tileSize.map(TileFit.init) ?? .medium }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if showRecent { recentList } else { main }
            if fit != .small, !media.recent.isEmpty {
                Button { withAnimation(.islandFast) { showRecent.toggle() } } label: {
                    Image(systemName: showRecent ? "xmark" : "clock.arrow.circlepath")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.primary.opacity(showRecent ? 0.8 : 0.45))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(showRecent ? 0.14 : 0)))
                        .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle())
                .help(showRecent ? "Back to Now Playing" : "Recently played")
                .accessibilityLabel(showRecent ? "Back to Now Playing" : "Recently played")
            }
        }
        .onDisappear { showRecent = false }
    }

    /// The last few things played, newest first; click one to play it again.
    private var recentList: some View {
        VStack(alignment: .leading, spacing: 3) {
            PageLabel("Recently played")
            ForEach(media.recent.prefix(fit == .large ? 5 : 3), id: \.self) { item in
                Button { media.play(item) } label: {
                    HStack(spacing: 8) {
                        appIcon(item.bundleID).frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Text([item.artist, item.app, PageFormat.ago(item.ended)].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 9, weight: .medium)).foregroundStyle(.primary.opacity(0.5)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.bundleID == "com.apple.Music" ? "Play it again" : "Open \(item.app)")
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .frame(width: tileSize?.width ?? 271, height: tileSize?.height ?? 130, alignment: .topLeading)
    }

    private func appIcon(_ bundleID: String) -> some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
            } else {
                PageIcon(symbol: "music.note", tint: PKTint.red, size: 20)
            }
        }
    }

    /// Headphones with a battery Perch can read (AirPods, Beats), for the line under the artist.
    private var headphones: KnownDevice? {
        devices.devices.first { d in
            let n = d.name.lowercased()
            return n.contains("airpods") || n.contains("beats") || d.symbol.contains("airpods") || d.symbol.contains("headphones")
        }
    }

    @ViewBuilder
    private var main: some View {
        if media.hasTrack && fit == .small {
            // Small: the cover, with play/pause under it.
            VStack(spacing: 8) {
                TrackArtwork(size: min((tileSize?.height ?? 132) - 46, 72), radius: 10)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                    .onTapGesture { media.openPlayer() }
                    .accessibilityElement()
                    .accessibilityLabel("Open \(media.now.app.isEmpty ? "the player" : media.now.app)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { media.openPlayer() }
                HStack(spacing: 14) {
                    transport("backward.fill", size: 11, action: media.previous)
                    transport(media.isPlaying ? "pause.fill" : "play.fill", size: 15, action: media.playPause)
                    transport("forward.fill", size: 11, action: media.next)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if media.hasTrack {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    TrackArtwork(size: fit == .large ? 96 : 64, radius: fit == .large ? 14 : 10)
                        .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                        .onTapGesture { media.openPlayer() }
                    .accessibilityElement()
                    .accessibilityLabel("Open \(media.now.app.isEmpty ? "the player" : media.now.app)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { media.openPlayer() }

                    VStack(alignment: .leading, spacing: 2) {
                        VStack(alignment: .leading, spacing: 2) {
                            MarqueeText(text: media.shownTitle, font: .system(size: 13, weight: .semibold))
                                .frame(height: 16)
                            Text(media.shownArtist.isEmpty ? media.now.app : media.shownArtist)
                                .islandLabel(.medium, size: 11)
                                .foregroundStyle(.primary.opacity(0.6))
                                .lineLimit(1)
                            if let h = headphones {
                                let low = h.batteries.map(\.percent).min() ?? 100
                                Label("\(h.name) · \(h.batteries.count > 1 ? h.batteries.map { "\($0.label) \($0.percent)%" }.joined(separator: " ") : "\(low)%")",
                                      systemImage: h.symbol)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(low <= 20 ? PKTint.red : .primary.opacity(0.5))
                                    .lineLimit(1)
                                    .padding(.top, 1)
                            }
                        }
                        .opensPlayer(media)
                        if prefs.showVisualizer {
                            // Only while playing: paused, flat bars read as a dashed line.
                            Visualizer(bars: 16, color: media.accent.map { Color(nsColor: $0) } ?? .primary.opacity(0.7))
                                .frame(height: 22)
                                .padding(.top, 2)
                                .opacity(media.isPlaying ? 1 : 0)
                                .animation(.islandFast, value: media.isPlaying)
                        }
                    }
                    Spacer(minLength: 0)
                }

                seekBar

                HStack(spacing: 22) {
                    Spacer()
                    transport("backward.fill", size: 13, action: media.previous)
                    transport(media.isPlaying ? "pause.fill" : "play.fill", size: 17, action: media.playPause)
                    transport("forward.fill", size: 13, action: media.next)
                    Spacer()
                }
            }
            .frame(maxWidth: tileSize == nil ? 271 : .infinity)
            .frame(width: tileSize == nil ? 271 : nil)
        } else {
            Group {
                if let last = media.lastPlayed { LastPlayedView(last: last, compact: fit == .small) }
                else {
                    PageEmpty(symbol: "music.note.list", title: "Nothing playing",
                              detail: fit == .small ? nil : "Play something in Music, Spotify or a browser")
                }
            }
            .frame(width: tileSize?.width ?? 271, height: tileSize?.height ?? 130)
        }
    }

    private var seekBar: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            seekBarContent(position: media.now.currentPosition(at: context.date))
        }
    }

    private func seekBarContent(position: Double) -> some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let progress = media.now.duration > 0
                    ? min(max((scrubbing ?? position) / media.now.duration, 0), 1)
                    : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.18))
                    Capsule().fill(Color.primary.opacity(0.85))
                        .frame(width: geo.size.width * progress)
                }
                .frame(height: 4)
                .contentShape(Rectangle().inset(by: -8))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard media.now.duration > 0 else { return }
                            let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                            scrubbing = ratio * media.now.duration
                        }
                        .onEnded { _ in
                            if let target = scrubbing {
                                media.nudgePosition(target)
                                media.seek(to: target)
                            }
                            scrubbing = nil
                        }
                )
            }
            .frame(height: 4)

            HStack {
                Text((scrubbing ?? position).clockString)
                Spacer()
                Text(media.now.duration.clockString)
            }
            .islandLabel(.medium, size: 9)
            .foregroundStyle(.primary.opacity(0.45))
        }
    }

    private func transport(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(SpokenName.of(symbol))
    }
}

/// What the Media page shows when nothing is playing: the last thing that played, and a
/// way to pick it up again, so the page is never just empty.
private struct LastPlayedView: View {
    let last: MediaController.LastPlayed
    let compact: Bool
    @EnvironmentObject var media: MediaController

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            HStack(spacing: 10) {
                cover.frame(width: compact ? 40 : 54, height: compact ? 40 : 54)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Last played · \(PageFormat.ago(last.ended))".uppercased())
                        .font(.system(size: 8.5, weight: .bold)).tracking(0.3).foregroundStyle(.primary.opacity(0.45)).lineLimit(1)
                    Text(last.title).font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                    Text([last.artist, last.app].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if !compact {
                HStack(spacing: 8) {
                    PagePill(title: canPlay ? "Resume" : "Open \(last.app)", symbol: canPlay ? "play.fill" : nil,
                             tint: Color.primary.opacity(0.9), text: Color(white: 0.08), height: 24) {
                        canPlay ? media.resumeLast() : media.openLastApp()
                    }
                    if canPlay {
                        PagePill(title: "Open \(last.app)", height: 24) { media.openLastApp() }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .accessibilityElement(children: .contain)
    }

    private var canPlay: Bool { ["com.apple.Music", "com.spotify.client"].contains(last.bundleID) }

    /// The page redraws every second while open; the app's icon is looked up once, not each time.
    /// A nil entry remembers "not found", so a missing app isn't looked up again each second.
    private static var icons: [String: NSImage?] = [:]
    private static func appIcon(_ bundleID: String) -> NSImage? {
        if let cached = icons[bundleID] { return cached }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        icons[bundleID] = .some(icon)
        return icon
    }

    @ViewBuilder
    private var cover: some View {
        if let art = media.lastArtwork {
            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .opacity(0.85)
        } else if let icon = Self.appIcon(last.bundleID) {
            Image(nsImage: icon).resizable().interpolation(.high)
        } else {
            PageIcon(symbol: "music.note", tint: PKTint.red, size: 40)
        }
    }
}

/// Scrolls long titles back and forth instead of truncating them.
struct MarqueeText: View {
    let text: String
    let font: Font
    /// Where the text sits when it fits; long text always scrolls from the leading edge.
    var alignment: Alignment = .leading
    @State private var offset: CGFloat = 0
    @State private var textWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            Text(text)
                .font(font)
                .lineLimit(1)
                .fixedSize()
                .background(
                    GeometryReader { inner in
                        Color.clear.onAppear { textWidth = inner.size.width }
                            .onChange(of: text) { textWidth = inner.size.width; offset = 0 }
                    }
                )
                .offset(x: offset)
                .frame(width: geo.size.width, alignment: textWidth > geo.size.width + 4 ? .leading : alignment)
                .clipped()
                // Soft edges while it scrolls, so letters fade out rather than being cut.
                .mask(
                    LinearGradient(stops: textWidth > geo.size.width + 4 ? [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.88),
                        .init(color: .clear, location: 1),
                    ] : [.init(color: .black, location: 0), .init(color: .black, location: 1)],
                    startPoint: .leading, endPoint: .trailing)
                )
                .onAppear { animate(in: geo.size.width) }
                .onChange(of: textWidth) { animate(in: geo.size.width) }
        }
    }

    private func animate(in available: CGFloat) {
        guard textWidth > available + 4 else { offset = 0; return }
        let distance = textWidth - available + 8
        offset = 0
        withAnimation(.linear(duration: Double(distance) / 22).delay(1.4).repeatForever(autoreverses: true)) {
            offset = -distance
        }
    }
}

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.islandFast, value: configuration.isPressed)
    }
}

// MARK: - Calendar

struct CalendarWidget: View {
    @EnvironmentObject var calendar: CalendarService

    var body: some View {
        // Mirrors MediaWidget's layout (fixed anchor at the outer edge, variable
        // content toward the shared divider) so the duo view balances left/right.
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(headline)
                    .islandLabel(.semibold, size: 10)
                    .foregroundStyle(soon ? Color.orange : .primary.opacity(0.45))
                    .lineLimit(1)
                if !calendar.accessGranted {
                    Text("Grant calendar access in System Settings › Privacy & Security › Calendars.")
                        .islandLabel(.medium, size: 10)
                        .foregroundStyle(.primary.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                } else if calendar.events.isEmpty {
                    Text("Nothing on the calendar")
                        .islandLabel(.medium, size: 11)
                        .foregroundStyle(.primary.opacity(0.4))
                } else {
                    ForEach(calendar.events.prefix(3)) { event in
                        HStack(alignment: .top, spacing: 6) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(Color(hex: event.colorHex))
                                .frame(width: 3, height: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title)
                                    .islandLabel(.semibold, size: 11)
                                    .foregroundStyle(.primary.opacity(event.isNow ? 1 : 0.9))
                                    .lineLimit(1)
                                Text(subtitle(for: event))
                                    .islandLabel(.medium, size: 9)
                                    .foregroundStyle(.primary.opacity(0.45))
                                    .lineLimit(1)
                            }
                        }
                    }
                    if let e = calendar.events.first(where: { $0.joinURL != nil && $0.start.timeIntervalSinceNow < 15 * 60 && $0.end > Date() }),
                       let url = e.joinURL {
                        Button { NSWorkspace.shared.open(url) } label: {
                            Label("Join", systemImage: "video.fill")
                                .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 10).frame(height: 20)
                                .background(Capsule().fill(Color.green.gradient))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .help("Join \(e.title)")
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 131, alignment: .leading)
            MiniMonth(busyDays: calendar.busyDays)
                .frame(width: 128)
        }
        .frame(height: 132)
    }

    /// Counts down to the next event when it's today, the way the Lock Screen does.
    private var headline: String {
        guard let next = calendar.events.first(where: { !$0.isAllDay && $0.end > Date() }) else { return "Up next" }
        if next.isNow { return "Now · ends \(PageFormat.until(next.end))" }
        guard Calendar.current.isDateInToday(next.start) else { return "Up next" }
        return "Next \(PageFormat.until(next.start))"
    }

    private var soon: Bool {
        guard let next = calendar.events.first(where: { !$0.isAllDay && $0.end > Date() }) else { return false }
        return next.isNow || next.start.timeIntervalSinceNow < 15 * 60
    }

    private func subtitle(for event: CalendarService.Item) -> String {
        if event.isAllDay { return "All day" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        let time = formatter.string(from: event.start)
        if Calendar.current.isDateInToday(event.start) {
            return event.isNow ? "Now · \(time)" : time
        }
        let day = DateFormatter()
        day.dateFormat = "EEE"
        return "\(day.string(from: event.start)) · \(time)"
    }
}

struct MiniMonth: View {
    let busyDays: Set<Int>
    private let calendar = Calendar.current

    var body: some View {
        let today = Date()
        let day = calendar.component(.day, from: today)
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
        let daysInMonth = calendar.range(of: .day, in: .month, for: today)?.count ?? 30
        let leading = (calendar.component(.weekday, from: monthStart) - calendar.firstWeekday + 7) % 7

        VStack(alignment: .leading, spacing: 4) {
            Text(today, format: .dateTime.month(.wide).year())
                .islandLabel(.semibold, size: 10)
                .foregroundStyle(.primary.opacity(0.55))

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(15), spacing: 2), count: 7), spacing: 2) {
                // Weekday headers, leading blanks and days share one grid, so their ids
                // must not collide or SwiftUI silently drops the duplicates.
                ForEach(Array(0..<7), id: \.self) { index in
                    Text(weekdayInitial(index))
                        .islandLabel(.semibold, size: 7)
                        .foregroundStyle(.primary.opacity(0.3))
                }
                ForEach(Array(0..<leading).map { -1 - $0 }, id: \.self) { _ in Color.clear.frame(height: 14) }
                ForEach(Array(1...daysInMonth).map { 100 + $0 }, id: \.self) { id in
                    let d = id - 100
                    ZStack {
                        if d == day {
                            Circle().fill(Color.primary).frame(width: 15, height: 15)
                        }
                        VStack(spacing: 1) {
                            Text("\(d)")
                                .islandLabel(d == day ? .bold : .medium, size: 8)
                                .foregroundStyle(d == day ? AnyShapeStyle(.background) : AnyShapeStyle(Color.primary.opacity(0.75)))
                            Circle()
                                .fill(busyDays.contains(d) ? (d == day ? Color(nsColor: .windowBackgroundColor) : Color.primary.opacity(0.7)) : Color.clear)
                                .frame(width: 2.5, height: 2.5)
                        }
                    }
                    .frame(height: 15)
                }
            }
        }
    }

    private func weekdayInitial(_ index: Int) -> String {
        let symbols = calendar.veryShortWeekdaySymbols
        return symbols[(index + calendar.firstWeekday - 1) % 7]
    }
}

// MARK: - Shelf

struct ShelfWidget: View {
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var clipboard = ClipboardStore.shared
    @Environment(\.tileSize) private var tileSize
    @EnvironmentObject var state: IslandState
    /// Files you parked, or the clipboard's recent copies.
    private var showingClips: Bool { state.shelfShowsClips }
    /// REQ-21: each tab's page. No timers; changes only on a click, a key press or the list changing.
    @State private var paging = ShelfPagingState()
    private var shelfWidth: CGFloat { tileSize?.width ?? ShelfPaging.normalWidth }
    private var onClipsTab: Bool { showingClips && prefs.clipboardHistory }
    private var tab_: ShelfPaging.Tab { onClipsTab ? .clips : .files }
    private func size(_ t: ShelfPaging.Tab) -> Int { ShelfPaging.pageSize(t, width: shelfWidth) }
    private func total(_ t: ShelfPaging.Tab) -> Int { t == .clips ? clipboard.clips.count : shelf.items.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                if prefs.clipboardHistory {
                    tab("Files", count: shelf.items.count, on: !showingClips) { state.shelfShowsClips = false }
                    tab("Clipboard", count: clipboard.clips.count, on: showingClips) { state.shelfShowsClips = true }
                } else {
                    Text("Shelf").islandLabel(.semibold, size: 11).foregroundStyle(.primary.opacity(0.5))
                }
                Spacer(minLength: 0)
                if ClipboardPaging.showsRow(total: total(tab_), size: size(tab_)) { pager(tab_) }
                Spacer(minLength: 0)
                if showingClips && prefs.clipboardHistory {
                    if !clipboard.clips.isEmpty {
                        FooterButton(symbol: "trash", help: "Clear the clipboard history", action: clipboard.clear)
                    }
                } else if !shelf.items.isEmpty {
                    if shelf.selection.count > 1 {
                        Text("\(shelf.selection.count) selected").islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.55))
                    }
                    Button(action: shelf.airdropAll) {
                        Label("AirDrop", systemImage: "wifi")
                            .islandLabel(.semibold, size: 10)
                            .foregroundStyle(.primary.opacity(0.75))
                            .padding(.horizontal, 8).frame(height: 24)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle())
                    FooterButton(symbol: "trash", help: "Clear the Shelf", action: shelf.clear)
                }
            }

            if showingClips && prefs.clipboardHistory {
                clips
            } else if shelf.items.isEmpty {
                ShelfSuggestions(fallback: empty("tray.and.arrow.down", "Drop files or screenshots on the notch to park them here"))
            } else {
                let n = size(.files)
                let r = ClipboardPaging.range(page: paging.current(.files, total: shelf.items.count, size: n), total: shelf.items.count, size: n)
                HStack(spacing: ShelfPaging.fileSpacing) {
                    ForEach(Array(shelf.items[r])) { item in ShelfItemView(item: item) }
                }
                .padding(.top, 6)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { stepPage(-1) }
        .onKeyPress(.rightArrow) { stepPage(1) }
        .onAppear { paging.reset() }
        .onChange(of: showingClips) { _, _ in paging.reset() }
        .onChange(of: shelf.items.count) { _, t in paging.clamp(.files, total: t, size: size(.files)) }
        .onChange(of: clipboard.clips.count) { _, t in paging.clamp(.clips, total: t, size: size(.clips)) }
        .onChange(of: shelfWidth) { _, _ in
            paging.clamp(.files, total: total(.files), size: size(.files))
            paging.clamp(.clips, total: total(.clips), size: size(.clips))
        }
        // Breathing room from the island's rounded edges.
        .padding(.horizontal, 10)
        .frame(width: tileSize?.width ?? 380, height: tileSize.map { $0.height - 12 } ?? 120)
        .onDisappear { shelf.selection = [] }
        .animation(.islandFast, value: showingClips)
    }

    @ViewBuilder
    private var clips: some View {
        if clipboard.clips.isEmpty {
            empty("doc.on.clipboard", "What you copy shows up here, the last \(prefs.clipboardLimit). Never passwords.")
        } else {
            let n = size(.clips)
            let r = ClipboardPaging.range(page: paging.current(.clips, total: clipboard.clips.count, size: n), total: clipboard.clips.count, size: n)
            HStack(spacing: ShelfPaging.clipSpacing) {
                ForEach(Array(clipboard.clips[r])) { clip in ClipView(clip: clip) }
            }
            .padding(.top, 6)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stepPage(_ delta: Int) -> KeyPress.Result {
        let t = tab_
        guard ClipboardPaging.showsRow(total: total(t), size: size(t)) else { return .ignored }
        paging.step(t, delta, total: total(t), size: size(t))
        return .handled
    }

    /// ◀ "4 - 6 of 12" ▶ in the top row; dots instead of the label when it doesn't fit.
    private func pager(_ t: ShelfPaging.Tab) -> some View {
        let n = size(t), count = total(t)
        let page = paging.current(t, total: count, size: n)
        let pages = ClipboardPaging.pageCount(total: count, size: n)
        return HStack(spacing: 6) {
            Button { withAnimation(.islandFast) { paging.step(t, -1, total: count, size: n) } } label: {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ClipboardPaging.canGoBack(page: page, total: count, size: n))
            .accessibilityLabel(ShelfPaging.backLabel(t))
            ViewThatFits(in: .horizontal) {
                Text(ClipboardPaging.label(page: page, total: count, size: n))
                    .islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.6)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                HStack(spacing: 4) {
                    ForEach(0..<pages, id: \.self) { i in
                        Circle().fill(Color.primary.opacity(i == page ? 0.85 : 0.25)).frame(width: 5, height: 5)
                    }
                }
            }
            .accessibilityHidden(true)
            Button { withAnimation(.islandFast) { paging.step(t, 1, total: count, size: n) } } label: {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ClipboardPaging.canGoForward(page: page, total: count, size: n))
            .accessibilityLabel(ShelfPaging.forwardLabel(t, page: page, total: count, size: n))
        }
        .foregroundStyle(.primary.opacity(0.7))
    }

    private func empty(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.primary.opacity(0.35))
            Text(text)
                .islandLabel(.medium, size: 10)
                .foregroundStyle(.primary.opacity(0.4))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tab(_ title: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text(title)
                if count > 0 { Text("\(count)").foregroundStyle(.primary.opacity(0.45)) }
            }
            .islandLabel(.semibold, size: 11)
            .foregroundStyle(.primary.opacity(on ? 0.9 : 0.45))
            .padding(.horizontal, 8).frame(height: 22)
            .background(Capsule().fill(Color.primary.opacity(on ? 0.12 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The empty Shelf offers what you just made: the newest screenshot, download and copied
/// link from the last half hour, each one click from being parked.
private struct ShelfSuggestions<Fallback: View>: View {
    let fallback: Fallback
    @ObservedObject private var recent = RecentFiles.shared
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        Group {
            if recent.suggestions.isEmpty {
                fallback
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    PageLabel("Just made on this Mac · drop anything on the notch to park it")
                        .padding(.top, 2)
                    ForEach(recent.suggestions.prefix(3)) { s in row(s) }
                    Spacer(minLength: 0)
                }
            }
        }
        .onAppear { recent.attach() }
        .onDisappear { recent.detach() }
    }

    private func row(_ s: RecentFiles.Suggestion) -> some View {
        HStack(spacing: 8) {
            icon(s).frame(width: 22, height: 22).clipped()
            VStack(alignment: .leading, spacing: 0) {
                Text(s.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(detail(s)).font(.system(size: 9, weight: .medium)).foregroundStyle(.primary.opacity(0.5)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PagePill(title: "Park", symbol: "plus", height: 20) {
                withAnimation(.islandFast) { RecentFiles.park(s, on: shelf) }
            }
            .help(s.kind == .link ? "Keep this link on the Shelf" : "Keep it on the Shelf; the file stays where it is")
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(s.url) }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Park") { RecentFiles.park(s, on: shelf) }
    }

    @ViewBuilder
    private func icon(_ s: RecentFiles.Suggestion) -> some View {
        switch s.kind {
        case .link: PageIcon(symbol: "link", tint: PKTint.blue, size: 22)
        default: FileThumbnail(url: s.url)
        }
    }

    private func detail(_ s: RecentFiles.Suggestion) -> String {
        let when = PageFormat.ago(s.date)
        switch s.kind {
        case .link: return "Copied · \(when)"
        case .screenshot, .download:
            let folder = FileManager.default.displayName(atPath: s.url.deletingLastPathComponent().path)
            var parts = [folder, when]
            if s.kind == .download, let size = try? s.url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                parts.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
            }
            return parts.joined(separator: " · ")
        }
    }
}

/// A file's Quick Look thumbnail (a screenshot shows as itself), its icon until that's ready.
private struct FileThumbnail: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color.primary.opacity(0.2), lineWidth: 0.5))
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
            }
        }
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 40, height: 40),
                                                       scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                image = rep.nsImage
            }
        }
    }
}

/// One parked file: its picture (a screenshot shows as itself), its name, and on hover a ⊖ to
/// remove it. Click selects (⌘ adds, ⇧ a range); dragging carries every selected item.
private struct ShelfItemView: View {
    let item: ShelfItem
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var grab = TextGrabStatus.shared
    @State private var hovering = false
    private var selected: Bool { shelf.selection.contains(item.id) }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: item.icon)
                .resizable()
                .aspectRatio(contentMode: item.owned ? .fill : .fit)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: item.owned ? 7 : 0, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(item.owned ? 0.2 : 0), lineWidth: 0.75))
            if let note = grab.message(for: item.url) {
                Text(note)
                    .islandLabel(.semibold, size: 8)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .frame(width: 58)
            } else {
                Text(item.name)
                    .islandLabel(.medium, size: 8)
                    .foregroundStyle(.primary.opacity(selected ? 0.95 : 0.7))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: 58)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.accentColor.opacity(selected ? 0.35 : 0)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.accentColor.opacity(selected ? 0.9 : 0), lineWidth: 1.2))
        .overlay {
            ShelfMouse(onClick: { mods in withAnimation(.islandFast) { shelf.click(item, modifiers: mods) } },
                       onDoubleClick: { shelf.open(item) },
                       onHover: { hovering = $0 },
                       dragItems: { shelf.dragItems(from: item) },
                       onDragEnded: { items, landed in
                           guard landed, prefs.shelfRemoveAfterDrop else { return }
                           withAnimation(.islandFast) { shelf.remove(items, deleteAfter: 60) }
                       },
                       menu: { menu })
        }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(.islandFast) { shelf.remove(item) } } label: {
                    Image(systemName: "minus.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.primary, Color(white: 0.35))
                        .font(.system(size: 15))
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle())
                .offset(x: 6, y: -10)
                .help(item.owned ? "Remove and delete" : "Remove from the Shelf")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.islandFast, value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { shelf.open(item) }
        .accessibilityAction(named: "Select") { shelf.click(item, modifiers: .command) }
        .accessibilityAction(named: "Reveal in Finder") { shelf.reveal(item) }
        .accessibilityAction(named: "Remove from the Shelf") { shelf.remove(item) }
        .help(item.name)
    }

    private var menu: [(title: String, destructive: Bool, action: () -> Void)] {
        let many = shelf.selection.count > 1 && selected
        let targets = many ? shelf.items.filter { shelf.selection.contains($0.id) } : [item]
        // A picture's text, read on this Mac, onto the clipboard (it then shows in Recent copies).
        let readable = !many && TextGrab.canRead(item.url)
        return [
            ("Open", false, { targets.forEach(shelf.open) }),
            ("Reveal in Finder", false, { NSWorkspace.shared.activateFileViewerSelecting(targets.map(\.url)) }),
        ] + (readable ? [("Copy Text in Image", false, { TextGrabStatus.shared.copy(from: item.url) })] : [])
          + (readable && grab.message(for: item.url) != nil ? [(TextGrabStatus.noText, false, {})] : []) + [
            ("Select All", false, { shelf.selectAll() }),
            ("-", false, {}),
            (many ? "Remove \(targets.count) Items" : (item.owned ? "Remove and Delete" : "Remove"), true,
             { withAnimation(.islandFast) { shelf.remove(targets) } }),
        ]
    }
}

/// One copy from the clipboard history: click to copy it again, drag it out, ⊖ to forget it.
private struct ClipView: View {
    let clip: ClipboardStore.Clip
    @ObservedObject private var clipboard = ClipboardStore.shared
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        Button {
            clipboard.copy(clip)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { copied = false }
        } label: {
            preview
                .frame(width: 96, height: 58)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
                .overlay {
                    if copied {
                        Label("Copied", systemImage: "checkmark").islandLabel(.semibold, size: 10)
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(Capsule().fill(.thinMaterial))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(.islandFast) { clipboard.remove(clip) } } label: {
                    Image(systemName: "minus.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.primary, Color(white: 0.35))
                        .font(.system(size: 14))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle())
                .offset(x: 6, y: -8)
                .help("Forget this copy")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { hovering = $0 }
        .animation(.islandFast, value: hovering)
        .animation(.islandFast, value: copied)
        .onDrag { provider }
        .help("Click to copy again")
        .accessibilityLabel(label)
        .accessibilityHint("Copies it again")
    }

    @ViewBuilder
    private var preview: some View {
        switch clip.content {
        case .text(let s):
            Text(s.trimmingCharacters(in: .whitespacesAndNewlines))
                .islandLabel(.medium, size: 9)
                .foregroundStyle(.primary.opacity(0.8))
                .lineLimit(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(7)
        case .image(let image):
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 96, height: 58).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        case .files(let urls):
            VStack(spacing: 2) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path)).resizable().frame(width: 26, height: 26)
                Text(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files")
                    .islandLabel(.medium, size: 8).foregroundStyle(.primary.opacity(0.7)).lineLimit(1).truncationMode(.middle)
            }
            .padding(5)
        }
    }

    private var label: String {
        switch clip.content {
        case .text(let s): return "Copied text: \(s.prefix(80))"
        case .image: return "Copied image"
        case .files(let urls): return urls.count == 1 ? "Copied file \(urls[0].lastPathComponent)" : "\(urls.count) copied files"
        }
    }

    private var provider: NSItemProvider {
        switch clip.content {
        case .text(let s): return NSItemProvider(object: s as NSString)
        case .image(let image): return NSItemProvider(object: image)
        case .files(let urls): return NSItemProvider(contentsOf: urls[0]) ?? NSItemProvider()
        }
    }
}

/// Shown while a file is dragged near the notch: the whole island is the target.
struct DropZoneView: View {
    var targeted = false
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var state: IslandState

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: max(state.notchSize.height, 32))
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(targeted ? 0.9 : 0.35),
                                      style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [5, 4]))
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.accentColor.opacity(targeted ? 0.25 : 0.06)))
                    Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                        .font(.system(size: 22, weight: .semibold))
                        .symbolEffectBounce(targeted)
                }
                .frame(width: 64, height: 64)
                .scaleEffect(targeted ? 1.06 : 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(targeted ? "Let go to add to the Shelf" : "Drop on the island")
                        .islandLabel(.semibold, size: 13)
                    Text(shelf.items.isEmpty ? "It stays here until you drag it out"
                         : "\(shelf.items.count) on the Shelf")
                        .islandLabel(.medium, size: 11)
                        .foregroundStyle(.primary.opacity(0.55))
                }
                if !shelf.items.isEmpty {
                    HStack(spacing: -10) {
                        ForEach(shelf.items.suffix(3)) { item in
                            Image(nsImage: item.icon).resizable().frame(width: 30, height: 30)
                        }
                    }
                    .padding(.leading, 6)
                }
            }
            // The whole group centred under the camera, like every other island layout.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 20)
        }
        .foregroundStyle(.primary)
        .animation(.islandFast, value: targeted)
    }
}

private extension View {
    @ViewBuilder func symbolEffectBounce(_ on: Bool) -> some View {
        if #available(macOS 14.0, *) { self.symbolEffect(.bounce, value: on) } else { self }
    }
}
