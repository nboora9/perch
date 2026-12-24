import Foundation

// W-8 Feedback sender (REQ-6, 9, 12): what goes into a report, the 10 MB cap, and the zip.

enum FeedbackKind: String, CaseIterable, Codable {
    case bug, glitch, idea

    var title: String {
        switch self {
        case .bug: return "Bug"
        case .glitch: return "Glitch"
        case .idea: return "Idea"
        }
    }
}

/// The only facts about the Mac that a report may carry.
struct SystemInfo: Equatable {
    var perch: String
    var macOS: String
    /// The raw model code ("Mac16,12"). Goes into report.json only.
    var mac: String
    var chip: String = ""
    var memoryGB: Int = 0

    /// The Mac's family name from the built-in list, or "Mac".
    var macName: String { MacNames.name(for: mac) ?? "Mac" }

    /// "MacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)".
    var described: String {
        MacNames.describe(code: mac, chip: chip, memoryGB: memoryGB, macOS: macOS, perch: perch)
    }

    private static func sysctlString(_ name: String) -> String {
        var size = 0
        sysctlbyname(name, nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname(name, &buf, &size, nil, 0)
        return String(cString: buf)
    }

    static var current: SystemInfo {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return SystemInfo(
            perch: "\(UpdateService.currentVersion) (build \(UpdateService.currentBuild))",
            macOS: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)",
            mac: sysctlString("hw.model"),
            chip: sysctlString("machdep.cpu.brand_string"),
            memoryGB: Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded()))
    }
}

/// report.json. Optional keys are present only when they have something in them.
struct FeedbackReport: Codable, Equatable {
    var formatVersion = 2
    var type: FeedbackKind
    var text: String
    var perch: String
    var macOS: String
    var mac: String
    var sent: String
    var timeZone: String
    var macName: String
    var chip: String
    var memoryGB: Int
    var noticed: [String]
    var files: [String]? = nil
    var leftOut: [String]? = nil
}

struct BundleInputs {
    var kind: FeedbackKind
    var text: String
    var system: SystemInfo
    var picture: Data? = nil
    /// The activity log's entries (last 10 minutes). Errors in them feed "What Perch noticed"
    /// whether or not the log is ticked; the timeline and activity.log need `includeLog`.
    var entries: [LogEntry] = []
    var includeLog = false
    var sentAt: Date
    var timeZone: TimeZone
    var crashFiles: [URL] = []
}

struct BundlePlan: Equatable {
    var report: FeedbackReport
    var picture: Data?
    /// The timeline lines, joined: exactly what activity.log holds.
    var log: String?
    var crashFiles: [URL]
    /// Neutral names for `crashFiles` ("crash-1.ips"), used everywhere: the zip, report.txt,
    /// report.json, the email body and the preview. The real names can carry the Mac's name.
    var crashNames: [String] = []
    var leftOut: [String]
    /// Neutral names of ticked crash files left out for size: they still get a "What Perch noticed" line.
    var droppedCrashNames: [String] = []
    /// "What Perch noticed" lines for recorded errors ("08:41:02 · ..."); crash lines are added from `crashNames`.
    var errorLines: [String] = []
    var sentLine: String = ""
    var macLine: String = ""
    /// report.txt, the email body and the preview: one string.
    var readableText: String {
        ReportText.build(kind: report.type, text: report.text, sent: sentLine, noticed: report.noticed,
                         mac: macLine, timeline: log.map { $0.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) },
                         attached: report.files ?? [], leftOut: leftOut)
    }
}

enum FeedbackBundle {
    static func neutralName(_ index: Int, _ url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        return "crash-\(index + 1)" + (ext.isEmpty ? "" : "." + ext)
    }

    static let limit = 10_000_000
    static let headroom = 64 * 1024

    static func plan(_ inputs: BundleInputs, limit: Int = limit) -> BundlePlan {
        var leftOut: [String] = []
        // The text, the report and the picture are always kept.
        var used = inputs.text.utf8.count * 2 + 2_000 + (inputs.picture?.count ?? 0)
        let budget = limit - headroom

        // Crash file times (for the timeline: only files inside the 10-minute window).
        func info(_ u: URL) -> (size: Int, date: Date) {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return (v?.fileSize ?? 0, v?.contentModificationDate ?? .distantPast)
        }
        let sortedCrash = inputs.crashFiles.sorted(by: { info($0).date > info($1).date })
        let tz = inputs.timeZone

        var log: String? = nil
        if inputs.includeLog {
            var timed: [(Date, String)] = inputs.entries.map { ($0.time, ReportText.line($0, tz)) }
            for (i, url) in sortedCrash.enumerated() {
                let d = info(url).date
                let age = inputs.sentAt.timeIntervalSince(d)
                if age >= 0, age <= PerchLog.window {
                    timed.append((d, "\(ReportText.clock(d, tz)) · \(ReportText.crashSentence(neutralName(i, url)))"))
                }
            }
            let full = timed.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }
                .map(\.element.1).joined(separator: "\n")
            if !full.isEmpty {
                let room = max(0, budget - used)
                if full.utf8.count <= room {
                    log = full
                } else {
                    var lines = full.split(separator: "\n", omittingEmptySubsequences: false)
                    var size = full.utf8.count
                    while size > room, !lines.isEmpty {
                        size -= lines.removeFirst().utf8.count + 1
                    }
                    let kept = lines.joined(separator: "\n")
                    if kept.isEmpty || kept.utf8.count > room {
                        leftOut.append("activity log (too big)")
                    } else {
                        log = kept
                        leftOut.append("older log lines")
                    }
                }
            }
            used += log?.utf8.count ?? 0
        }

        // Crash files: newest first, whole files only (a cut-down .ips would be broken).
        var kept: [URL] = []
        var names: [String] = []
        var tooBig: [String] = []
        for (i, url) in sortedCrash.enumerated() {
            let size = info(url).size
            if used + size <= budget {
                kept.append(url)
                names.append(neutralName(i, url))
                used += size
            } else {
                leftOut.append("crash file \(neutralName(i, url)) (too big)")
                tooBig.append(neutralName(i, url))
            }
        }
        return assemble(inputs, picture: inputs.picture, log: log, crash: kept, names: names, tooBig: tooBig, leftOut: leftOut)
    }

    private static func assemble(_ i: BundleInputs, picture: Data?, log: String?, crash: [URL], names: [String], tooBig: [String], leftOut: [String]) -> BundlePlan {
        let errors = i.entries.filter(ReportText.isError).map { ReportText.line($0, i.timeZone) }
        let noticed = ReportText.noticed(errors: errors, crashNames: names, leftOutCrashNames: tooBig)
        var files: [String] = []
        if picture != nil { files.append("island.png") }
        if log != nil { files.append("activity.log") }
        files += names
        let s = i.system
        let report = FeedbackReport(
            type: i.kind, text: i.text, perch: s.perch, macOS: s.macOS, mac: s.mac,
            sent: ReportText.isoLocal(i.sentAt, i.timeZone), timeZone: i.timeZone.identifier,
            macName: s.macName, chip: s.chip, memoryGB: s.memoryGB, noticed: noticed,
            files: files.isEmpty ? nil : files, leftOut: leftOut.isEmpty ? nil : leftOut)
        return BundlePlan(report: report, picture: picture, log: log, crashFiles: crash, crashNames: names,
                          leftOut: leftOut, droppedCrashNames: tooBig, errorLines: errors,
                          sentLine: ReportText.sentLine(i.sentAt, i.timeZone), macLine: s.described)
    }

    static func stamp(at date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: date)
    }

    static func zipName(at date: Date) -> String { "Perch-feedback-\(stamp(at: date)).zip" }

    enum WriteError: Error { case zipFailed }

    /// Builds the zip inside `work` and returns its URL. Nothing outside `work` is touched.
    static func write(_ plan: BundlePlan, in work: URL, at date: Date) throws -> URL {
        var current = plan
        var zip = try build(current, in: work, at: date)
        // Guard: the real size is checked. Crash files go first, then the log.
        while size(of: zip) > limit {
            if !current.crashFiles.isEmpty {
                current = reduced(current, dropCrash: true)
            } else if current.log != nil {
                current = reduced(current, dropCrash: false)
            } else {
                break
            }
            try? FileManager.default.removeItem(at: zip)
            zip = try build(current, in: work, at: date)
        }
        return zip
    }

    private static func reduced(_ p: BundlePlan, dropCrash: Bool) -> BundlePlan {
        var leftOut = p.leftOut
        var crash = p.crashFiles, names = p.crashNames, log = p.log
        var dropped = p.droppedCrashNames
        if dropCrash {
            dropped += p.crashNames
            leftOut += p.crashNames.map { "crash file \($0) (too big)" }
            crash = []; names = []
        } else {
            leftOut.append("activity log (too big)")
            log = nil
        }
        var files: [String] = []
        if p.picture != nil { files.append("island.png") }
        if log != nil { files.append("activity.log") }
        files += names
        var r = p.report
        r.files = files.isEmpty ? nil : files
        r.leftOut = leftOut
        r.noticed = ReportText.noticed(errors: p.errorLines, crashNames: names, leftOutCrashNames: dropped)
        var out = p
        out.report = r; out.log = log; out.crashFiles = crash; out.crashNames = names; out.leftOut = leftOut; out.droppedCrashNames = dropped
        return out
    }

    private static func size(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private static func build(_ plan: BundlePlan, in work: URL, at date: Date) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "Perch-feedback-\(stamp(at: date))"
        let folder = work.appendingPathComponent(name)
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }

        try Data(plan.readableText.utf8).write(to: folder.appendingPathComponent("report.txt"))
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(plan.report).write(to: folder.appendingPathComponent("report.json"))
        if let picture = plan.picture { try picture.write(to: folder.appendingPathComponent("island.png")) }
        if let log = plan.log { try Data(log.utf8).write(to: folder.appendingPathComponent("activity.log")) }
        for (url, name) in zip(plan.crashFiles, plan.crashNames) {
            try fm.copyItem(at: url, to: folder.appendingPathComponent(name))
        }

        let zip = work.appendingPathComponent(zipName(at: date))
        try? fm.removeItem(at: zip)

        var coordError: NSError?
        var copyError: Error?
        var made = false
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordError) { tmp in
            do { try fm.copyItem(at: tmp, to: zip); made = true } catch { copyError = error }
        }
        if made, copyError == nil { return zip }

        // Fallback: fixed arguments only, never any user text.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw copyError ?? coordError ?? WriteError.zipFailed }
        return zip
    }
}
