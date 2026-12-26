import SwiftUI

/// "Today": the day at a glance. The date and time with the cities you keep a clock for;
/// a card for what's next, with Join when it's a call; a ring for every battery you
/// carry (the Mac, AirPods and accessories, the iPhone), like the Batteries widget; and
/// the quick actions, named.
struct TodayTile: View {
    static let size = CGSize(width: 440, height: 176)

    @EnvironmentObject var time: TimeService
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var power: PowerModel
    @EnvironmentObject var activity: ActivityCenter
    @EnvironmentObject var controls: ControlsModel
    @EnvironmentObject var bus: ActionBus
    /// The battery's health and cycles, read once when the page opens: they change over
    /// months, and the live system monitor (CPU, network, disk every 2 s) cost CPU for nothing.
    @State private var health: SystemMonitor.BatteryHealth?
    /// A block on the day timeline the user tapped; the card shows that event until tapped again.
    @State private var selectedID: String?
    @ObservedObject private var devices = DeviceBatteries.shared
    @ObservedObject private var vitals = VitalsMonitor.shared

    var body: some View {
        // The page shows hours and minutes, and "in 5 min": once a minute, on the minute.
        TimelineView(.everyMinute) { _ in
            let now = time.now
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    clock(now).frame(width: 178, alignment: .leading)
                    nextCard(now)
                }
                HStack(alignment: .bottom, spacing: 12) {
                    batteries
                    Spacer(minLength: 4)
                    actions
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .onAppear {
            DeviceBatteries.shared.start()
            if health == nil { health = SystemMonitor.readBattery() }
        }
    }

    // MARK: the time

    private func clock(_ now: Date) -> some View {
        let zone = time.timeZone
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(now, format: Date.FormatStyle(timeZone: zone).weekday(.wide)).foregroundStyle(IslandColors.red)
                Text(now, format: Date.FormatStyle(timeZone: zone).day().month(.wide)).foregroundStyle(.primary.opacity(0.85))
            }
            .font(.system(size: 11, weight: .bold)).lineLimit(1)
            Text(now.formatted(Date.FormatStyle(timeZone: zone).hour().minute()))
                .font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(cities(now)).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
                .lineLimit(1)
        }
    }

    /// Where you are, then up to two cities you keep a world clock for, with their time.
    private func cities(_ now: Date) -> String {
        let others = prefs.customWidgets.filter { $0.kind == .worldClock }.compactMap { TimeZone(identifier: $0.text) }
            .filter { $0.identifier != time.timeZone.identifier }.prefix(2)
            .map { "\(Self.cityName($0)) \(now.formatted(Date.FormatStyle(timeZone: $0).hour().minute()))" }
        return ([Self.cityName(time.timeZone)] + others).joined(separator: " · ")
    }

    static func cityName(_ zone: TimeZone) -> String {
        zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone.identifier
    }

    // MARK: what's next

    private func nextCard(_ now: Date) -> some View {
        let today = calendar.events.filter { !$0.isAllDay && $0.end > now && Calendar.current.isDate($0.start, inSameDayAs: now) }
            .sorted { $0.start < $1.start }
        let tomorrow = calendar.events.first { !$0.isAllDay && Calendar.current.isDateInTomorrow($0.start) }
        let timeline = TodayTimelineState.make(accessGranted: calendar.accessGranted, events: calendar.today, now: now,
                                               calendar: .current, joinAllowed: prefs.isOn(.meetings))
        let picked = selectedID.flatMap { id in calendar.today.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 3) {
            if !calendar.accessGranted {
                label("CALENDAR", PKTint.red)
                Text("See what's next").font(.system(size: 12.5, weight: .bold))
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
                } label: {
                    Text(TodayTimelineState.noAccessLine).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.primary.opacity(0.5))
                }
                .buttonStyle(.plain)
            } else if let next = picked ?? today.first {
                let tint = Color(hex: next.colorHex)
                let soon = next.isNow || next.start.timeIntervalSince(now) < 15 * 60
                let clock = Date.FormatStyle(timeZone: time.timeZone).hour().minute()
                label(picked != nil ? "\(next.start.formatted(clock).uppercased())"
                        : next.isNow ? "NOW · ENDS \(PageFormat.until(next.end, now: now).uppercased())" : "NEXT · \(PageFormat.until(next.start, now: now).uppercased())",
                      soon ? PKTint.orange : tint)
                Text(next.title).font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                Text("\(next.start.formatted(clock))–\(next.end.formatted(clock))\(next.location.map { " · \($0)" } ?? "")")
                    .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                HStack(spacing: 6) {
                    if let url = next.joinURL, picked != nil || soon || next.start.timeIntervalSince(now) < 60 * 60 {
                        PagePill(title: "Join", symbol: "video.fill", tint: PKTint.green, text: .white, height: 20) { NSWorkspace.shared.open(url) }
                    }
                    if picked != nil {
                        PagePill(title: "Next", symbol: "arrow.uturn.backward", tint: PKTint.orange, text: .white, height: 20) { selectedID = nil }
                    } else if case .ready(let model) = timeline, let free = model.freeText {
                        Text(free).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.45)).lineLimit(1)
                    }
                }
                .padding(.top, 1)
                if case .ready(let model) = timeline { strip(model) }
            } else {
                label("TODAY", PKTint.green)
                Text("Nothing else today").font(.system(size: 12.5, weight: .bold))
                Text(tomorrow.map { "Tomorrow: \($0.title) at \($0.start.formatted(Date.FormatStyle(timeZone: time.timeZone).hour().minute()))" }
                     ?? "Your calendar is clear")
                    .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.primary.opacity(0.55)).lineLimit(2)
                if case .ready(let model) = timeline { strip(model) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.07)))
        .accessibilityElement(children: .contain)
        .personal()
    }

    /// The day strip: tap a block to see that event; tap it again to go back to what's next.
    private func strip(_ model: DayTimelineModel) -> some View {
        DayTimelineStrip(model: model, selectedID: selectedID) { id in
            selectedID = selectedID == id ? nil : id
        }
        .padding(.top, 3)
    }

    private func label(_ text: String, _ tint: Color) -> some View {
        Text(text).font(.system(size: 8.5, weight: .bold)).tracking(0.3).foregroundStyle(tint).lineLimit(1)
    }

    // MARK: batteries

    private var batteries: some View {
        HStack(alignment: .top, spacing: 10) {
            if power.hasBattery {
                BatteryDot(symbol: power.isCharging ? "bolt.fill" : "laptopcomputer", percent: power.percentage,
                           name: macName, charging: power.isCharging,
                           help: macHelp)
            }
            ForEach(devices.devices.filter { !isPhone($0) }.prefix(2)) { d in
                let low = d.batteries.map(\.percent).min() ?? 0
                BatteryDot(symbol: d.symbol, percent: low, name: short(d.name), charging: false,
                           help: d.batteries.map { $0.label.isEmpty ? "\($0.percent)%" : "\($0.label) \($0.percent)%" }.joined(separator: " · "))
            }
            if let phone = devices.devices.first(where: isPhone), let pct = phone.batteries.first?.percent {
                BatteryDot(symbol: phone.symbol, percent: pct, name: "iPhone", charging: false,
                           help: "\(phone.name) · updated \(PageFormat.ago(phone.updated))")
            } else {
                Button { bus.openSettings(.phone) } label: {
                    VStack(spacing: 3) {
                        ZStack {
                            Circle().strokeBorder(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                            Image(systemName: "iphone").font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
                        }
                        .frame(width: 34, height: 34)
                        Text("Add iPhone").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(PKTint.blue)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                .help("Show your iPhone's battery here: one shortcut, in Settings › iPhone & Health")
            }
        }
    }

    private var macName: String {
        if power.isCharging { return power.percentage >= 100 ? "Charged" : "Charging" }
        if let left = vitals.context.minutesLeft, vitals.context.onBattery { return "\(VitalsEngine.format(Double(left) * 60))" }
        return "Mac"
    }

    private var macHelp: String {
        var parts = ["This Mac \(power.percentage)%"]
        if let h = health?.health { parts.append("battery holds \(Int((h * 100).rounded()))% of new") }
        if let c = health?.cycles { parts.append("\(c) cycles") }
        return parts.joined(separator: " · ")
    }

    private func isPhone(_ d: KnownDevice) -> Bool { d.symbol == "iphone" || d.symbol == "ipad" }
    private func short(_ name: String) -> String {
        name.replacingOccurrences(of: "’s", with: "'s").components(separatedBy: "'s ").last ?? name
    }

    // MARK: actions

    private var actions: some View {
        HStack(alignment: .top, spacing: 10) {
            // A plain button that opens a menu: SwiftUI's Menu would flatten the round label.
            Button { timerMenu() } label: {
                ActionDot(symbol: "timer", name: activity.hasTimer || activity.hasPomodoro ? "Timer on" : "Timer",
                          on: activity.hasTimer || activity.hasPomodoro, tint: .orange)
            }
            .buttonStyle(ScaleButtonStyle())
            .help("Start a timer or a Pomodoro")
            Button { controls.toggleAwake() } label: {
                ActionDot(symbol: "cup.and.saucer.fill", name: controls.awake ? "Awake" : "Stay awake", on: controls.awake, tint: PKTint.blue)
            }
            .buttonStyle(ScaleButtonStyle())
            .help(controls.awake ? "Keep Awake is on: click to let the Mac sleep" : "Keep the Mac awake")
            Button { bus.perform(.lockScreen) } label: { ActionDot(symbol: "lock.fill", name: "Lock", on: false, tint: PKTint.grey) }
                .buttonStyle(ScaleButtonStyle())
                .help("Lock the screen")
        }
    }
}

extension TodayTile {
    fileprivate func timerMenu() {
        var items: [PopMenu.Item] = [5, 10, 15, 25, 45, 60].map { m in .init("\(m) minutes") { activity.startTimer(minutes: Double(m)) } }
        items.append(.separator)
        items.append(.init("Pomodoro · \(Int(prefs.pomodoroFocusMinutes)) / \(Int(prefs.pomodoroBreakMinutes))") { activity.startPomodoro() })
        if activity.hasTimer { items.append(.separator); items.append(.init("Stop Timer") { activity.cancelTimer() }) }
        if activity.hasPomodoro { items.append(.init("End Pomodoro") { activity.stopPomodoro() }) }
        PopMenu.show(items)
    }
}

/// A menu opened from any button, at the pointer.
enum PopMenu {
    struct Item {
        let title: String
        let action: (() -> Void)?
        /// Shows a checkmark beside the item.
        var on = false
        init(_ title: String, on: Bool = false, action: @escaping () -> Void) { self.title = title; self.on = on; self.action = action }
        private init() { title = "-"; action = nil }
        static let separator = Item()
    }

    private final class Target: NSObject {
        let actions: [() -> Void]
        init(_ actions: [() -> Void]) { self.actions = actions }
        @objc func run(_ sender: NSMenuItem) { actions[sender.tag]() }
    }
    private static var target: Target?

    static func show(_ items: [Item]) {
        let menu = NSMenu()
        var actions: [() -> Void] = []
        for item in items {
            guard let action = item.action else { menu.addItem(.separator()); continue }
            let mi = NSMenuItem(title: item.title, action: #selector(Target.run(_:)), keyEquivalent: "")
            mi.tag = actions.count
            if item.on { mi.state = .on }
            actions.append(action)
            menu.addItem(mi)
        }
        let target = Target(actions)
        menu.items.filter { !$0.isSeparatorItem }.forEach { $0.target = target }
        Self.target = target
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// One device in the Batteries row: a ring filled to its charge, its symbol inside.
private struct BatteryDot: View {
    let symbol: String
    let percent: Int
    let name: String
    let charging: Bool
    let help: String

    var body: some View {
        let tint: Color = charging ? PKTint.green : percent <= 20 ? PKTint.red : percent <= 40 ? PKTint.yellow : PKTint.green
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(tint.opacity(0.22), lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(min(max(percent, 2), 100)) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 34, height: 34)
            Text("\(percent)%").font(.system(size: 10, weight: .bold)).monospacedDigit()
            Text(name).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.5)).lineLimit(1)
                .frame(maxWidth: 58)
        }
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(help), \(percent)%")
    }
}

/// A round quick action with its name under it.
struct ActionDot: View {
    let symbol: String
    let name: String
    let on: Bool
    let tint: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Color.white : Color.primary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.14))))
            Text(name).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.6)).lineLimit(1)
        }
        .frame(minWidth: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(on ? "On" : "Off")
    }
}
