import Foundation
import EventKit
import Combine
import SwiftUI

/// Upcoming events for the calendar widget.
final class CalendarService: ObservableObject {

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let colorHex: String
        let location: String?
        /// A Zoom, Meet, Teams or Webex link found in the event, for a one-click Join.
        var meetingURL: URL? = nil

        var isNow: Bool { Date() >= start && Date() <= end }
        /// The link to offer as Join: only while the Meetings feature is on.
        var joinURL: URL? { Preferences.shared.isOn(.meetings) ? meetingURL : nil }
    }

    @Published private(set) var events: [Item] = []
    /// All of today's timed events from the start of the day (at most 40), for the day timeline.
    @Published private(set) var today: [Item] = []
    @Published private(set) var accessGranted = false
    /// Days of the current month that have at least one event.
    @Published private(set) var busyDays: Set<Int> = []

    private let store = EKEventStore()
    private var timer: Timer?

    func start() {
        requestAccess { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                self.accessGranted = granted
                guard granted else { return }
                self.reload()
                self.timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
                    self?.reload()
                }
                NotificationCenter.default.addObserver(
                    forName: .EKEventStoreChanged, object: self.store, queue: .main
                ) { [weak self] _ in self?.reload() }
            }
        }
    }

    func stop() { timer?.invalidate(); timer = nil }

    private func requestAccess(_ completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in completion(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in completion(granted) }
        }
    }

    func reload() {
        let calendar = Calendar.current
        let now = Date()
        let end = calendar.date(byAdding: .day, value: 7, to: now) ?? now
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600), end: end, calendars: nil)

        let matching: [EKEvent] = store.events(matching: predicate)
        let upcoming: [EKEvent] = matching.filter { event in
            !event.isAllDay || calendar.isDateInToday(event.startDate)
        }
        let sortedUpcoming: [EKEvent] = upcoming.sorted { $0.startDate < $1.startDate }
        let limited: [EKEvent] = Array(sortedUpcoming.prefix(12))

        events = limited.map(Self.makeItem)
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? end
        let dayPredicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
        let dayEvents: [EKEvent] = store.events(matching: dayPredicate)
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
        today = Array(dayEvents.prefix(40)).map(Self.makeItem)
        busyDays = Self.busyDays(in: store, calendar: calendar, reference: now)
    }

    private static func makeItem(from event: EKEvent) -> Item {
        var location: String? = event.location
        if location?.isEmpty == true { location = nil }

        return Item(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "Untitled",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            colorHex: hex(from: event.calendar?.cgColor),
            location: location,
            meetingURL: meetingLink(in: [event.url?.absoluteString, event.location, event.notes].compactMap { $0 })
        )
    }

    /// The first video-call link in these texts.
    static func meetingLink(in texts: [String]) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com", "whereby.com"]
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let url = match.url, let host = url.host?.lowercased(), hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return url
                }
            }
        }
        return nil
    }

    private static func busyDays(in store: EKEventStore, calendar: Calendar, reference: Date) -> Set<Int> {
        guard let monthRange = calendar.range(of: .day, in: .month, for: reference),
              let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: reference)),
              let monthEnd = calendar.date(byAdding: .day, value: monthRange.count, to: monthStart)
        else { return [] }
        let predicate = store.predicateForEvents(withStart: monthStart, end: monthEnd, calendars: nil)
        var days = Set<Int>()
        for event in store.events(matching: predicate) {
            days.insert(calendar.component(.day, from: event.startDate))
        }
        return days
    }

    private static func hex(from color: CGColor?) -> String {
        guard let color, let comps = color.components, comps.count >= 3 else { return "#8E8E93" }
        let r = Int(comps[0] * 255), g = Int(comps[1] * 255), b = Int(comps[2] * 255)
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r = Double((value & 0xFF0000) >> 16) / 255
        let g = Double((value & 0x00FF00) >> 8) / 255
        let b = Double(value & 0x0000FF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
