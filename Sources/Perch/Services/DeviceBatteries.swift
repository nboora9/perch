import AppKit
import IOBluetooth

/// A device Perch knows the battery of, and when it last heard.
struct KnownDevice: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let symbol: String
    let batteries: [DeviceBattery]
    let updated: Date
}

/// Batteries beyond the Mac's own: connected AirPods and Magic accessories (read
/// directly), and the iPhone — which Apple doesn't share with Mac apps, so a small
/// Shortcut on the phone saves its level to iCloud Drive and Perch picks it up.
final class DeviceBatteries: ObservableObject {
    static let shared = DeviceBatteries()

    @Published private(set) var devices: [KnownDevice] = []
    /// A phone reported in (the controller shows it on the island).
    var onPhoneUpdate: (KnownDevice) -> Void = { _ in }

    static let shortcutName = "Perch Battery"
    /// Shortcuts' own iCloud Drive folder — where "Save File" lands without asking.
    static var inbox: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/Perch", isDirectory: true)
    }

    private var timer: Timer?
    private var phones: [String: KnownDevice] = [:]
    private var bluetooth: [KnownDevice] = []
    private var seenStamps: [String: Date] = [:]
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        readInbox(announce: false)
        refreshBluetooth()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.readInbox(announce: true)
            self?.refreshBluetooth()
        }
    }

    // MARK: iPhone via iCloud Drive

    /// Each file is "<name>;<percent>" (e.g. "iPhone;76"), written by the Perch Battery shortcut.
    private func readInbox(announce: Bool) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Self.inbox, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.pathExtension == "txt" {
            // iCloud may hold only a placeholder until asked for the file.
            try? fm.startDownloadingUbiquitousItem(at: file)
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ";")
            guard parts.count >= 2, let level = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else { continue }
            let percent = Int((level <= 1 ? level * 100 : level).rounded())
            let name = parts[0].isEmpty ? "iPhone" : parts[0]
            let stamp = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            let device = KnownDevice(name: name, symbol: name.lowercased().contains("ipad") ? "ipad" : "iphone",
                                     batteries: [DeviceBattery(label: "", percent: percent)], updated: stamp)
            let isNew = seenStamps[file.path].map { stamp > $0 } ?? false
            seenStamps[file.path] = stamp
            phones[name] = device
            if announce && isNew { onPhoneUpdate(device) }
        }
        publish()
    }

    // MARK: Bluetooth

    private func refreshBluetooth() {
        // IOBluetooth must not be first touched on the main thread (it can deadlock).
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            let found: [KnownDevice] = paired.filter { $0.isConnected() }.compactMap { d in
                let name = d.name ?? "Device"
                let batteries = DeviceService.batteries(of: d, name: name)
                guard !batteries.isEmpty else { return nil }
                return KnownDevice(name: name, symbol: DeviceService.symbolFor(name: name), batteries: batteries, updated: Date())
            }
            DispatchQueue.main.async {
                self?.bluetooth = found
                self?.publish()
            }
        }
    }

    private func publish() {
        // Phones heard from in the last 12 hours, plus whatever is connected now.
        let fresh = phones.values.filter { $0.updated.timeIntervalSinceNow > -12 * 3600 }.sorted { $0.name < $1.name }
        let all = fresh + bluetooth
        if all != devices { devices = all }
    }

    // MARK: the shortcut

    /// Builds and signs the "Perch Battery" shortcut and opens it, which adds it to
    /// Shortcuts — synced to the iPhone through iCloud. The phone then needs one
    /// automation (e.g. "When battery level changes" or "When charger connects") to run it.
    func installShortcut(completion: @escaping (String?) -> Void) {
        let level = UUID().uuidString, name = UUID().uuidString, text = UUID().uuidString
        let workflow: [String: Any] = [
            "WFWorkflowClientVersion": "2607.0.2",
            "WFWorkflowMinimumClientVersion": 900,
            "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": ["WFWorkflowIconStartColor": 4292093695, "WFWorkflowIconGlyphNumber": 61440],
            "WFWorkflowImportQuestions": [],
            "WFWorkflowTypes": [],
            "WFWorkflowInputContentItemClasses": [],
            "WFWorkflowOutputContentItemClasses": [],
            "WFWorkflowHasShortcutInputVariables": false,
            "WFWorkflowActions": [
                ["WFWorkflowActionIdentifier": "is.workflow.actions.getbatterylevel",
                 "WFWorkflowActionParameters": ["UUID": level]],
                ["WFWorkflowActionIdentifier": "is.workflow.actions.getdevicedetails",
                 "WFWorkflowActionParameters": ["UUID": name, "WFDeviceDetail": "Device Name"]],
                ["WFWorkflowActionIdentifier": "is.workflow.actions.gettext",
                 "WFWorkflowActionParameters": [
                    "UUID": text,
                    "WFTextActionText": ["WFSerializationType": "WFTextTokenString",
                                         "Value": ["string": "\u{FFFC};\u{FFFC}",
                                                   "attachmentsByRange": [
                                                    "{0, 1}": ["Type": "ActionOutput", "OutputUUID": name, "OutputName": "Device Details"],
                                                    "{2, 1}": ["Type": "ActionOutput", "OutputUUID": level, "OutputName": "Battery Level"]]]],
                 ]],
                ["WFWorkflowActionIdentifier": "is.workflow.actions.documentpicker.save",
                 "WFWorkflowActionParameters": [
                    "WFInput": ["WFSerializationType": "WFTextTokenAttachment",
                                "Value": ["Type": "ActionOutput", "OutputUUID": text, "OutputName": "Text"]],
                    "WFAskWhereToSave": false,
                    "WFSaveFileOverwrite": true,
                    "WFFileDestinationPath": "Perch/phone.txt",
                 ]],
            ],
        ]
        try? FileManager.default.createDirectory(at: Self.inbox, withIntermediateDirectories: true)
        DispatchQueue.global(qos: .userInitiated).async {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("perch-battery-shortcut", isDirectory: true)
            try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let unsigned = work.appendingPathComponent("unsigned.shortcut")
            let signed = work.appendingPathComponent("\(Self.shortcutName).shortcut")
            try? FileManager.default.removeItem(at: signed)
            do {
                try PropertyListSerialization.data(fromPropertyList: workflow, format: .binary, options: 0).write(to: unsigned)
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                p.arguments = ["sign", "--mode", "anyone", "--input", unsigned.path, "--output", signed.path]
                let pipe = Pipe()
                p.standardError = pipe
                p.standardOutput = pipe
                try p.run()
                p.waitUntilExit()
                let log = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: signed.path) else {
                    DispatchQueue.main.async { completion("Couldn't sign the shortcut: \(log.trimmingCharacters(in: .whitespacesAndNewlines))") }
                    return
                }
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(signed)
                    completion(nil)
                }
            } catch {
                DispatchQueue.main.async { completion(error.localizedDescription) }
            }
        }
    }
}

/// Today's activity from the iPhone / Apple Watch. A Mac can't read Health directly
/// (HealthKit reports no data on macOS), so a Shortcut on the iPhone writes today's
/// numbers to iCloud Drive › Shortcuts › Perch › health.txt as "key=value" lines:
/// steps, move, moveGoal, exercise, exerciseGoal, stand, standGoal, heart.
final class HealthSync: ObservableObject {
    static let shared = HealthSync()

    struct Today: Equatable {
        var steps: Int?
        var move: Double?, moveGoal: Double?
        var exercise: Double?, exerciseGoal: Double?
        var stand: Double?, standGoal: Double?
        var heart: Int?
        var updated: Date
    }

    @Published private(set) var today: Today?
    private var timer: Timer?

    static var file: URL { DeviceBatteries.inbox.appendingPathComponent("health.txt") }

    func start() {
        guard timer == nil else { return }
        read()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.read() }
        timer?.tolerance = 10
    }

    private func read() {
        try? FileManager.default.startDownloadingUbiquitousItem(at: Self.file)
        guard let text = try? String(contentsOf: Self.file, encoding: .utf8) else { return }
        var values: [String: Double] = [:]
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
            let kv = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, let v = Double(kv[1].replacingOccurrences(of: ",", with: ".")) { values[kv[0].lowercased()] = v }
        }
        let stamp = (try? Self.file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        // Yesterday's numbers aren't today's: ignore a stale file.
        guard Calendar.current.isDateInToday(stamp) else { if today != nil { today = nil }; return }
        let t = Today(steps: values["steps"].map(Int.init), move: values["move"], moveGoal: values["movegoal"],
                      exercise: values["exercise"], exerciseGoal: values["exercisegoal"],
                      stand: values["stand"], standGoal: values["standgoal"], heart: values["heart"].map(Int.init),
                      updated: stamp)
        if t != today { today = t }
    }
}
