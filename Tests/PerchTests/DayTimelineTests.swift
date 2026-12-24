import XCTest
import SwiftUI
import AppKit
@testable import Perch

final class DayTimelineTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private func at(_ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(timeZone: cal.timeZone, year: 2026, month: 3, day: 3, hour: h, minute: m))!
    }
    private func item(_ id: String, _ s: Date, _ e: Date, allDay: Bool = false, link: Bool = false) -> CalendarService.Item {
        CalendarService.Item(id: id, title: id, start: s, end: e, isAllDay: allDay, colorHex: "#FF0000", location: nil,
                             meetingURL: link ? URL(string: "https://zoom.us/j/1") : nil)
    }

    // AC-9
    func test_AC9_threeEventsGapsAndNow() {
        let ev = [item("a", at(9), at(10)), item("b", at(11), at(12), link: true), item("c", at(14), at(15))]
        let m = DayTimelineModel.build(events: ev, now: at(10, 30), calendar: cal, joinAllowed: true)!
        XCTAssertEqual(m.blocks.count, 3)
        XCTAssertTrue(m.nowX! > 0 && m.nowX! < 1)
        XCTAssertEqual(m.gaps.count, 2)
        XCTAssertEqual(m.blocks.map(\.hasJoin), [false, true, false])
        XCTAssertEqual(m.freeText, "Free 12:00–2:00")
        XCTAssertTrue(m.blocks[1].label.contains("has a call link"))
        XCTAssertEqual(m.blocks[1].label, "b, 11:00 to 12:00 PM, has a call link")
    }

    // AC-9
    func test_AC9_meetingsOffMeansNoJoin() {
        let ev = [item("b", at(11), at(12), link: true)]
        let m = DayTimelineModel.build(events: ev, now: at(9), calendar: cal, joinAllowed: false)!
        XCTAssertFalse(m.blocks[0].hasJoin)
        XCTAssertFalse(m.blocks[0].label.contains("call link"))
    }

    // AC-9
    func test_AC9_allDayExcludedAndEmpty() {
        let ev = [item("d", at(0), at(23, 59), allDay: true)]
        XCTAssertNil(DayTimelineModel.build(events: ev, now: at(9), calendar: cal, joinAllowed: true))
        XCTAssertEqual(TodayTimelineState.make(accessGranted: true, events: ev, now: at(9), calendar: cal, joinAllowed: true), .empty)
        let mixed = [item("d", at(0), at(23, 59), allDay: true), item("a", at(9), at(10))]
        XCTAssertEqual(DayTimelineModel.build(events: mixed, now: at(9), calendar: cal, joinAllowed: true)!.blocks.count, 1)
    }

    // AC-9
    func test_AC9_overlapUsesTwoLanes() {
        let ev = [item("a", at(9), at(11)), item("b", at(10), at(12)), item("c", at(10, 30), at(11, 30))]
        let m = DayTimelineModel.build(events: ev, now: at(9), calendar: cal, joinAllowed: true)!
        XCTAssertEqual(m.blocks.map(\.lane), [0, 1, 1])
        XCTAssertTrue(m.blocks[2].label.contains("overlaps"))
        XCTAssertFalse(m.blocks[1].label.contains("overlaps"))
    }

    // AC-9
    func test_AC9_noAccessState() {
        XCTAssertEqual(TodayTimelineState.make(accessGranted: false, events: [item("a", at(9), at(10))], now: at(9), calendar: cal, joinAllowed: true), .noAccess)
        XCTAssertEqual(TodayTimelineState.noAccessLine, "Allow Calendars to see your day")
    }

    // AC-9
    func test_AC9_windowRoundedAtLeastFourHours() {
        let m = DayTimelineModel.build(events: [item("a", at(9, 20), at(9, 50))], now: at(9, 30), calendar: cal, joinAllowed: true)!
        XCTAssertEqual(m.window.start, at(9))
        XCTAssertEqual(m.window.duration, 4 * 3600)
        let late = DayTimelineModel.build(events: [item("a", at(9), at(10))], now: at(16, 10), calendar: cal, joinAllowed: true)!
        XCTAssertEqual(late.window.start, at(9))
        XCTAssertEqual(late.window.end, at(17))
        XCTAssertEqual(late.nowX!, (7 * 3600 + 600) / (8 * 3600), accuracy: 1e-9)
    }

    // AC-9
    func test_AC9_smallGapsIgnored() {
        let ev = [item("a", at(9), at(10)), item("b", at(10, 10), at(11))]
        let m = DayTimelineModel.build(events: ev, now: at(9), calendar: cal, joinAllowed: true)!
        XCTAssertTrue(m.gaps.isEmpty)
        XCTAssertNil(m.freeText)
    }
}

final class DayTimelineColourTests: XCTestCase {
    private func rgb(_ c: Color, _ name: NSAppearance.Name) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        var out: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            let n = NSColor(c).usingColorSpace(.sRGB)!
            out = (n.redComponent, n.greenComponent, n.blueComponent, n.alphaComponent)
        }
        return out
    }

    // AC-2 / REQ-3: the track and the free gaps adapt, so they show in light and dark appearance.
    func test_AC2_trackAndGapAdaptToAppearance() {
        for c in [DayTimelineStrip.trackColour, DayTimelineStrip.gapColour] {
            let light = rgb(c, .aqua), dark = rgb(c, .darkAqua)
            XCTAssertNotEqual(light.0, dark.0, "must differ between light and dark")
            XCTAssertLessThan(light.0, 0.5, "dark ink on light")
            XCTAssertGreaterThan(dark.0, 0.5, "light ink on dark")
        }
    }
}
