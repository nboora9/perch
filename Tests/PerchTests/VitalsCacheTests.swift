import XCTest
@testable import Perch

final class VitalsCacheTests: XCTestCase {
    private func proc(_ pid: pid_t) -> VitalsProcessCaches.SystemProcess { (pid, "p\(pid)", 0.1, 1) }

    // AC-35: the system-process list is reused under 14 s and re-read when older.
    func test_AC35_systemListReusedUnder14sRereadAfter() {
        var c = VitalsProcessCaches()
        var reads = 0
        let t0 = Date(timeIntervalSince1970: 1_000)
        let read = { () -> [VitalsProcessCaches.SystemProcess] in reads += 1; return [self.proc(pid_t(reads))] }
        XCTAssertEqual(c.systemList(now: t0, maxAge: VitalsMonitor.systemListMaxAge, read: read).first?.pid, 1)
        XCTAssertEqual(c.systemList(now: t0.addingTimeInterval(5), maxAge: 14, read: read).first?.pid, 1)
        XCTAssertEqual(c.systemList(now: t0.addingTimeInterval(13.9), maxAge: 14, read: read).first?.pid, 1)
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(c.systemList(now: t0.addingTimeInterval(14.5), maxAge: 14, read: read).first?.pid, 2)
        XCTAssertEqual(reads, 2)
        // age counts from the last read, not the first
        _ = c.systemList(now: t0.addingTimeInterval(20), maxAge: 14, read: read)
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(VitalsMonitor.systemListMaxAge, 14)
    }

    // AC-36: a cached path is reused while the start time matches, re-read when it changed.
    func test_AC36_pathReReadWhenStartTimeChanges() {
        var c = VitalsProcessCaches()
        var reads = 0
        var current = "/old"
        let read = { (_: pid_t) -> String in reads += 1; return current }
        XCTAssertEqual(c.path(pid: 50, start: 100, read: read), "/old")
        XCTAssertEqual(c.path(pid: 50, start: 100, read: read), "/old")
        XCTAssertEqual(reads, 1)
        current = "/new"   // pid reused by a new process
        XCTAssertEqual(c.path(pid: 50, start: 200, read: read), "/new")
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(c.path(pid: 50, start: 200, read: read), "/new")
        XCTAssertEqual(reads, 2)
    }

    // AC-36: entries for ended processes are dropped.
    func test_AC36_endedProcessesDropped() {
        var c = VitalsProcessCaches()
        for pid: pid_t in [1, 2, 3] { _ = c.path(pid: pid, start: 1, read: { _ in "/p" }) }
        c.dropEnded(seen: [2])
        XCTAssertEqual(Set(c.paths.keys), [2])
    }
}
