import SwiftUI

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
            let count = prefs.design.pages.count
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
    @Environment(\.tileSize) private var tileSize
    private var fit: TileFit { tileSize.map(TileFit.init) ?? .medium }

    var body: some View {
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
                            MarqueeText(text: media.now.title, font: .system(size: 13, weight: .semibold))
                                .frame(height: 16)
                            Text(media.now.artist.isEmpty ? media.now.app : media.now.artist)
                                .islandLabel(.medium, size: 11)
                                .foregroundStyle(.primary.opacity(0.6))
                                .lineLimit(1)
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
            VStack(spacing: 6) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.primary.opacity(0.35))
                Text("Nothing playing")
                    .islandLabel(.medium, size: 11)
                    .foregroundStyle(.primary.opacity(0.4))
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
                Text("Up next")
                    .islandLabel(.semibold, size: 10)
                    .foregroundStyle(.primary.opacity(0.4))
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
                    ForEach(calendar.events.prefix(4)) { event in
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
                }
                Spacer(minLength: 0)
            }
            .frame(width: 131, alignment: .leading)
            MiniMonth(busyDays: calendar.busyDays)
                .frame(width: 128)
        }
        .frame(height: 132)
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
    @Environment(\.tileSize) private var tileSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text("Shelf")
                    .islandLabel(.semibold, size: 11)
                    .foregroundStyle(.primary.opacity(0.5))
                Spacer()
                if !shelf.items.isEmpty {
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

            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(.primary.opacity(0.35))
                    Text("Drop files or screenshots on the notch to park them here")
                        .islandLabel(.medium, size: 10)
                        .foregroundStyle(.primary.opacity(0.4))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(shelf.items) { item in
                            ShelfItemView(item: item)
                        }
                    }
                    .padding(.top, 6)
                    .padding(.horizontal, 2)
                }
            }
        }
        // Breathing room from the island's rounded edges.
        .padding(.horizontal, 10)
        .frame(width: tileSize?.width ?? 380, height: tileSize.map { $0.height - 12 } ?? 120)
    }
}

/// One parked file: its picture (a screenshot shows as itself), its name, and on hover
/// a ⊖ to remove it — which deletes Perch's own copy of a screenshot or image.
private struct ShelfItemView: View {
    let item: ShelfItem
    @EnvironmentObject var shelf: ShelfStore
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: item.icon)
                .resizable()
                .aspectRatio(contentMode: item.owned ? .fill : .fit)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: item.owned ? 7 : 0, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(item.owned ? 0.2 : 0), lineWidth: 0.75))
            Text(item.name)
                .islandLabel(.medium, size: 8)
                .foregroundStyle(.primary.opacity(0.7))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 58)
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
        .onHover { hovering = $0 }
        .animation(.islandFast, value: hovering)
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { shelf.open(item) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { shelf.open(item) }
        .accessibilityAction(named: "Reveal in Finder") { shelf.reveal(item) }
        .accessibilityAction(named: "Remove from the Shelf") { shelf.remove(item) }
        .contextMenu {
            Button("Open") { shelf.open(item) }
            Button("Reveal in Finder") { shelf.reveal(item) }
            Divider()
            Button(item.owned ? "Remove and Delete" : "Remove", role: .destructive) { shelf.remove(item) }
        }
        .help(item.name)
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
