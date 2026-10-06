import Testing
@testable import Perch

@Suite("Live Activities")
struct ActivityTests {
    @Test(arguments: ["film.mov.download", "setup.dmg.crdownload", "a.zip.part", "x.partial", "y.opdownload", "Z.PART"])
    func partialDownloadsAreRecognised(_ name: String) {
        #expect(ActivityCenter.isPartial(name))
    }

    @Test(arguments: ["film.mov", "notes.download.txt", "partial.pdf"])
    func finishedFilesAreNot(_ name: String) {
        #expect(!ActivityCenter.isPartial(name))
    }

    @Test func finalNameDropsTheDownloadExtension() {
        #expect(ActivityCenter.finalName("film.mov.download") == "film.mov")
        #expect(ActivityCenter.finalName("setup.dmg.crdownload") == "setup.dmg")
        #expect(ActivityCenter.finalName("plain.txt") == "plain.txt")
    }

    @Test(arguments: [(0.0, "0:00"), (59.2, "1:00"), (75, "1:15"), (3600, "1:00:00"), (3725, "1:02:05"), (-5, "0:00")])
    func clockFormatsRemainingTime(_ seconds: Double, _ text: String) {
        #expect(ActivityCenter.clock(seconds) == text)
    }

    @Test func recordingOutranksEverythingElse() {
        let top = LiveActivity.Kind.allCases.max { $0.priority < $1.priority }
        #expect(top == .recording)
        #expect(Set(LiveActivity.Kind.allCases.map(\.priority)).count == LiveActivity.Kind.allCases.count)
    }
}

@Suite("Crash report detection")
struct ReportTests {
    @Test(arguments: ["Perch-2026-10-02-113741.ips", "Perch_2026-10-02-113741_Mac.hang", "Perch-2026-10-02.crash"])
    func perchReportsAreFound(_ name: String) {
        #expect(ReportService.isReport(name, executable: "Perch"))
    }

    @Test(arguments: ["Safari-2026-10-02.ips", "PerchHelper-2026.ips", "Perch-notes.txt", "perch-2026.ips"])
    func othersAreIgnored(_ name: String) {
        #expect(!ReportService.isReport(name, executable: "Perch"))
    }
}

@Suite("Quiet summary")
struct QuietSummaryTests {
    func alert(_ t: String) -> Transient { Transient(kind: .alert(symbol: "x", title: t, detail: nil, tint: .neutral)) }

    @Test func severalAlertsAreCounted() throws {
        let s = try #require(QuietWatch.summary(of: [alert("Charging"), alert("Do Not Disturb"), alert("AirPods")], reason: .sharing))
        guard case .alert(_, let title, let detail, _) = s.kind else { Issue.record("not an alert"); return }
        #expect(title == "3 alerts while you were sharing")
        #expect(detail == "AirPods")
    }

    @Test func oneAlertIsNamed() throws {
        let s = try #require(QuietWatch.summary(of: [alert("Do Not Disturb")], reason: .fullScreen))
        guard case .alert(_, let title, let detail, _) = s.kind else { Issue.record("not an alert"); return }
        #expect(title == "Do Not Disturb")
        #expect(detail == "while in full screen")
    }

    @Test func levelsAloneMakeNoSummary() {
        #expect(QuietWatch.summary(of: [Transient(kind: .volume(0.4, muted: false))], reason: .sharing) == nil)
    }
}
