import SwiftUI
import AppKit

// The Page Kit: the parts the Vitals page is made of, shared so every full page reads
// the same way: a header that says the state in words, rows that rank what matters, a
// quiet strip of facts, and the action beside the problem. Sizes and weights match Vitals.

enum PKTint {
    static let green = Color(red: 0.30, green: 0.85, blue: 0.39)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.20)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let blue = Color(red: 0.24, green: 0.56, blue: 1.0)
    static let purple = Color(red: 0.75, green: 0.35, blue: 0.95)
    static let teal = Color(red: 0.35, green: 0.78, blue: 0.98)
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.0)
    static let grey = Color(white: 0.55)
}

/// The page's first line: a symbol, the state in words, one detail line, and optional
/// controls on the right (usually `PageTabs`).
struct PageHeader<Trailing: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    var detailTint: Color = .primary.opacity(0.5)
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 12, weight: .bold)).lineLimit(1)
                Text(detail).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(detailTint).lineLimit(1)
            }
            Spacer(minLength: 6)
            trailing()
        }
        .accessibilityElement(children: .contain)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(symbol: String, tint: Color, title: String, detail: String, detailTint: Color = .primary.opacity(0.5)) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail, detailTint: detailTint) { EmptyView() }
    }
}

/// A small segmented switch, as in Vitals' Energy / Memory / CPU.
struct PageTabs<T: Hashable>: View {
    let items: [T]
    let title: (T) -> String
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button { selection = item } label: {
                    Text(title(item)).font(.system(size: 10, weight: on ? .bold : .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(on ? Color.primary.opacity(0.18) : .clear))
                        .foregroundStyle(.primary.opacity(on ? 1 : 0.55))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

/// A coloured rounded square with a white symbol: the row icon for things that aren't apps.
struct PageIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(tint.gradient))
            .accessibilityHidden(true)
    }
}

/// A thin bar showing a share of something, as in Vitals' rows.
struct PageBar: View {
    let share: Double
    var tint: Color = PKTint.blue
    var width: CGFloat = 62

    var body: some View {
        Capsule().fill(Color.primary.opacity(0.1)).frame(width: width, height: 4)
            .overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: max(4, width * min(max(share, 0), 1)), height: 4)
            }
            .accessibilityHidden(true)
    }
}

/// One ranked line: icon, name, a status line, then an optional bar and value.
struct PageRow<Icon: View>: View {
    @ViewBuilder var icon: () -> Icon
    let title: String
    let subtitle: String
    var subtitleTint: Color = .primary.opacity(0.5)
    var share: Double? = nil
    var barTint: Color = PKTint.blue
    var value: String? = nil
    var valueTint: Color = .primary
    /// Fixed, so the bars of every row line up.
    var valueWidth: CGFloat = 64

    var body: some View {
        HStack(spacing: 8) {
            icon()
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 9.5, weight: .medium)).foregroundStyle(subtitleTint).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let share { PageBar(share: share, tint: barTint) }
            if let value {
                Text(value).font(.system(size: 11.5, weight: .bold)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(valueTint)
                    .frame(width: valueWidth, alignment: .trailing)
            }
        }
        .padding(.vertical, 2).padding(.horizontal, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A small caps label over a group, e.g. "QUICK ACTIONS".
struct PageLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 8.5, weight: .bold)).tracking(0.3)
            .foregroundStyle(.primary.opacity(0.45)).lineLimit(1)
    }
}

/// The action beside the problem: Open, Park, Resume.
struct PagePill: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = .primary.opacity(0.14)
    var text: Color = .primary
    var height: CGFloat = 22
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1)
            }
            .padding(.horizontal, 10).frame(height: height)
            .background(Capsule().fill(tint))
            .foregroundStyle(text)
            .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

/// Never just blank: what's missing, and the next useful thing to do.
struct PageEmpty: View {
    let symbol: String
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(.primary.opacity(0.35))
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.6))
            if let detail {
                Text(detail).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.primary.opacity(0.4))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

enum PageFormat {
    /// "3 min ago", "2 h ago", "yesterday".
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let s = max(now.timeIntervalSince(date), 0)
        if s < 60 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86_400 { return "\(Int(s / 3600)) h ago" }
        return Calendar.current.isDateInYesterday(date) ? "yesterday" : "\(Int(s / 86_400)) days ago"
    }

    /// "in 8 h", "in 25 min", "now".
    static func until(_ date: Date, now: Date = Date()) -> String {
        let s = date.timeIntervalSince(now)
        if s <= 60 { return "now" }
        if s < 3600 { return "in \(Int((s / 60).rounded())) min" }
        let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
        return m >= 10 && h < 3 ? "in \(h) h \(m) min" : "in \(h) h"
    }

    /// "1 day 20 h", "5 h 12 min".
    static func uptime(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        if s >= 86_400 { let d = s / 86_400; return "\(d) day\(d == 1 ? "" : "s") \(s % 86_400 / 3600) h" }
        return "\(s / 3600) h \(s % 3600 / 60) min"
    }
}
