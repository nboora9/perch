import SwiftUI

/// What the Today page's timeline shows: the access line, an empty day, or the strip.
enum TodayTimelineState: Equatable {
    case noAccess
    case empty
    case ready(DayTimelineModel)

    static let noAccessLine = "Allow Calendars to see your day"

    static func make(accessGranted: Bool, events: [CalendarService.Item], now: Date,
                     calendar: Calendar, joinAllowed: Bool) -> TodayTimelineState {
        guard accessGranted else { return .noAccess }
        guard let model = DayTimelineModel.build(events: events, now: now, calendar: calendar, joinAllowed: joinAllowed) else { return .empty }
        return .ready(model)
    }
}

/// Pure layout of today's events on one strip. No views, no clock: everything comes in as arguments.
struct DayTimelineModel: Equatable {
    struct Block: Identifiable, Equatable {
        let id: String
        let title: String
        let x0: Double
        let x1: Double
        /// 0 or 1. A third overlapping event is drawn in lane 1 and mentioned in `label`.
        let lane: Int
        let hasJoin: Bool
        let colorHex: String
        /// Spoken text, e.g. "Design review, 2:00 to 3:00 PM, has a call link".
        let label: String
    }

    let window: DateInterval
    let blocks: [Block]
    let gaps: [DateInterval]
    let nowX: Double?
    /// The longest free gap, e.g. "Free 2:00–4:00"; nil when there is none.
    let freeText: String?

    static let minGap: TimeInterval = 15 * 60
    static let minWindow: TimeInterval = 4 * 3600

    static func build(events: [CalendarService.Item], now: Date, calendar: Calendar, joinAllowed: Bool) -> DayTimelineModel? {
        let timed = events.filter { !$0.isAllDay && $0.end > $0.start }.sorted { $0.start < $1.start }
        guard let first = timed.first else { return nil }

        let lo = min(first.start, now)
        let hi = max(timed.map(\.end).max() ?? now, now)
        let start = calendar.dateInterval(of: .hour, for: lo)?.start ?? lo
        var end = calendar.dateInterval(of: .hour, for: hi).map { $0.start == hi ? hi : $0.end } ?? hi
        if end.timeIntervalSince(start) < minWindow { end = start.addingTimeInterval(minWindow) }
        let window = DateInterval(start: start, end: end)
        let span = window.duration

        func x(_ d: Date) -> Double { min(1, max(0, d.timeIntervalSince(start) / span)) }

        let hm = DateFormatter()
        hm.calendar = calendar; hm.timeZone = calendar.timeZone; hm.dateFormat = "h:mm"
        let hma = DateFormatter()
        hma.calendar = calendar; hma.timeZone = calendar.timeZone; hma.dateFormat = "h:mm a"

        var laneEnds: [Date] = [.distantPast, .distantPast]
        var blocks: [Block] = []
        for e in timed {
            var lane = 0
            var extra = 0
            if e.start >= laneEnds[0] {
                lane = 0
            } else if e.start >= laneEnds[1] {
                lane = 1
            } else {
                lane = 1
                extra = 1
            }
            laneEnds[lane] = max(laneEnds[lane], e.end)
            let join = joinAllowed && e.meetingURL != nil
            var label = "\(e.title), \(hm.string(from: e.start)) to \(hma.string(from: e.end))"
            if join { label += ", has a call link" }
            if extra > 0 { label += ", overlaps other events" }
            blocks.append(Block(id: e.id, title: e.title, x0: x(e.start), x1: x(e.end), lane: lane,
                                hasJoin: join, colorHex: e.colorHex, label: label))
        }

        // Free gaps between merged busy spans, from now onward.
        var gaps: [DateInterval] = []
        var busyEnd = first.end
        func addGap(_ a: Date, _ b: Date) {
            let from = max(a, now)
            if b.timeIntervalSince(from) >= minGap { gaps.append(DateInterval(start: from, end: b)) }
        }
        for e in timed.dropFirst() {
            if e.start > busyEnd { addGap(busyEnd, e.start) }
            busyEnd = max(busyEnd, e.end)
        }

        var freeText: String?
        if let big = gaps.max(by: { $0.duration < $1.duration }) {
            freeText = "Free \(hm.string(from: big.start))–\(hm.string(from: big.end))"
        }
        return DayTimelineModel(window: window, blocks: blocks, gaps: gaps, nowX: x(now), freeText: freeText)
    }
}

/// One 14 pt strip: tappable event blocks, a now marker, hatching over free gaps.
struct DayTimelineStrip: View {
    let model: DayTimelineModel
    var selectedID: String? = nil
    var onSelect: (String) -> Void = { _ in }
    /// Adaptive, so the track and the free gaps show in light and dark appearance.
    static let trackColour = Color.primary.opacity(0.10)
    static let gapColour = Color.primary.opacity(0.22)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(DayTimelineStrip.trackColour)
                ForEach(Array(model.gaps.enumerated()), id: \.offset) { _, gap in
                    let x0 = gap.start.timeIntervalSince(model.window.start) / model.window.duration
                    let x1 = gap.end.timeIntervalSince(model.window.start) / model.window.duration
                    Rectangle()
                        .fill(DayTimelineStrip.gapColour)
                        .frame(width: max(2, w * (x1 - x0)), height: 4)
                        .offset(x: w * x0, y: 5)
                        .accessibilityHidden(true)
                }
                ForEach(model.blocks) { b in
                    Button { onSelect(b.id) } label: {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(hex: b.colorHex).opacity(selectedID == nil || selectedID == b.id ? 0.95 : 0.45))
                    }
                    .buttonStyle(.plain)
                    .frame(width: max(4, w * (b.x1 - b.x0)), height: 7)
                    .offset(x: w * b.x0, y: b.lane == 0 ? 0 : 7)
                    .accessibilityLabel(b.label)
                }
                if let nx = model.nowX {
                    Rectangle().fill(Color.red)
                        .frame(width: 1.5, height: 14)
                        .offset(x: w * nx)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 14)
    }
}
