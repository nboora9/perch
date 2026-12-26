import SwiftUI
import AppKit

extension AppType {
    /// Colour is never the only cue: every item also shows the name and symbol.
    /// No green or orange (they mean under and over the goal elsewhere) and no red.
    var tint: Color {
        switch self {
        case .work: PKTint.blue
        case .entertainment: PKTint.purple
        case .social: PKTint.yellow
        case .other: PKTint.grey
        }
    }
}

/// Which stretch of time a breakdown covers.
enum TypeScope {
    case today, week
    /// "today", "this week": after "Screen time by type, ".
    var spoken: String { self == .today ? "today" : "this week" }
    /// After "48 percent of ".
    var ofWords: String { self == .today ? "today" : "the week" }
}

/// The words the type views show and VoiceOver reads. Pure, so tests can check them.
enum AppTypeText {
    /// One legend item: "Work", "2 h 10", "48%".
    struct Item: Equatable, Identifiable {
        let type: AppType
        let minutes: Int
        let percent: Int
        var id: AppType { type }
        /// "2 h 10", "38 min", "under a minute".
        var time: String { minutes < 1 ? "under a minute" : ScreenTimeStats.short(Double(minutes) * 60) }
        var text: String { "\(type.title)  \(time) · \(percent)%" }
        /// "2 hours 10 minutes, 48 percent of today".
        func value(_ scope: TypeScope) -> String { "\(spoken(minutes)), \(percent) percent of \(scope.ofWords)" }
    }

    /// The types largest first, with minutes that add up to the whole minutes of `total`
    /// and shares that add up to 100.
    static func items(_ types: [ScreenTimeStats.TypeTime], total: Double) -> [Item] {
        let mins = ScreenTimeStats.split(types.map(\.seconds), into: Int(total / 60))
        let pct = ScreenTimeStats.split(types.map(\.seconds), into: 100)
        return types.indices.map { Item(type: types[$0].type, minutes: mins[$0], percent: pct[$0]) }
    }

    /// "2 hours 10 minutes", "1 hour", "38 minutes", "less than a minute".
    static func spoken(_ minutes: Int) -> String {
        if minutes < 1 { return "less than a minute" }
        let h = minutes / 60, m = minutes % 60
        let hours = h == 0 ? "" : h == 1 ? "1 hour" : "\(h) hours"
        let mins = m == 0 ? "" : m == 1 ? "1 minute" : "\(m) minutes"
        return [hours, mins].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The summary style's one line: "Most time: Work · 2 h 10". Nil with no use yet.
    static func topTypeLine(_ types: [ScreenTimeStats.TypeTime], total: Double) -> (type: AppType, text: String, spoken: String)? {
        guard total >= 60, let top = items(types, total: total).first else { return nil }
        return (top.type, "Most time: \(top.type.title) · \(top.time)", "Most time: \(top.type.title), \(spoken(top.minutes))")
    }

    /// "38% of today · most around 3 PM": the line under an app's name (the chip shows the type).
    static func rowSubtitle(share: Double, peakHour: Int) -> String {
        "\(Int((share * 100).rounded()))% of today · most around \(ScreenTimeStats.hourName(peakHour))"
    }

    /// "Automatic: Work (from the app)", "Automatic: Other".
    static func automaticTitle(_ auto: (type: AppType, source: AppTypeSource)) -> String {
        let words = auto.source.words
        return words.isEmpty ? "Automatic: \(auto.type.title)" : "Automatic: \(auto.type.title) (\(words))"
    }
}

/// Time per type: one thin bar, then a two-column legend, each item with its name and symbol.
struct TypeBreakdown: View {
    let types: [ScreenTimeStats.TypeTime]
    let total: Double
    let scope: TypeScope

    var body: some View {
        let items = AppTypeText.items(types, total: total)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let sum = max(types.reduce(0) { $0 + $1.seconds }, 1)
                let gap: CGFloat = 1
                let room = max(geo.size.width - gap * CGFloat(max(types.count - 1, 0)), 0)
                HStack(spacing: gap) {
                    ForEach(types) { t in
                        Rectangle().fill(t.type.tint).frame(width: room * t.seconds / sum)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 5)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { i in
                    HStack(spacing: 8) {
                        legend(items[i])
                        if i + 1 < items.count { legend(items[i + 1]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screen time by type, \(scope.spoken)")
    }

    private func legend(_ item: AppTypeText.Item) -> some View {
        HStack(spacing: 4) {
            Image(systemName: item.type.symbol).font(.system(size: 8, weight: .semibold))
                .foregroundStyle(item.type.tint).frame(width: 12)
            Text(item.type.title).font(.system(size: 9.5, weight: .semibold)).lineLimit(1).fixedSize()
            Text("\(item.time) · \(item.percent)%").font(.system(size: 9.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(.primary.opacity(0.55)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.type.title)
        .accessibilityValue(item.value(scope))
    }
}

/// The small capsule on an app's row: its type, and a way to change it.
struct TypeChip: View {
    let type: AppType
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 3) {
                Image(systemName: type.symbol).font(.system(size: 7.5, weight: .bold)).foregroundStyle(type.tint)
                Text(type.title).font(.system(size: 9, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 6.5, weight: .bold)).foregroundStyle(.primary.opacity(0.45))
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Change this app's type")
        .accessibilityLabel("Type: \(type.title)")
        .accessibilityHint("Changes this app's type")
        .accessibilityAction(named: "Change type", open)
    }
}

/// The menu behind the chip: the four types, then Automatic.
enum AppTypeMenu {
    /// Pure, for tests. A checkmark marks the user's choice, or Automatic when there is none.
    static func items(for id: String, overrides: [String: String], lookup: AppTypeLookup = .shared,
                      apply: @escaping (AppType?) -> Void) -> [PopMenu.Item] {
        let chosen = overrides[id].flatMap { AppType(rawValue: $0) }
        var items = AppType.allCases.map { t in PopMenu.Item(t.title, on: chosen == t) { apply(t) } }
        items.append(.separator)
        items.append(.init(AppTypeText.automaticTitle(lookup.automatic(id)), on: chosen == nil) { apply(nil) })
        return items
    }

    static func show(for id: String) {
        let prefs = Preferences.shared
        PopMenu.show(items(for: id, overrides: prefs.appTypeOverrides) { prefs.setAppType($0, for: id) })
    }
}

/// "Most time: Work · 2 h 10", with its symbol. One line, never wraps.
struct TopTypeLine: View {
    let types: [ScreenTimeStats.TypeTime]
    let total: Double
    var size: CGFloat = 10.5

    var body: some View {
        if let line = AppTypeText.topTypeLine(types, total: total) {
            HStack(spacing: 4) {
                Image(systemName: line.type.symbol).font(.system(size: size - 1.5, weight: .semibold)).foregroundStyle(line.type.tint)
                Text(line.text).font(.system(size: size, weight: .semibold)).foregroundStyle(.primary.opacity(0.6))
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(line.spoken)
        }
    }
}
