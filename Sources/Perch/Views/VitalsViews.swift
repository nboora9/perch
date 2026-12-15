import SwiftUI
import AppKit

private enum VTint {
    static let green = Color(red: 0.30, green: 0.85, blue: 0.39)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.20)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let blue = Color(red: 0.24, green: 0.56, blue: 1.0)
    static let purple = Color(red: 0.75, green: 0.35, blue: 0.95)
}

/// The Vitals page: what's eating memory, battery or CPU, ranked for the power source
/// you're on, and for each app its day, what closes with it, and a safe way out.
struct VitalsTile: View {
    static let size = CGSize(width: 452, height: 214)

    @ObservedObject private var m = VitalsMonitor.shared
    @EnvironmentObject var prefs: Preferences
    @State private var lens: VitalsLens?
    @State private var selected: String?

    private var activeLens: VitalsLens { lens ?? prefs.vitalsOpensOn.lens(onBattery: m.context.onBattery) }

    var body: some View {
        Group {
            if let id = selected, let app = m.apps.first(where: { $0.id == id }) {
                VitalsDetail(app: app, back: { selected = nil })
            } else {
                overview
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .onAppear { m.attach() }
        .onDisappear { m.detach(); selected = nil }
        .onReceive(m.$requestedLens.compactMap { $0 }) { l in lens = l; selected = nil; m.requestedLens = nil }
        .onReceive(m.$requestedApp.compactMap { $0 }) { name in
            selected = m.apps.first { $0.name == name || $0.id == name }?.id
            m.requestedApp = nil
        }
    }

    // MARK: overview

    private var overview: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            if activeLens == .memory { memoryStrip }
            let rows = Array(VitalsEngine.ranked(m.apps, by: activeLens).prefix(activeLens == .memory ? 4 : 5))
            if m.lastSample == nil {
                Spacer()
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                Spacer()
            } else if rows.isEmpty {
                Spacer()
                Text("Nothing heavy right now").font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                VStack(spacing: 4) {
                    ForEach(rows) { app in
                        Button { selected = app.id } label: { VitalsRow(app: app, lens: activeLens, top: rows.first, context: m.context, finding: finding(for: app), blocking: blocking(app)) }
                            .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: powerSymbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(powerTint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(powerTitle).font(.system(size: 12, weight: .bold)).lineLimit(1)
                Text(powerDetail).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(powerDetailTint).lineLimit(1)
            }
            Spacer(minLength: 6)
            HStack(spacing: 2) {
                ForEach(VitalsLens.allCases) { l in
                    Button { lens = l } label: {
                        Text(l.title).font(.system(size: 10, weight: l == activeLens ? .bold : .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(l == activeLens ? Color.primary.opacity(0.18) : .clear))
                            .foregroundStyle(.primary.opacity(l == activeLens ? 1 : 0.55))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
        }
    }

    private var memoryStrip: some View {
        let used = min(Double(m.context.pressure) / 2 * 0.6 + 0.25, 1)
        return HStack(spacing: 8) {
            Text("Pressure").foregroundStyle(.primary.opacity(0.5))
            Capsule().fill(Color.primary.opacity(0.12)).frame(width: 64, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(pressureTint).frame(width: 64 * used, height: 4) }
            Text(["Normal", "Elevated", "Critical"][min(m.context.pressure, 2)]).foregroundStyle(pressureTint)
            Spacer()
            Text("Swap \(VitalsEngine.bytes(m.swapUsed))").foregroundStyle(.primary.opacity(0.5))
            Text("Disk free \(VitalsEngine.bytes(m.diskFree))")
                .foregroundStyle(m.diskFree < 10_000_000_000 ? VTint.orange : .primary.opacity(0.5))
        }
        .font(.system(size: 9.5, weight: .semibold))
        .lineLimit(1)
    }

    private var pressureTint: Color { [VTint.green, VTint.orange, VTint.red][min(m.context.pressure, 2)] }

    private func finding(for app: VitalsApp) -> VitalsFinding? { m.findings.first { $0.appID == app.id } }
    private func blocking(_ app: VitalsApp) -> TimeInterval? { m.sleepBlockers.first { $0.name == app.name }?.seconds }

    // MARK: power header

    private var powerSymbol: String {
        let c = m.context
        if !c.hasBattery { return "powerplug.fill" }
        if !c.onBattery { return "bolt.fill" }
        return c.percent > 60 ? "battery.75" : c.percent > 30 ? "battery.50" : "battery.25"
    }
    private var powerTint: Color { m.context.onBattery ? (m.context.percent <= 20 ? VTint.red : VTint.orange) : VTint.green }
    private var powerTitle: String {
        let c = m.context
        if !c.hasBattery { return "On power" }
        return c.onBattery ? "On battery · \(c.percent)%" : "Plugged in · \(c.percent)%"
    }
    private var powerDetail: String {
        let c = m.context
        if c.onBattery {
            var parts: [String] = []
            if let left = c.minutesLeft { parts.append("\(VitalsEngine.format(Double(left) * 60)) left") }
            if let w = c.systemWatts { parts.append(String(format: "drawing %.1f W", w)) }
            if c.lowPowerMode { parts.append("Low Power Mode") }
            return parts.isEmpty ? "Ranked by battery cost" : parts.joined(separator: " · ")
        }
        switch c.thermal {
        // The state of the Mac; the picker beside it already says how the list is ranked.
        case .serious, .critical: return "Running hot · macOS is slowing things down"
        case .fair: return "Running warm"
        default: return "Running cool"
        }
    }
    private var powerDetailTint: Color {
        if m.context.onBattery { return VTint.orange }
        return m.context.thermal == .serious || m.context.thermal == .critical ? VTint.red : .primary.opacity(0.5)
    }
}

// MARK: - A row

private struct VitalsRow: View {
    let app: VitalsApp
    let lens: VitalsLens
    let top: VitalsApp?
    let context: PowerContext
    let finding: VitalsFinding?
    let blocking: TimeInterval?

    var body: some View {
        HStack(spacing: 8) {
            VitalsIcon(app: app, size: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 9.5, weight: .medium)).foregroundStyle(subtitleTint).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Capsule().fill(Color.primary.opacity(0.1)).frame(width: 62, height: 4)
                .overlay(alignment: .leading) { Capsule().fill(barTint).frame(width: max(4, 62 * share), height: 4) }
            Text(value).font(.system(size: 11.5, weight: .bold)).monospacedDigit().lineLimit(1)
                .foregroundStyle(lens == .energy && context.onBattery ? VTint.orange : .primary)
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.vertical, 2).padding(.horizontal, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows its history and what closes with it")
    }

    private var share: Double {
        guard let top else { return 0 }
        switch lens {
        case .memory: return top.memory > 0 ? app.memory / top.memory : 0
        case .cpu: return top.cpu > 0 ? app.cpu / top.cpu : 0
        case .energy: return top.estimatedWatts > 0 ? app.estimatedWatts / top.estimatedWatts : 0
        }
    }

    private var value: String {
        switch lens {
        case .memory: return VitalsEngine.bytes(app.memory)
        case .cpu: return "\(Int((app.cpu * 100).rounded()))%"
        case .energy:
            if let gain = VitalsEngine.minutesGained(appWatts: app.estimatedWatts, context: context), gain >= 1 {
                return "−\(Int(gain.rounded())) min"
            }
            return String(format: "%.1f W", app.estimatedWatts)
        }
    }

    private var subtitle: String {
        if let f = finding { return f.detail }
        if let b = blocking { return "keeping your Mac awake · \(VitalsEngine.format(b))" }
        if app.isSystem { return VitalsEngine.systemInfo(app.name)?.owner ?? "macOS" }
        if app.windowless { return "running with no windows" }
        let n = app.pids.count
        return n > 1 ? "\(n) processes" : (app.isFrontmost ? "in use" : "1 process")
    }

    private var subtitleTint: Color {
        if finding != nil || blocking != nil { return VTint.orange }
        return .primary.opacity(0.5)
    }

    private var barTint: Color { finding != nil ? VTint.orange : VTint.blue }
}

// MARK: - Detail

private struct VitalsDetail: View {
    let app: VitalsApp
    let back: () -> Void
    @ObservedObject private var m = VitalsMonitor.shared
    @EnvironmentObject var prefs: Preferences
    @State private var confirming: Action?
    @State private var status: String?

    enum Action { case quit, force, restart }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold)).frame(width: 20, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                VitalsIcon(app: app, size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.name).font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                    Text(summary).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(finding != nil ? VTint.orange : .primary.opacity(0.55)).lineLimit(1)
                }
                Spacer()
                if let f = finding {
                    Text(f.detector.title).font(.system(size: 9, weight: .bold)).foregroundStyle(VTint.orange)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(VTint.orange.opacity(0.18)))
                }
            }
            if app.isSystem { systemGuide } else { appBody }
        }
    }

    private var finding: VitalsFinding? { m.findings.first { $0.appID == app.id } }

    private var summary: String {
        var parts = [VitalsEngine.bytes(app.memory), "\(Int((app.cpu * 100).rounded()))% CPU"]
        if let usual = m.usualMemory(for: app.id), usual > 0 {
            let k = app.memory / usual
            parts.append(k >= 1.5 ? String(format: "%.1f× its usual", k) : "usual size")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: an app

    private var appBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            VitalsChart(points: m.history(for: app.id), usual: m.usualMemory(for: app.id))
                .frame(height: 46)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("CLOSES WITH \(app.name.uppercased())").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.primary.opacity(0.45)).lineLimit(1)
                    if app.helpers.isEmpty {
                        Text("Nothing else").font(.system(size: 10)).foregroundStyle(.primary.opacity(0.55))
                    }
                    ForEach(app.helpers.prefix(3), id: \.self) { h in
                        HStack {
                            Text(h.count > 1 ? "\(h.name) × \(h.count)" : h.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(VitalsEngine.bytes(h.memory)).foregroundStyle(.primary.opacity(0.5))
                        }
                        .font(.system(size: 10, weight: .medium))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text("IF YOU QUIT").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.primary.opacity(0.45))
                    Text("+\(VitalsEngine.bytes(app.memory)) memory").foregroundStyle(VTint.green)
                    if let gain = VitalsEngine.minutesGained(appWatts: app.estimatedWatts, context: m.context), gain >= 1 {
                        Text("about +\(Int(gain.rounded())) min battery").foregroundStyle(VTint.green)
                    }
                    Text("It asks about unsaved work").foregroundStyle(.primary.opacity(0.5))
                }
                .font(.system(size: 10, weight: .medium))
                .frame(width: 150, alignment: .leading)
            }
            Spacer(minLength: 0)
            actions
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let status {
            Text(status).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.7))
                .frame(maxWidth: .infinity, minHeight: 26)
        } else if app.mainPID == nil {
            Text("Part of another app: quit that app instead").font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.55)).frame(maxWidth: .infinity, minHeight: 26)
        } else if let confirming {
            HStack(spacing: 8) {
                Text(confirmText(confirming)).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
                Spacer()
                pill("Cancel", tint: .primary.opacity(0.14), text: .primary) { self.confirming = nil }
                pill(confirming == .restart ? "Restart" : (confirming == .force ? "Force Quit" : "Quit"), tint: VTint.red, text: .white) { perform(confirming) }
            }
        } else {
            HStack(spacing: 8) {
                if prefs.vitalsRestartFirst {
                    pill("Restart \(app.name)", tint: VTint.blue, text: .white) { confirming = .restart }
                }
                pill(quitTitle, tint: .primary.opacity(0.14), text: VTint.red) { confirming = .quit }
                if prefs.vitalsAllowForceQuit {
                    pill("Force Quit", tint: .primary.opacity(0.08), text: .primary.opacity(0.7)) { confirming = .force }
                }
            }
        }
    }

    private var quitTitle: String {
        let n = app.helpers.map(\.count).reduce(0, +)
        return n > 0 ? "Quit + \(n) helper\(n == 1 ? "" : "s")" : "Quit"
    }

    private func confirmText(_ a: Action) -> String {
        switch a {
        case .restart: return "Quit and reopen \(app.name)?"
        case .quit: return "Quit \(app.name) and its helpers?"
        case .force: return "Force quit? Unsaved work is lost."
        }
    }

    private func perform(_ a: Action) {
        confirming = nil
        switch a {
        case .restart:
            status = "Restarting \(app.name)…"
            m.restart(app) { ok in status = ok ? "\(app.name) restarted" : "\(app.name) is waiting for you (unsaved work?)" }
        case .quit:
            status = m.quit(app) == .quit ? "Asked \(app.name) to quit" : "\(app.name) didn't quit"
        case .force:
            status = m.quit(app, force: true) == .quit ? "\(app.name) was force quit" : "Couldn't force quit \(app.name)"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { back() }
    }

    private func pill(_ title: String, tint: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5, weight: .bold)).lineLimit(1)
                .padding(.horizontal, 12).frame(height: 26)
                .background(Capsule().fill(tint))
                .foregroundStyle(text)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: a macOS process

    private var systemGuide: some View {
        let info = VitalsEngine.systemInfo(app.name)
        return VStack(alignment: .leading, spacing: 5) {
            guideLine("WHAT IT IS", info?.whatItIs ?? "Part of macOS.")
            guideLine("WHY IT'S HIGH", info?.whyHigh ?? "macOS is doing background work.")
            guideLine("TRY", info?.tryThis ?? "Usually it settles on its own. Restarting the Mac clears a stuck one.")
            Spacer(minLength: 0)
            HStack {
                Text("Part of macOS · can't be quit from here").font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary.opacity(0.55))
                Spacer()
            }
        }
    }

    private func guideLine(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8.5, weight: .bold)).foregroundStyle(.primary.opacity(0.45))
            Text(text).font(.system(size: 10.5, weight: .medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Pieces

/// The day's memory as bars, amber above the app's usual size.
private struct VitalsChart: View {
    let points: [VitalsPoint]
    let usual: Double?

    var body: some View {
        GeometryReader { geo in
            let buckets = bucketed(max(Int(geo.size.width / 9), 8))
            let top = max(buckets.max() ?? 1, (usual ?? 0) * 1.1, 1)
            ZStack(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(buckets.indices, id: \.self) { i in
                        let v = buckets[i]
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(usual.map { v > $0 * 1.5 } == true ? VTint.orange : Color.primary.opacity(0.22))
                            .frame(height: max(2, geo.size.height * v / top))
                    }
                }
                if let usual, usual > 0 {
                    Rectangle().fill(Color.primary.opacity(0.35)).frame(height: 0.75)
                        .offset(y: -geo.size.height * usual / top)
                }
                if points.count < 2 {
                    Text("History builds up while Perch runs").font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.45)).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .accessibilityLabel("Memory today")
    }

    /// Averages the readings into `n` evenly spaced buckets (the last few hours or the whole day).
    private func bucketed(_ n: Int) -> [Double] {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return [] }
        let span = max(last.t.timeIntervalSince(first.t), 1)
        var sums = [Double](repeating: 0, count: n), counts = [Int](repeating: 0, count: n)
        for p in points {
            let i = min(Int(p.t.timeIntervalSince(first.t) / span * Double(n)), n - 1)
            sums[i] += p.memory; counts[i] += 1
        }
        var out: [Double] = []
        var lastValue = 0.0
        for i in 0..<n {
            if counts[i] > 0 { lastValue = sums[i] / Double(counts[i]) }
            out.append(lastValue)
        }
        return out
    }
}

/// The app's own icon; a gear for macOS processes.
struct VitalsIcon: View {
    let app: VitalsApp
    let size: CGFloat
    private static var cache: [String: NSImage] = [:]

    var body: some View {
        if app.id.hasSuffix(".app"), let img = Self.icon(app.id) {
            Image(nsImage: img).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: app.isSystem ? "gearshape.2.fill" : "terminal.fill")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.gray.opacity(0.45)))
        }
    }

    private static func icon(_ path: String) -> NSImage? {
        if let i = cache[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        cache[path] = i
        return i
    }
}
