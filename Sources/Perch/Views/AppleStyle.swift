import SwiftUI

/// Small drawn components in the visual language of Apple's own apps, shared by parts
/// and tiles so the island reads as one system.
enum IslandColors {
    static let green = Color(red: 0.20, green: 0.78, blue: 0.35)   // systemGreen
    static let red = Color(red: 1.0, green: 0.23, blue: 0.19)      // systemRed
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.0)
    static let orange = Color(red: 1.0, green: 0.58, blue: 0.0)
}

/// The status-bar battery: a rounded body with a nub, filled to the level, green while
/// charging and red when low, with a bolt over it on power.
struct BatteryGlyph: View {
    let level: Double
    let charging: Bool
    var width: CGFloat = 24

    var body: some View {
        let height = width * 0.48
        let fill: Color = charging ? IslandColors.green : (level <= 0.2 ? IslandColors.red : .primary)
        HStack(spacing: width * 0.04) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.32, style: .continuous)
                    .stroke(Color.primary.opacity(0.4), lineWidth: 1)
                RoundedRectangle(cornerRadius: height * 0.2, style: .continuous)
                    .fill(fill)
                    .frame(width: max((width * 0.9 - 4) * min(max(level, 0), 1), 2))
                    .padding(2)
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: height * 0.72, weight: .black))
                        .foregroundStyle(.primary)
                        .shadow(color: .black.opacity(0.5), radius: 0.5)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: width * 0.9, height: height)
            Capsule()
                .fill(Color.primary.opacity(0.4))
                .frame(width: width * 0.05, height: height * 0.36)
        }
        .frame(width: width, height: height)
    }
}

/// The Batteries widget ring.
struct BatteryRing: View {
    let level: Double
    let charging: Bool
    var symbol = "laptopcomputer"
    var diameter: CGFloat = 64

    var body: some View {
        let tint: Color = charging || level > 0.2 ? IslandColors.green : IslandColors.red
        ZStack {
            Circle().stroke(tint.opacity(0.22), lineWidth: diameter * 0.09)
            Circle()
                .trim(from: 0, to: min(max(level, 0.001), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: diameter * 0.09, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.island, value: level)
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.32, weight: .medium))
                .foregroundStyle(.primary)
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: diameter * 0.16, weight: .bold))
                    .foregroundStyle(tint)
                    .padding(diameter * 0.04)
                    .background(Circle().fill(.background))
                    .offset(y: -diameter * 0.5)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// The Clock app face: hour ticks, black hands, a sweeping red second hand.
struct AnalogClockFace: View {
    let date: Date
    let timeZone: TimeZone
    var showSeconds = true
    var showTicks = true

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let parts = Self.angles(date, timeZone)
            ZStack {
                Circle().fill(Color(white: 0.97))
                if showTicks {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule()
                            .fill(Color.black.opacity(i % 3 == 0 ? 0.85 : 0.35))
                            .frame(width: d * (i % 3 == 0 ? 0.035 : 0.022), height: d * 0.09)
                            .offset(y: -d * 0.4)
                            .rotationEffect(.degrees(Double(i) * 30))
                    }
                }
                hand(width: d * 0.06, length: d * 0.26, angle: parts.hour, color: .black)
                hand(width: d * 0.045, length: d * 0.38, angle: parts.minute, color: .black)
                if showSeconds {
                    hand(width: d * 0.018, length: d * 0.42, angle: parts.second, color: IslandColors.orange, tail: d * 0.08)
                }
                Circle().fill(showSeconds ? IslandColors.orange : .black).frame(width: d * 0.08, height: d * 0.08)
            }
            .frame(width: d, height: d)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func hand(width: CGFloat, length: CGFloat, angle: Angle, color: Color, tail: CGFloat = 0) -> some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: length + tail)
            .offset(y: -(length - tail) / 2)
            .rotationEffect(angle)
    }

    static func angles(_ date: Date, _ zone: TimeZone) -> (hour: Angle, minute: Angle, second: Angle) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9
        let m = Double(c.minute ?? 0) + s / 60
        let h = Double((c.hour ?? 0) % 12) + m / 60
        return (.degrees(h * 30), .degrees(m * 6), .degrees(s * 6))
    }
}

/// The Calendar app icon: weekday in red over the day number.
struct CalendarIcon: View {
    let date: Date
    let timeZone: TimeZone
    var size: CGFloat = 20

    var body: some View {
        VStack(spacing: -size * 0.04) {
            Text(date, format: Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated))
                .font(.system(size: size * 0.26, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(IslandColors.red)
            Text(date, format: Date.FormatStyle(timeZone: timeZone).day())
                .font(.system(size: size * 0.56, weight: .regular, design: .default))
                .foregroundStyle(Color.black)
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Color.white))
        .shadow(color: .black.opacity(0.25), radius: 0.5, y: 0.5)
    }
}
