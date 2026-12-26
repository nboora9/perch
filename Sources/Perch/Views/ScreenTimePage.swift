import SwiftUI
import AppKit

/// Screen Time, as a page: how today compares with your usual, when in the day it went,
/// which apps took it, and the week behind it. Built from the Page Kit, like Vitals.
struct ScreenTimePage: View {
    static let size = CGSize(width: 480, height: 226)

    @EnvironmentObject var usage: UsageStore
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var power: PowerModel
    /// The tab you left it on, kept across closing the island.
    @AppStorage("screenTimeTab") private var tab: Tab = .today
    /// How much it shows: just the rings, a summary, or everything.
    @AppStorage(ScreenTimeStyle.key) private var style: ScreenTimeStyle = .summary

    enum Tab: String, Hashable { case today, week }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let lookup = AppTypeLookup.shared
            let overrides = prefs.appTypeOverrides
            let s = ScreenTimeStats.make(usage.appUsage, now: ctx.date, typeOf: { lookup.type(of: $0, overrides: overrides) })
            Group {
                switch style {
                case .rings: rings(s, now: ctx.date)
                case .summary: summary(s, now: ctx.date)
                case .detailed: detailed(s, now: ctx.date)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) { ScreenTimeStyleSwitch(style: $style).padding(.trailing, 2) }
            .animation(.islandFast, value: style)
        }
    }

    // MARK: rings (the least)

    private func rings(_ s: ScreenTimeStats, now: Date) -> some View {
        let v = RingValues.now(usage: usage, power: power, goalHours: prefs.screenTimeGoal)
        return HStack(spacing: 26) {
            ActivityRings(values: [v.screen, v.day, v.battery],
                          colors: [WatchColors.move, WatchColors.exercise, WatchColors.stand])
                .frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 12) {
                ringStat("SCREEN TIME", ScreenTimeStats.short(s.today), "of \(Int(prefs.screenTimeGoal)) h", WatchColors.move)
                ringStat("THE DAY", "\(Int(v.day * 100))%", "gone", WatchColors.exercise)
                ringStat("BATTERY", power.hasBattery ? "\(power.percentage)%" : "On power",
                         power.hasBattery ? (power.isCharging ? "charging" : "") : "", WatchColors.stand)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func ringStat(_ title: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 9, weight: .bold)).tracking(0.5).foregroundStyle(color)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.system(size: 22, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                Text(unit).font(.system(size: 11, weight: .semibold)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: summary (in between)

    private func summary(_ s: ScreenTimeStats, now: Date) -> some View {
        let over = s.today > goal
        return HStack(spacing: 22) {
            GoalRing(value: s.today / goal, over: over, caption: "of \(Int(prefs.screenTimeGoal)) h")
                .frame(width: 128, height: 128)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("SCREEN TIME TODAY").font(.system(size: 9, weight: .bold)).tracking(0.5)
                        .foregroundStyle(over ? PKTint.orange : PKTint.blue)
                    Text(ScreenTimeStats.short(s.today)).font(.system(size: 30, weight: .semibold)).monospacedDigit()
                    Text(header(s).detail).font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(over ? PKTint.orange : .primary.opacity(0.55)).lineLimit(1)
                    if prefs.learnFromUsage { TopTypeLine(types: s.todayTypes, total: s.today) }
                }
                HourChart(hourly: s.hourly, now: Calendar.current.component(.hour, from: now),
                          tint: over ? PKTint.orange : PKTint.blue)
                    .frame(height: 40)
                HStack(spacing: 12) {
                    ForEach(s.apps.prefix(3)) { app in
                        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
                        Button { if let url { NSWorkspace.shared.open(url) } } label: {
                            HStack(spacing: 4) {
                                AppIcon(url: url, size: 16)
                                Text(ScreenTimeStats.short(app.seconds)).font(.system(size: 10.5, weight: .semibold))
                                    .monospacedDigit().foregroundStyle(.primary.opacity(0.7)).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(usage.appNames[app.id].map(UsageStore.cleanName) ?? url?.deletingPathExtension().lastPathComponent ?? app.id)
                    }
                }
            }
            .frame(maxWidth: 250, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: detailed (everything)

    private func detailed(_ s: ScreenTimeStats, now: Date) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                let h = header(s)
                PageHeader(symbol: "hourglass", tint: h.tint, title: h.title, detail: h.detail, detailTint: h.detailTint) {
                    PageTabs(items: [Tab.today, .week], title: { $0 == .today ? "Today" : "Week" }, selection: $tab)
                }
                if !prefs.learnFromUsage {
                    off
                } else if tab == .today {
                    today(s, now: now)
                } else {
                    week(s)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
    }

    private var goal: Double { prefs.screenTimeGoal * 3600 }

    // MARK: header

    private func header(_ s: ScreenTimeStats) -> (title: String, detail: String, tint: Color, detailTint: Color) {
        let goalText = "goal \(Int(prefs.screenTimeGoal)) h"
        guard prefs.learnFromUsage else { return ("Screen Time", "Off: Perch isn't counting time in apps", PKTint.grey, .primary.opacity(0.5)) }
        guard s.today >= 60 else { return ("No screen time yet today", goalText, PKTint.blue, .primary.opacity(0.5)) }
        let title = "\(ScreenTimeStats.words(s.today)) today"
        if s.today > goal {
            return (title, "\(ScreenTimeStats.short(s.today - goal)) over your \(Int(prefs.screenTimeGoal)) h goal", PKTint.orange, PKTint.orange)
        }
        guard let usual = s.usualByNow else { return (title, goalText, PKTint.blue, .primary.opacity(0.5)) }
        let diff = s.today - usual
        let words: String
        if abs(diff) < 10 * 60 { words = "About your usual by now" }
        else if diff > 0 { words = "\(ScreenTimeStats.short(diff)) more than usual by now" }
        else { words = "\(ScreenTimeStats.short(-diff)) less than usual by now" }
        return (title, "\(words) · \(goalText)", PKTint.blue, .primary.opacity(0.5))
    }

    // MARK: today

    @ViewBuilder
    private func today(_ s: ScreenTimeStats, now: Date) -> some View {
        HStack(alignment: .center, spacing: 14) {
            GoalRing(value: s.today / goal, over: s.today > goal, caption: "of \(Int(prefs.screenTimeGoal)) h")
                .frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    PageLabel("By hour")
                    Spacer()
                    if let p = s.peakHour {
                        Text("Busiest \(ScreenTimeStats.hourName(p))").font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.primary.opacity(0.45))
                    }
                }
                HourChart(hourly: s.hourly, now: Calendar.current.component(.hour, from: now),
                          tint: s.today > goal ? PKTint.orange : PKTint.blue)
                    .frame(height: 40)
            }
        }
        .padding(.leading, 4)
        if s.today >= 60 {
            TypeBreakdown(types: s.todayTypes, total: s.today, scope: .today).padding(.leading, 4)
        }
        if s.apps.isEmpty {
            PageEmpty(symbol: "app.dashed", title: "No apps yet today",
                      detail: "Time in each app shows here as you use your Mac.")
        } else {
            VStack(spacing: 1) {
                ForEach(s.apps.prefix(2)) { app in appRow(app, of: s.today) }
            }
            .padding(.bottom, 12)
        }
    }

    private func appRow(_ app: ScreenTimeStats.App, of total: Double) -> some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
        let name = usage.appNames[app.id].map(UsageStore.cleanName)
            ?? url?.deletingPathExtension().lastPathComponent ?? app.id
        let share = total > 0 ? app.seconds / total : 0
        let subtitle = AppTypeText.rowSubtitle(share: share, peakHour: app.peakHour)
        return HStack(spacing: 4) {
            Button { if let url { NSWorkspace.shared.open(url) } } label: {
                PageRow(icon: { AppIcon(url: url) },
                        title: name,
                        subtitle: subtitle,
                        share: share, barTint: app.type.tint,
                        value: ScreenTimeStats.short(app.seconds))
            }
            .buttonStyle(.plain)
            .help("Open \(name)")
            TypeChip(type: app.type) { AppTypeMenu.show(for: app.id) }
        }
    }

    // MARK: week

    @ViewBuilder
    private func week(_ s: ScreenTimeStats) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                WeekChart(days: s.week, goal: goal)
                    .frame(maxWidth: .infinity)
                    .frame(height: s.weekTotal >= 60 ? 104 : 150)
                if s.weekTotal >= 60 { TypeBreakdown(types: s.weekTypes, total: s.weekTotal, scope: .week) }
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 9) {
                fact("Last 7 days", ScreenTimeStats.short(s.weekTotal))
                fact("Daily average", s.weekAverage.map(ScreenTimeStats.short) ?? "—")
                if let c = s.weekChange {
                    let pct = Int((abs(c) * 100).rounded())
                    fact("Vs the week before", pct == 0 ? "Same" : "\(c > 0 ? "↑" : "↓") \(pct)%",
                         tint: pct == 0 ? .primary : (c > 0 ? PKTint.orange : PKTint.green))
                }
                let over = s.week.filter { $0.seconds > goal }.count
                fact("Over your goal", over == 0 ? "No days" : over == 1 ? "1 day" : "\(over) days",
                     tint: over == 0 ? PKTint.green : .primary)
            }
            .frame(width: 128, alignment: .leading)
        }
        .padding(.leading, 4)
    }

    private func fact(_ title: String, _ value: String, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            PageLabel(title)
            Text(value).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(tint).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: off

    private var off: some View {
        VStack(spacing: 8) {
            PageEmpty(symbol: "hourglass", title: "Screen Time is off",
                      detail: "Perch counts time in each app on this Mac only. Nothing leaves it.")
                .frame(maxHeight: 110)
            PagePill(title: "Turn On", symbol: "power", tint: PKTint.blue, text: .white) { prefs.learnFromUsage = true }
        }
        .frame(maxWidth: .infinity)
    }
}

/// An app's own icon, or a placeholder when it's gone.
private struct AppIcon: View {
    let url: URL?
    var size: CGFloat = 22
    var body: some View {
        Group {
            if let url { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
            else { PageIcon(symbol: "app.dashed", tint: PKTint.grey, size: size) }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Today against the goal: one ring that keeps going round past it, the share in the middle.
struct GoalRing: View {
    let value: Double
    let over: Bool
    let caption: String

    var body: some View {
        ZStack {
            ActivityRings(values: [value], colors: [over ? PKTint.orange : PKTint.blue], lineFraction: 0.12)
            VStack(spacing: -1) {
                Text("\(Int((value * 100).rounded()))%").font(.system(size: 15, weight: .bold)).monospacedDigit()
                Text(caption).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screen time goal")
        .accessibilityValue("\(Int((value * 100).rounded())) percent, \(caption)")
    }
}

/// Today hour by hour: each bar is one hour, full height a whole hour in front of apps.
/// Hours still to come are faint stubs; the current hour is brightest.
struct HourChart: View {
    let hourly: [Double]
    let now: Int
    var tint: Color = PKTint.blue

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let gap: CGFloat = 2
                let w = (geo.size.width - gap * 23) / 24
                ZStack(alignment: .bottomLeading) {
                    // A faint line at a full hour, so the bars have a scale.
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                        .frame(maxHeight: .infinity, alignment: .top)
                    HStack(alignment: .bottom, spacing: gap) {
                        ForEach(0..<24, id: \.self) { h in
                            let v = h < hourly.count ? hourly[h] : 0
                            let future = h > now
                            RoundedRectangle(cornerRadius: min(w / 2, 2), style: .continuous)
                                .fill(future ? Color.primary.opacity(0.08)
                                      : tint.opacity(h == now ? 1 : (v > 0 ? 0.7 : 0.15)))
                                .frame(width: w, height: future ? 2 : max(2, geo.size.height * min(v / 3600, 1)))
                                .help("\(ScreenTimeStats.hourName(h)) · \(v < 60 ? "none" : ScreenTimeStats.short(v))")
                        }
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18], id: \.self) { h in
                    Text(h == 0 ? "12 AM" : h == 12 ? "12 PM" : "\(h % 12)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.system(size: 8, weight: .semibold)).foregroundStyle(.primary.opacity(0.4))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screen time by hour today")
        .accessibilityValue(summary)
    }

    private var summary: String {
        guard let p = hourly.indices.max(by: { hourly[$0] < hourly[$1] }), hourly[p] >= 60 else { return "None yet" }
        return "Busiest \(ScreenTimeStats.hourName(p)), \(ScreenTimeStats.short(hourly[p]))"
    }
}

/// The last seven days, today on the right, with the goal as a dashed line.
struct WeekChart: View {
    let days: [ScreenTimeStats.Day]
    let goal: Double

    var body: some View {
        let top = max(goal * 1.15, days.map(\.seconds).max() ?? 0, 3600)
        VStack(spacing: 4) {
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                            let isToday = i == days.count - 1
                            let over = d.seconds > goal
                            VStack(spacing: 3) {
                                Text(d.seconds < 60 ? "" : ScreenTimeStats.short(d.seconds))
                                    .font(.system(size: 8.5, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(.primary.opacity(isToday ? 0.9 : 0.5))
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill((over ? PKTint.orange : PKTint.blue).opacity(isToday ? 1 : 0.6))
                                    .frame(height: max(3, (h - 14) * d.seconds / top))
                            }
                            .frame(maxWidth: .infinity)
                            .help("\(d.date.formatted(.dateTime.weekday(.wide))) · \(ScreenTimeStats.words(d.seconds))")
                        }
                    }
                    // The goal.
                    Rectangle()
                        .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(Color.primary.opacity(0.3))
                        .frame(height: 1)
                        .offset(y: -(h - 14) * goal / top)
                }
                .frame(width: geo.size.width, height: h, alignment: .bottom)
            }
            HStack(spacing: 10) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    Text(i == days.count - 1 ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 8.5, weight: i == days.count - 1 ? .bold : .semibold))
                        .foregroundStyle(.primary.opacity(i == days.count - 1 ? 0.9 : 0.45))
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screen time, last seven days")
        .accessibilityValue(days.map { "\($0.date.formatted(.dateTime.weekday(.wide))) \(ScreenTimeStats.words($0.seconds))" }.joined(separator: ", "))
    }
}

/// How much the Screen Time widget shows.
enum ScreenTimeStyle: String, CaseIterable, Identifiable {
    case rings, summary, detailed
    static let key = "screenTimeStyle"
    var id: String { rawValue }
    var title: String {
        switch self { case .rings: return "Rings"; case .summary: return "Summary"; case .detailed: return "Detailed" }
    }
    var symbol: String {
        switch self { case .rings: return "circle.circle"; case .summary: return "chart.bar.fill"; case .detailed: return "list.bullet" }
    }
}

/// Three small buttons in the corner: Rings, Summary, Detailed. One click changes it.
struct ScreenTimeStyleSwitch: View {
    @Binding var style: ScreenTimeStyle

    var body: some View {
        HStack(spacing: 1) {
            ForEach(ScreenTimeStyle.allCases) { s in
                let on = s == style
                Button { style = s } label: {
                    Image(systemName: s.symbol)
                        .font(.system(size: 8.5, weight: .bold))
                        .frame(width: 20, height: 16)
                        .background(Capsule().fill(on ? Color.primary.opacity(0.18) : .clear))
                        .foregroundStyle(.primary.opacity(on ? 0.95 : 0.4))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(s.title)
                .accessibilityLabel("\(s.title) style")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}
