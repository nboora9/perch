import SwiftUI

/// Apple Watch's visual language, brought to the notch: Activity-style rings, circular
/// complications, and a Smart Stack that floats whatever matters right now to the top.
enum WatchColors {
    // Activity's red, green and cyan; a skin's own three colours when one is on.
    static var move: Color { Skin.widgetPalette?[0] ?? Color(red: 0.98, green: 0.07, blue: 0.31) }
    static var exercise: Color { Skin.widgetPalette?[1] ?? Color(red: 0.65, green: 1.0, blue: 0.0) }
    static var stand: Color { Skin.widgetPalette?[2] ?? Color(red: 0.0, green: 0.94, blue: 1.0) }
}

/// The three numbers behind Mac Rings.
struct RingValues {
    /// Time in front of apps today versus your daily goal.
    let screen: Double
    /// How far through the day it is.
    let day: Double
    /// Battery (or full, on power).
    let battery: Double

    static func now(usage: UsageStore, power: PowerModel, goalHours: Double) -> RingValues {
        let today = UsageStore.dayKey(Date())
        let seconds = usage.appUsage[today]?.filter { !UsageStore.ignoredApps.contains($0.key) }
            .values.reduce(0) { $0 + $1.values.reduce(0, +) } ?? 0
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let day = Date().timeIntervalSince(start) / 86_400
        return RingValues(screen: seconds / (goalHours * 3600), day: day,
                          battery: power.hasBattery ? Double(power.percentage) / 100 : 1)
    }
}

/// Concentric Activity rings. Values past 1 keep going round, like closing your Move ring twice.
struct ActivityRings: View {
    let values: [Double]
    let colors: [Color]
    var lineFraction: CGFloat = 0.13

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let line = d * lineFraction
            ZStack {
                ForEach(values.indices, id: \.self) { i in
                    let inset = CGFloat(i) * (line + d * 0.02) + line / 2
                    Ring(value: values[i], color: colors[i % colors.count], line: line)
                        .padding(inset)
                }
            }
            .frame(width: d, height: d)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private struct Ring: View {
        let value: Double
        let color: Color
        let line: CGFloat

        var body: some View {
            ZStack {
                Circle().stroke(color.opacity(0.22), lineWidth: line)
                Circle()
                    .trim(from: 0, to: min(max(value, 0.001), 1))
                    .stroke(AngularGradient(colors: [color.opacity(0.85), color], center: .center),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if value > 1 {
                    // The overlap past a full ring, with its little shadowed tip.
                    Circle()
                        .trim(from: 0, to: min(value - 1, 1))
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: .black.opacity(0.4), radius: line * 0.3)
                }
            }
            .animation(.island, value: value)
        }
    }
}

/// A Watch circular complication: a 270° gauge open at the bottom, the symbol inside
/// and the reading in the gap.
struct CircularComplication: View {
    let value: Double
    let symbol: String
    let label: String
    var tint: Color = .white

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .trim(from: 0.125, to: 0.875)
                    .stroke(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: d * 0.1, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.125, to: 0.125 + 0.75 * min(max(value, 0), 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: d * 0.1, lineCap: .round))
                    .rotationEffect(.degrees(90))
                    .animation(.island, value: value)
                Image(systemName: symbol)
                    .font(.system(size: d * 0.32, weight: .semibold))
                    .foregroundStyle(tint)
                    .offset(y: -d * 0.04)
                Text(label)
                    .font(.system(size: d * 0.2, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .offset(y: d * 0.4)
            }
            .padding(d * 0.06)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Tiles

/// Screen Time: the goal ring and today's apps at the standard size; the full Screen Time
/// page (by hour, by app, the week) when it has the room.
struct RingsTile: View {
    @EnvironmentObject var usage: UsageStore
    @EnvironmentObject var power: PowerModel
    @EnvironmentObject var prefs: Preferences
    @Environment(\.tileSize) private var tileSize

    var body: some View {
        if let s = tileSize, s.width >= 400, s.height >= 180 {
            ScreenTimePage()
        } else {
            compact
        }
    }

    /// The standard-size tile: the goal ring, today's total against your usual, and the
    /// apps that took it.
    @AppStorage(ScreenTimeStyle.key) private var style: ScreenTimeStyle = .summary

    private var compact: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let lookup = AppTypeLookup.shared
            let overrides = prefs.appTypeOverrides
            let s = ScreenTimeStats.make(usage.appUsage, now: ctx.date, typeOf: { lookup.type(of: $0, overrides: overrides) })
            let goal = prefs.screenTimeGoal * 3600
            let showType = style == .summary && prefs.learnFromUsage && s.today >= 60
            let small = tileSize.map { TileFit($0) == .small } ?? false
            let ring = min(max((tileSize?.height ?? 132) - 44, 56), 120)
            HStack(spacing: 14) {
                if style == .rings {
                    let v = RingValues.now(usage: usage, power: power, goalHours: prefs.screenTimeGoal)
                    ActivityRings(values: [v.screen, v.day, v.battery],
                                  colors: [WatchColors.move, WatchColors.exercise, WatchColors.stand])
                        .frame(width: ring, height: ring)
                } else {
                    GoalRing(value: s.today / goal, over: s.today > goal, caption: "of \(Int(prefs.screenTimeGoal)) h")
                        .frame(width: ring, height: ring)
                }
                if !small { ViewThatFits(in: .vertical) {
                    if showType { tileText(s, goal: goal, withType: true) }
                    tileText(s, goal: goal, withType: false)
                } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The text column of the standard tile. With the type line it is tried first, and the
    /// plain column is used when there is no room, so the tile never grows or clips.
    private func tileText(_ s: ScreenTimeStats, goal: Double, withType: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
                    Text("SCREEN TIME").font(.system(size: 8, weight: .bold)).tracking(0.5)
                        .foregroundStyle(s.today > goal ? PKTint.orange : PKTint.blue)
                    Text(ScreenTimeStats.short(s.today)).font(.system(size: 20, weight: .semibold)).monospacedDigit()
                    if let usual = s.usualByNow, s.today >= 60 {
                        let d = s.today - usual
                        Text(abs(d) < 600 ? "About usual" : "\(ScreenTimeStats.short(abs(d))) \(d > 0 ? "more" : "less") than usual")
                            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                    }
                    if withType { TopTypeLine(types: s.todayTypes, total: s.today, size: 9.5) }
                    HStack(spacing: 6) {
                        ForEach(s.apps.prefix(3)) { app in
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) {
                                HStack(spacing: 2) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 14, height: 14)
                                    Text(ScreenTimeStats.short(app.seconds)).font(.system(size: 9, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(.primary.opacity(0.6)).lineLimit(1)
                                }
                                .help(usage.appNames[app.id].map(UsageStore.cleanName) ?? url.deletingPathExtension().lastPathComponent)
                            }
                        }
                    }
                    .padding(.top, 2)
        }
    }

    /// "1 h 25 min", "40 min".
    static func words(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    static func hm(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        return m >= 60 ? "\(m / 60):\(String(format: "%02d", m % 60))" : "\(m)m"
    }
}

/// watchOS's Smart Stack: the most relevant card first — what's playing, what's next on
/// the calendar, the app you usually open now, your rings — the rest a flick away.
struct SmartStackTile: View {
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var usage: UsageStore
    @EnvironmentObject var power: PowerModel
    @EnvironmentObject var time: TimeService
    @EnvironmentObject var prefs: Preferences

    @State private var drag: CGFloat = 0
    /// The card you left it on — kept across closing the island and relaunches.
    @AppStorage("smartStackCard") private var remembered: String = ""

    enum Card: String, Hashable { case media, event, suggestion, rings, battery, clock }

    /// Where the remembered card sits among the cards that are relevant right now.
    private var index: Int {
        cards.firstIndex { $0.rawValue == remembered } ?? 0
    }

    private func show(_ i: Int) {
        let list = cards
        guard !list.isEmpty else { return }
        remembered = list[(i % list.count + list.count) % list.count].rawValue
    }

    /// Ordered by relevance, the way the Smart Stack re-ranks itself.
    private var cards: [Card] {
        var list: [Card] = []
        if media.isPlaying { list.append(.media) }
        if let e = calendar.events.first, e.start.timeIntervalSinceNow < 2 * 3600 { list.append(.event) }
        if power.hasBattery, power.percentage <= 20 || power.isCharging { list.append(.battery) }
        if usage.suggestion != nil { list.append(.suggestion) }
        if media.hasTrack, !media.isPlaying { list.append(.media) }
        list.append(.rings)
        list.append(.clock)
        var seen = Set<Card>()
        return list.filter { seen.insert($0).inserted }
    }

    var body: some View {
        let cards = self.cards
        let current = cards[min(index, cards.count - 1)]
        HStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                // Only a sliver of the next card peeks out underneath, like the real stack.
                if cards.count > 1 {
                    // Tucked behind the card, 6 pt showing — one stack, not a separate bar.
                    // The card is translucent, so the back card is only drawn where it
                    // shows: a 7 pt lip under the front card's edge.
                    UnevenRoundedLip()
                        .fill(Color.primary.opacity(0.14))
                        .frame(height: 7)
                        .padding(.horizontal, 14)
                        .offset(y: 7)
                }
                card(current)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(nsColor: .windowBackgroundColor).opacity(0.55))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.08)))
                    )
                    .offset(y: drag)
                    .rotation3DEffect(.degrees(Double(drag) / 4), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                    .id(current)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
            }
            .padding(.bottom, 8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { drag = $0.translation.height * 0.4 }
                    .onEnded { g in
                        withAnimation(.island) {
                            if g.translation.height < -20 { show(index + 1) }
                            else if g.translation.height > 20 { show(index - 1) }
                            drag = 0
                        }
                    }
            )
            .onTapGesture { withAnimation(.island) { show(index + 1) } }
            .accessibilityAction(named: "Next widget") { withAnimation(.island) { show(index + 1) } }
            .accessibilityAction(named: "Previous widget") { withAnimation(.island) { show(index - 1) } }

            // The stack's position dots, vertical like watchOS.
            VStack(spacing: 4) {
                ForEach(cards.indices, id: \.self) { i in
                    Capsule()
                        .fill(Color.primary.opacity(i == min(index, cards.count - 1) ? 0.85 : 0.25))
                        .frame(width: 4, height: i == min(index, cards.count - 1) ? 10 : 4)
                }
            }
            .animation(.islandFast, value: index)
        }
    }

    @ViewBuilder
    private func card(_ c: Card) -> some View {
        switch c {
        case .media:
            VStack(alignment: .leading, spacing: 6) {
                header("music.note", "NOW PLAYING", .pink)
                HStack(spacing: 8) {
                    TrackArtwork(size: 40, radius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(media.shownTitle).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(media.shownArtist).font(.system(size: 10, weight: .medium)).foregroundStyle(.primary.opacity(0.6)).lineLimit(1)
                    }
                }
                .opensPlayer(media)
                HStack(spacing: 18) {
                    Button(action: media.previous) { Image(systemName: "backward.fill") }.accessibilityLabel("Previous track")
                    Button(action: media.playPause) { Image(systemName: media.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 15)) }.accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                    Button(action: media.next) { Image(systemName: "forward.fill") }.accessibilityLabel("Next track")
                }
                .buttonStyle(ScaleButtonStyle())
                .font(.system(size: 12, weight: .bold))
                .frame(maxWidth: .infinity)
            }
        case .event:
            if let e = calendar.events.first {
                VStack(alignment: .leading, spacing: 4) {
                    header("calendar", e.isNow ? "NOW" : "UP NEXT · \(PageFormat.until(e.start).uppercased())", IslandColors.red)
                    Text(e.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    HStack(spacing: 8) {
                        Text("\(e.start.formatted(date: .omitted, time: .shortened))\(e.location.map { " · \($0)" } ?? "")")
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color(hex: e.colorHex)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let url = e.joinURL {
                            Button { NSWorkspace.shared.open(url) } label: {
                                Label("Join", systemImage: "video.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 9).frame(height: 20).background(Capsule().fill(Color.green.gradient))
                            }
                            .buttonStyle(ScaleButtonStyle())
                        }
                    }
                }
            }
        case .suggestion:
            if let s = usage.suggestion {
                VStack(alignment: .leading, spacing: 6) {
                    header("sparkles", "SUGGESTED", .yellow)
                    Button { usage.launch(s) } label: {
                        HStack(spacing: 8) {
                            Image(nsImage: s.icon).resizable().frame(width: 34, height: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.name).font(.system(size: 13, weight: .semibold))
                                Text("You usually open it around now").font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.primary.opacity(0.55))
                            }
                        }
                    }
                    .buttonStyle(ScaleButtonStyle())
                }
            }
        case .rings:
            let v = RingValues.now(usage: usage, power: power, goalHours: prefs.screenTimeGoal)
            HStack(spacing: 10) {
                ActivityRings(values: [v.screen, v.day, v.battery], colors: [WatchColors.move, WatchColors.exercise, WatchColors.stand])
                    .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 2) {
                    header("circle.circle", "MAC RINGS", WatchColors.move)
                    Text(RingsTile.hm(v.screen * prefs.screenTimeGoal * 3600) + " screen").font(.system(size: 11, weight: .semibold)).foregroundStyle(WatchColors.move)
                    Text("\(Int(v.day * 100))% of the day").font(.system(size: 11, weight: .semibold)).foregroundStyle(WatchColors.exercise)
                }
            }
        case .battery:
            HStack(spacing: 10) {
                BatteryRing(level: Double(power.percentage) / 100, charging: power.isCharging, diameter: 50)
                VStack(alignment: .leading, spacing: 2) {
                    header("battery.75", "BATTERY", IslandColors.green)
                    Text("\(power.percentage)%").font(.system(size: 20, weight: .semibold))
                    Text(power.isCharging ? "Charging" : "Low").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(power.isCharging ? IslandColors.green : IslandColors.red)
                }
            }
        case .clock:
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(alignment: .leading, spacing: 2) {
                    header("clock", time.timeZone.identifier.split(separator: "/").last.map(String.init)?.uppercased() ?? "TIME", .orange)
                    Text(time.now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: time.timeZone))
                        .font(.system(size: 30, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(time.now, format: Date.FormatStyle(timeZone: time.timeZone).weekday(.wide).day().month())
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(IslandColors.red)
                }
            }
        }
    }

    private func header(_ symbol: String, _ title: String, _ tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(tint)
            .labelStyle(.titleAndIcon)
    }
}

/// The visible edge of the next card in a stack: flat on top (it tucks under the front
/// card), rounded underneath.
struct UnevenRoundedLip: Shape {
    func path(in r: CGRect) -> Path {
        let radius = min(r.height, 7)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: r.maxX - radius, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - radius), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
