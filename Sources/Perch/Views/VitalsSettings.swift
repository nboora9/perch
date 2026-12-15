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
    @State private var confirmClear = false

    var body: some View {
        Section {
            Toggle(isOn: $prefs.vitalsPage) {
                Text("Show the Vitals page")
                Text("A page in the island that shows which apps are using memory, battery and CPU, and for how long.")
            }
            Picker("Opens on", selection: $prefs.vitalsOpensOn) {
                ForEach(VitalsOpensOn.allCases) { Text($0 == .automatic ? "Automatic" : $0.title).tag($0) }
            }
        } header: {
            Text("Page")
        } footer: {
            Footnote("Automatic opens on Energy when you're on battery and on Memory when you're plugged in.")
        }

        Section {
            Picker("Alert when one app costs more than", selection: $prefs.vitalsBatteryCostLimit) {
                ForEach([10.0, 15, 20, 30], id: \.self) { Text("\(Int($0)) min an hour").tag($0) }
            }
            Toggle(isOn: $prefs.vitalsWarnSleepBlockers) {
                Text("Warn about apps keeping the Mac awake")
                Text("Shown when an app you're not using keeps the Mac from sleeping. It would drain with the lid shut.")
            }
            Picker("Suggest Low Power Mode below", selection: $prefs.vitalsLowPowerBelow) {
                Text("Never").tag(0)
                ForEach([10, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
            }
            Picker("Background checks", selection: $prefs.vitalsSamplingBattery) {
                ForEach(VitalsSampling.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("On battery")
        } footer: {
            Footnote("Battery cost is an estimate from each app's CPU time and wakeups against what the whole Mac is drawing; macOS doesn't give apps exact figures. Lighter checks every 2 minutes, Balanced every minute, Detailed every 30 seconds. Lighter uses the least battery.")
        }

        Section {
            Picker("Alert when one app uses more than", selection: $prefs.vitalsMemoryLimitGB) {
                Text("Automatic").tag(0.0)
                ForEach([1.0, 2, 4, 8, 16], id: \.self) { Text("\(Int($0)) GB").tag($0) }
            }
            Picker("Background checks", selection: $prefs.vitalsSamplingPower) {
                ForEach(VitalsSampling.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("On power")
        } footer: {
            Footnote("Automatic only speaks up when a big app is actually squeezing memory (memory pressure is up). Plenty of apps are big without slowing anything down.")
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
            Text("Detectors")
        } footer: {
            Footnote("Each detector starts at the level that suits an ordinary day of browsing, chat, calls and music. Calm waits longer and needs bigger numbers; Eager speaks up sooner. Unusual for that app and Stuck macOS jobs start at Calm, because new habits and macOS's own catch-up work look alarming but usually aren't.")
        }

        Section {
            Toggle("When I unplug: what will cost me", isOn: $prefs.vitalsMomentUnplug)
            Toggle("When I plug in: tell me if the charger can't keep up", isOn: $prefs.vitalsMomentCharger)
            Toggle("Low battery: the biggest drain, and Low Power Mode", isOn: $prefs.vitalsMomentLowBattery)
            Toggle("Morning report on overnight drain", isOn: $prefs.vitalsMomentMorning)
            Picker("Repeat an alert after", selection: $prefs.vitalsRepeatHours) {
                ForEach([1.0, 3, 6, 24], id: \.self) { Text($0 == 24 ? "a day" : "\(Int($0)) hour\($0 == 1 ? "" : "s")").tag($0) }
            }
        } header: {
            Text("Island moments")
        } footer: {
            Footnote("Vitals stays quiet during a Focus, in full screen and while you share your screen, unless the battery is about to run out.")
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
        } header: {
            Text("App rules")
        } footer: {
            Footnote("Expected to be heavy: never alert about its size or CPU. Watch closely: alert sooner than for other apps. May keep the Mac awake: calls, downloads or music players that are meant to.")
        }

        Section {
            Picker("Keep history for", selection: $prefs.vitalsHistoryDays) {
                ForEach([1, 3, 7, 14, 30], id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
            }
            Toggle("Offer Restart before Quit", isOn: $prefs.vitalsRestartFirst)
            Toggle(isOn: $prefs.vitalsAllowForceQuit) {
                Text("Allow Force Quit")
                Text("Always asks a second time. Unsaved work in that app is lost.")
            }
            Toggle(isOn: .constant(true)) {
                Text("Never offer to quit macOS processes")
                Text("Always on. macOS's own processes are explained, never quit.")
            }
            .disabled(true)
            HStack {
                Button("Restore Recommended") { prefs.restoreVitalsDefaults() }
                Spacer()
                Button("Clear History…", role: .destructive) { confirmClear = true }
            }
        } header: {
            Text("History & privacy")
        } footer: {
            Footnote("History stays on this Mac. Vitals never sends app names or usage anywhere.")
        }
        .confirmationDialog("Clear Vitals history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { VitalsMonitor.shared.clearHistory() }
        } message: {
            Text("Vitals forgets every app's usual size and starts learning again.")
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
