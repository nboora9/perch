import SwiftUI
import AppKit

// Settings › Vitals. Everything here has a recommended default; nobody has to open it.

extension SettingsView {
    var vitalsPane: some View {
        VitalsSettingsPane()
    }
}

struct VitalsSettingsPane: View {
    @EnvironmentObject var prefs: Preferences
    @State private var confirmRestore = false

    var body: some View {
        // 1. The page.
        Section {
            Picker("Opens on", selection: $prefs.vitalsOpensOn) {
                ForEach(VitalsOpensOn.allCases) { Text($0.title).tag($0) }
            }
            .setting("Opens on")
        } header: {
            Text("Page")
        } footer: {
            Footnote("Automatic opens on Energy when you're on battery and on Memory when you're plugged in. Switch Vitals off, or let it interrupt you with ★ Important, in Features.")
        }

        // 2. When it speaks up: the thresholds, together.
        Section {
            Toggle(isOn: $prefs.vitalsWarnMemory) {
                Text("Warn before memory runs out")
                Text("Before macOS says it has run out of application memory, with the app using most.")
            }
            .setting("Warn before memory runs out")
            Picker(selection: $prefs.vitalsMemoryLimitGB) {
                Text("Automatic").tag(0.0)
                ForEach([1.0, 2, 4, 8, 16], id: \.self) { Text("\(Int($0)) GB").tag($0) }
            } label: { InfoLabel("Alert when one app uses more than") }
            .setting("Alert when one app uses more than")
            Picker(selection: $prefs.vitalsBatteryCostLimit) {
                ForEach([10.0, 15, 20, 30], id: \.self) { Text("\(Int($0)) min an hour").tag($0) }
            } label: { InfoLabel("Alert when one app costs more than") }
            .setting("Alert when one app costs more than")
            Toggle(isOn: $prefs.vitalsWarnHeat) {
                Text("Say when the Mac is hot")
                Text("Names the app heating it. kernel_task is only macOS cooling it down.")
            }
            .setting("Say when the Mac is hot")
            Toggle(isOn: $prefs.vitalsWarnSleepBlockers) {
                Text("Warn about apps keeping the Mac awake")
                Text("Shown when an app you're not using keeps the Mac from sleeping. It would drain with the lid shut.")
            }
            .setting("Warn about apps keeping the Mac awake")
            Picker("Repeat an alert after", selection: $prefs.vitalsRepeatHours) {
                ForEach([1.0, 3, 6, 24], id: \.self) { Text($0 == 24 ? "a day" : "\(Int($0)) hour\($0 == 1 ? "" : "s")").tag($0) }
            }
            .setting("Repeat an alert after")
        } header: {
            Text("Alerts")
        } footer: {
            Footnote("Click an alert to see that app and what you can do. Vitals stays quiet during a Focus, in full screen and while you share your screen, unless the battery is about to run out. Battery cost is an estimate; macOS doesn't give apps exact figures.")
        }

        // 3. Moments around power.
        Section {
            Toggle("When I unplug: what will cost me", isOn: $prefs.vitalsMomentUnplug)
            .setting("When I unplug: what will cost me")
            Toggle("When I plug in: tell me if the charger can't keep up", isOn: $prefs.vitalsMomentCharger)
            .setting("When I plug in: tell me if the charger can't keep up")
            Toggle("Low battery: the biggest drain, and Low Power Mode", isOn: $prefs.vitalsMomentLowBattery)
            .setting("Low battery: the biggest drain, and Low Power Mode")
            Picker("Suggest Low Power Mode below", selection: $prefs.vitalsLowPowerBelow) {
                Text("Never").tag(0)
                ForEach([10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
            }
            .setting("Suggest Low Power Mode below")
            Toggle(isOn: $prefs.vitalsMomentMorning) {
                Text("Morning report on overnight drain")
                Text("How much it lost while asleep, how often it woke, and why.")
            }
            .setting("Morning report on overnight drain")
        } header: {
            Text("Battery moments")
        }

        // 4. What it costs to run.
        Section {
            Picker(selection: $prefs.vitalsSamplingBattery) {
                ForEach(VitalsSampling.allCases) { Text($0.title).tag($0) }
            } label: { Text("On battery") }
            .pickerStyle(.segmented)
            .setting("Background checks")
            Picker(selection: $prefs.vitalsSamplingPower) {
                ForEach(VitalsSampling.allCases) { Text($0.title).tag($0) }
            } label: { Text("On power") }
            .pickerStyle(.segmented)
        } header: {
            InfoLabel("Background checks")
        } footer: {
            Footnote("How often Vitals looks at your apps while its page is closed. Open, it checks every 5 seconds.")
        }

        Section {
            ForEach(VitalsDetector.allCases) { detector in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(detector.title)
                        if prefs.vitalsSensitivity(detector) == detector.defaultSensitivity {
                            Text("Recommended").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker(detector.title, selection: Binding(
                            get: { prefs.vitalsSensitivity(detector) },
                            set: { prefs.vitalsSensitivity[detector.rawValue] = $0 == detector.defaultSensitivity ? nil : $0.rawValue }
                        )) {
                            ForEach(VitalsSensitivity.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 250)
                    }
                    Text(detector.explanation).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Detectors · advanced")
        } footer: {
            Footnote("Each detector starts at the level that suits an ordinary day of browsing, chat, calls and music. Calm waits longer and needs bigger numbers; Eager speaks up sooner. Unusual for that app and Stuck macOS jobs start at Calm, because new habits and macOS's own catch-up work look alarming but usually aren't.")
        }

        Section {
            if prefs.vitalsAppRules.isEmpty {
                Text("No rules yet. Mark apps that are meant to be heavy, like Xcode or Docker, so they never trigger an alert.")
                    .foregroundStyle(.secondary)
            }
            ForEach(prefs.vitalsAppRules.keys.sorted(), id: \.self) { key in
                HStack {
                    appLabel(key)
                    Spacer()
                    Picker(key, selection: Binding(
                        get: { VitalsAppRule(rawValue: prefs.vitalsAppRules[key] ?? "") ?? .expectedHeavy },
                        set: { prefs.vitalsAppRules[key] = $0.rawValue }
                    )) {
                        ForEach(VitalsAppRule.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 250)
                    Button(role: .destructive) { prefs.vitalsAppRules[key] = nil } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove rule for \(name(of: key))")
                }
            }
            Menu("Add App") {
                ForEach(runningApps, id: \.id) { app in
                    Button(app.name) { prefs.vitalsAppRules[app.id] = VitalsAppRule.expectedHeavy.rawValue }
                }
            }
            .fixedSize()
            .setting("Add App")
        } header: {
            Text("App rules")
        } footer: {
            Footnote("Expected to be heavy: never alert about its size or CPU. Watch closely: alert sooner than for other apps. May keep the Mac awake: calls, downloads or music players that are meant to.")
        }

        Section {
            Toggle("Offer Restart before Quit", isOn: $prefs.vitalsRestartFirst)
            .setting("Offer Restart before Quit")
            Toggle(isOn: $prefs.vitalsAllowForceQuit) {
                Text("Allow Force Quit")
                Text("Always asks a second time. Unsaved work in that app is lost.")
            }
            .setting("Allow Force Quit")
            Toggle(isOn: .constant(true)) {
                Text("Never offer to quit macOS processes")
                Text("Always on. macOS's own processes are explained, never quit.")
            }
            .disabled(true)
            .setting("Never offer to quit macOS processes")
        } header: {
            Text("Quitting apps")
        } footer: {
            Footnote("How long Vitals keeps its readings, and clearing them, is in Privacy & Data.")
        }

        Section {
            HStack {
                Spacer()
                Button("Restore Recommended Settings for Vitals…") { confirmRestore = true }
                .setting("Restore Recommended Settings for Vitals…")
            }
        }
        .confirmationDialog("Restore Vitals' recommended settings?", isPresented: $confirmRestore) {
            Button("Restore") { prefs.restoreVitalsDefaults() }
        } message: {
            Text("Every Vitals setting goes back to its recommended value. App rules and recorded readings are kept.")
        }
    }

    private var runningApps: [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { a in a.bundleIdentifier.map { (id: $0, name: a.localizedName ?? $0) } }
            .filter { prefs.vitalsAppRules[$0.id] == nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func name(of bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func appLabel(_ bundleID: String) -> some View {
        HStack(spacing: 8) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
            }
            Text(name(of: bundleID))
        }
    }
}
