import SwiftUI

// AI Agents on the island: a count while they work, a card when one finishes or needs you,
// and the list when you open it.

enum AgentStyle {
    /// Each wing of the island while agents have it to themselves: as wide as the right
    /// side's style needs (the island stays centred on the camera, so both match).
    static func takeoverWing(_ style: AgentWingStyle) -> CGFloat {
        switch style { case .bird: return 46; case .words: return 112; case .trail: return 76; case .timer: return 58; case .nothing: return 44 }
    }
    static let working = Color(hex: "BF5AF2")
    static let waiting = Color(hex: "FF9F0A")
    static let done = Color(red: 0.30, green: 0.85, blue: 0.39)
    static let failed = Color(red: 1.0, green: 0.27, blue: 0.23)

    static func color(_ s: AgentSession.State) -> Color {
        switch s { case .working: return working; case .waiting: return waiting; case .done: return done; case .failed: return failed }
    }
    static func symbol(_ s: AgentSession.State) -> String {
        switch s {
        case .working: return "circle.dotted"
        case .waiting: return "hand.raised.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        }
    }
    /// Card and list sizes, from the notch.
    static func cardSize(_ kind: AgentCard.Kind, notch: CGSize) -> CGSize {
        let top = max(notch.height, 32)
        let width = max(notch.width + 330, 520)
        // A question carries a header, up to two lines of text and where to answer.
        var extra: CGFloat = 54
        switch kind { case .approval: extra = 104; case .question, .result: extra = 80; default: break }
        return CGSize(width: width, height: top + extra)
    }
    static func listSize(rows: Int, notch: CGSize) -> CGSize {
        let top = max(notch.height, 32)
        return CGSize(width: max(notch.width + 310, 500), height: top + 14 + CGFloat(max(min(rows, 4), 1)) * 50 + 12)
    }
}

/// How often a waiting clock needs to update: every second for the first minute, then once a
/// minute, so a card left up for a long time doesn't wake Perch every second.
struct AgentElapsedSchedule: TimelineSchedule {
    let since: Date
    static func gap(elapsed: TimeInterval) -> TimeInterval { elapsed < 60 ? 1 : 60 }
    func entries(from start: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        sequence(first: start) { d in d.addingTimeInterval(Self.gap(elapsed: d.timeIntervalSince(since))) }
    }
}

/// A turning ring: something is being worked on.
/// Spins in Core Animation, so the turning happens in the window server: a repeating SwiftUI
/// animation would redraw the island every frame for as long as an agent works.
struct AgentSpinner: View {
    var color: Color = AgentStyle.working
    var size: CGFloat = 14

    var body: some View {
        SpinnerLayer(color: NSColor(color)).frame(width: size, height: size)
    }
}

private struct SpinnerLayer: NSViewRepresentable {
    let color: NSColor
    func makeNSView(context: Context) -> SpinnerNSView { SpinnerNSView() }
    func updateNSView(_ view: SpinnerNSView, context: Context) { view.color = color }
}

final class SpinnerNSView: NSView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    var color: NSColor = .white { didSet { if color != oldValue { needsLayout = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for l in [track, arc] {
            l.fillColor = nil
            l.lineWidth = 2.2
            l.lineCap = .round
            layer?.addSublayer(l)
        }
        arc.strokeEnd = 0.68
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let inset = bounds.insetBy(dx: 1.1, dy: 1.1)
        for l in [track, arc] {
            l.frame = bounds
            // Starts at the top and runs clockwise, like the old SwiftUI one.
            let path = CGMutablePath()
            path.addArc(center: CGPoint(x: inset.midX, y: inset.midY), radius: inset.width / 2,
                        startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
            l.path = path
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.strokeColor = color.withAlphaComponent(color.alphaComponent * 0.22).cgColor
            arc.strokeColor = color.cgColor
        }
        CATransaction.commit()
        spin()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        spin()
    }

    /// Frames a second the ring is drawn at.
    static let spinFrameRate: Float = 30

    private func spin() {
        guard window != nil, arc.animation(forKey: "spin") == nil,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0
        a.toValue = -2 * Double.pi
        a.duration = 1.1
        a.repeatCount = .infinity
        // A 14 pt ring reads the same at 30 frames a second; this keeps the window server from
        // drawing it at 60 or 120 (the main cost of a working agent at rest).
        a.preferredFrameRateRange = CAFrameRateRange(minimum: Self.spinFrameRate, maximum: Self.spinFrameRate, preferred: Self.spinFrameRate)
        a.isRemovedOnCompletion = false
        arc.add(a, forKey: "spin")
    }
}

/// The resting island while agents work: how many are working on the left, and on the right
/// how many wait for you (or have finished since you last looked).
struct AgentCompactView: View {
    @ObservedObject var agents = AgentCenter.shared
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        GeometryReader { geo in
            let wing = max((geo.size.width - state.notchSize.width) / 2 - 8, 0)
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    if agents.working > 0 {
                        AgentSpinner()
                        Text("\(agents.working)").font(.system(size: 12, weight: .bold).monospacedDigit())
                    } else {
                        Image(systemName: "sparkles").font(.system(size: 12, weight: .bold)).foregroundStyle(AgentStyle.working)
                    }
                }
                .frame(width: wing)
                Spacer(minLength: 0)
                right.frame(width: wing)
            }
            .foregroundStyle(.primary)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: max(state.notchSize.height, 32))
        .contentTransition(.numericText())
        .animation(.islandFast, value: agents.working)
        .animation(.islandFast, value: agents.waiting)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AgentCompactView.spoken(working: agents.working, waiting: agents.waiting, done: agents.unseenDone))
        .accessibilityValue(busiest.map { AgentStep.describe($0.step).word } ?? "")
    }

    /// The working session that stepped most recently: the one the right wing follows.
    private var busiest: AgentSession? {
        agents.ledger.sessions.filter { $0.state == .working }
            .max { ($0.stepAt ?? $0.since) < ($1.stepAt ?? $1.since) }
    }

    /// The right wing: something waiting for you comes first; while it works, what it's
    /// doing this moment and how long the turn has run; finished results last.
    @ViewBuilder private var right: some View {
        if agents.waiting > 0 {
            HStack(spacing: 4) {
                Image(systemName: "hand.raised.fill").font(.system(size: 11, weight: .bold))
                Text("\(agents.waiting)").font(.system(size: 12, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(AgentStyle.waiting)
        } else if let s = busiest {
            switch prefs.agentsWing {
            case .bird: AgentBird(session: s)
            case .words: AgentStepWords(session: s)
            case .trail: AgentStepTrail(session: s)
            case .timer: AgentTurnTimer(session: s)
            case .nothing: EmptyView()
            }
        } else if agents.unseenDone > 0 {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .bold))
                Text("\(agents.unseenDone)").font(.system(size: 12, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(AgentStyle.done)
        }
    }

    /// "0:42", "4:12", "1:02:33": how long a turn has run, in the card and the list.
    static func clock(_ t: TimeInterval) -> String {
        let s = max(Int(t), 0)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func spoken(working: Int, waiting: Int, done: Int) -> String {
        var parts: [String] = []
        if working > 0 { parts.append("\(working) agent\(working == 1 ? "" : "s") working") }
        if waiting > 0 { parts.append("\(waiting) waiting for you") }
        if done > 0 { parts.append("\(done) finished") }
        return parts.isEmpty ? "AI agents" : parts.joined(separator: ", ")
    }
}

/// One moment from an agent: what happened, in its words, and the one thing to do next.
struct AgentCardView: View {
    let card: AgentCard
    var onClose: () -> Void
    @ObservedObject var agents = AgentCenter.shared
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var prefs: Preferences

    private var session: AgentSession { agents.ledger.sessions.first { $0.id == card.session.id } ?? card.session }
    /// The request is still open, so the buttons still answer it.
    private var approval: AgentCenter.Approval? { agents.approval(card.approvalID) }
    /// Allow and Deny only while Perch can answer; otherwise one button to the app that asks.
    private var form: AgentCenter.CardForm { agents.cardForm(card) }

    /// What the card says when only the agent's own prompt can answer.
    static func waitingText(_ app: String) -> String { "Waiting for your OK in \(app)" }

    /// What a wait says, from the live wait only: title, header chip and where to answer.
    /// Permission or no wait keeps the old wording (no place line).
    static func waitWords(_ wait: AgentWait?, tool: String, app: String, canOpen: Bool = true) -> (title: String, header: String?, place: String?) {
        guard let wait else { return (waitingText(app), nil, nil) }
        // No known app (tmux, ssh, a script): say so in plain words.
        let place = canOpen ? "Answer in \(app)" : "Answer in your terminal"
        switch wait.kind {
        case .question:
            return (wait.text ?? "\(tool) has a question", wait.header, place + (wait.more > 0 ? " · +\(wait.more) more" : ""))
        case .plan: return ("A plan is waiting for your OK", nil, place)
        case .input: return (wait.text ?? "\(tool) needs your input", nil, place)
        case .idle: return ("Waiting for your next instruction", nil, place)
        case .permission: return (waitingText(app), nil, nil)
        }
    }

    /// The same, read aloud.
    static func waitSpoken(_ w: (title: String, header: String?, place: String?), tool: String) -> String {
        [w.header.map { "\(tool) asks: \($0)." }, w.title + ".", w.place.map { $0.replacingOccurrences(of: " · +", with: ". Plus ") + "." }]
            .compactMap { $0 }.joined(separator: " ")
    }

    static func resultSymbol(_ k: AgentNotice.Kind) -> String {
        k == .success ? "checkmark.circle.fill" : k == .failed ? "xmark.octagon.fill" : "arrow.triangle.branch"
    }
    static func resultTint(_ k: AgentNotice.Kind) -> Color {
        k == .success ? AgentStyle.done : k == .failed ? AgentStyle.failed : AgentStyle.waiting
    }
    static func resultLead(_ k: AgentNotice.Kind) -> String {
        k == .success ? "Done" : k == .failed ? "Failed" : "Needs your decision"
    }

    /// What a result card says: headline (type + title, else project, else tool), the one line,
    /// where to go when Perch cannot bring the app forward, and the spoken form.
    static func resultWords(_ n: AgentNotice, project: String, tool: String, app: String, canOpen: Bool)
        -> (headline: String, line: String?, place: String?, spoken: String) {
        let who = [n.title, project, tool].compactMap { $0 }.first { !$0.isEmpty } ?? tool
        let headline = "\(resultLead(n.kind)) · \(who)"
        let line: String? = {
            if let t = n.text, !t.isEmpty { return t }
            return n.kind == .needsDecision ? "A decision is needed" : nil
        }()
        let place: String? = canOpen ? nil : "Check your terminal"
        var parts = [headline + "."]
        if let line { parts.append(line + ".") }
        parts.append(canOpen ? "Open in \(app)." : "Check your terminal.")
        return (headline, line, place, parts.joined(separator: " "))
    }

    /// The notice as the ledger holds it now, else the kind alone.
    private func liveNotice(_ k: AgentNotice.Kind) -> AgentNotice {
        session.notice ?? card.session.notice ?? AgentNotice(kind: k, title: nil, text: nil, pending: false)
    }

    @ViewBuilder
    private func resultCard(_ k: AgentNotice.Kind) -> some View {
        let place: (app: String, canOpen: Bool) = { if case .goThere(let a, let c) = form { return (a, c) }; return ("", false) }()
        let app = place.app, canOpen = place.canOpen
        let n = liveNotice(k)
        // The type comes from the card; the words from the live notice when it is the same type.
        let words = Self.resultWords(n.kind == k ? n : AgentNotice(kind: k, title: nil, text: nil, pending: false),
                                     project: session.project, tool: session.tool.name, app: app, canOpen: canOpen)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(session.tool.name, systemImage: session.tool.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: session.tool.tintHex))
                    .lineLimit(1)
                Spacer(minLength: state.notchSize.width + 12)
            }
            .frame(height: max(state.notchSize.height, 32))
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: Self.resultSymbol(k))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Self.resultTint(k))
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(words.headline).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    if let line = words.line {
                        Text(line).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary.opacity(0.7))
                            .lineLimit(1).truncationMode(.tail)
                    }
                    if let where_ = words.place {
                        Text(where_).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary.opacity(0.7)).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if canOpen {
                    AgentPill(title: "Open", symbol: "arrow.up.forward") { openResult() }
                        .accessibilityLabel("Open \(app)")
                }
                AgentPill(title: nil, symbol: "xmark") { closeResult() }
                    .accessibilityLabel("Close")
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words.spoken)
    }

    private func openResult() {
        agents.goThere(session)
        agents.putAwayNotice(session.id)
        onClose()
    }
    private func closeResult() {
        agents.putAwayNotice(session.id)
        onClose()
    }

    /// The live wait words when this card is about a wait that says more than "waiting".
    private var wordsForWait: (title: String, header: String?, place: String?)? {
        guard card.kind == .question, let w = agents.ledger.sessions.first(where: { $0.id == card.session.id })?.wait, w.kind != .permission, case .goThere(let app, let canOpen) = form else { return nil }
        return Self.waitWords(w, tool: session.tool.name, app: app, canOpen: canOpen)
    }

    var body: some View {
        if case .result(let k) = card.kind { resultCard(k) } else { waitBody }
    }

    private var waitBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The camera row: the tool on the left, how long on the right.
            HStack {
                Label(session.tool.name, systemImage: session.tool.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(hex: session.tool.tintHex))
                    .lineLimit(1)
                Spacer(minLength: state.notchSize.width + 12)
                // Counts up while it waits. A finished card's text never changes, so it has no clock.
                clock
            }
            .frame(height: max(state.notchSize.height, 32))

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    if let w = wordsForWait {
                        if let h = w.header {
                            Text(h).font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.12)))
                                .lineLimit(1)
                        }
                        Text(w.title).font(.system(size: 13, weight: .semibold)).lineLimit(2).truncationMode(.tail)
                        if let place = w.place {
                            Text(place).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary.opacity(0.7)).lineLimit(1)
                        }
                    } else {
                    Text(headline).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    }
                    if wordsForWait != nil {
                        EmptyView()
                    } else if card.kind == .approval {
                        Text(approvalDetail)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .lineLimit(2).truncationMode(.middle)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.09)))
                            .padding(.top, 3)
                    } else if let line = session.line {
                        Text(line).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary.opacity(0.7))
                            .lineLimit(1).truncationMode(.tail)
                    }
                }
                if card.kind != .approval {
                    Spacer(minLength: 4)
                    buttons
                }
            }
            if card.kind == .approval {
                HStack(spacing: 8) {
                    Spacer()
                    buttons
                }
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(wordsForWait.map { Self.waitSpoken($0, tool: session.tool.name) }
                            ?? "\(headline). \(card.kind == .approval ? approvalDetail : (session.line ?? ""))")
    }

    @ViewBuilder
    private var buttons: some View {
        switch card.kind {
        case .approval, .question:
            if case .goThere(let app, let canOpen) = form {
                if canOpen {
                    AgentPill(title: "Open", symbol: "arrow.up.forward") { goThere() }
                        .accessibilityLabel("Open \(app)")
                } else if card.halts {
                    // Nothing to bring forward: just a way to put the card away.
                    AgentPill(title: nil, symbol: "xmark") { onClose() }
                        .accessibilityLabel("Close")
                }
            } else {
                answerButtons
            }
        default:
            AgentPill(title: "Open", symbol: "arrow.up.forward", fill: card.kind == .done ? AgentStyle.done : nil,
                      ink: card.kind == .done ? .black : nil) { open() }
            AgentPill(title: "Later", symbol: nil) { onClose() }
        }
    }

    @ViewBuilder
    private var answerButtons: some View {
        AgentPill(title: "Allow", symbol: "checkmark", fill: AgentStyle.done, ink: .black) { answer(true) }
            .keyboardShortcut(.return, modifiers: [])
        AgentPill(title: "Deny", symbol: "xmark") { answer(false) }
        AgentPill(title: "Open", symbol: "arrow.up.forward") { open() }
    }

    private func answer(_ allow: Bool) {
        // Only a sent answer closes the card; if the hook is gone it turns into the go-there form.
        guard let id = card.approvalID else { return }
        if agents.answer(id, allow: allow) == .sent { onClose() }
    }

    private func goThere() {
        agents.goThere(session)
        onClose()
    }

    private func open() {
        agents.open(session.id)
        onClose()
    }

    private var headline: String {
        let project = session.project.isEmpty ? "" : " · \(session.project)"
        switch card.kind {
        case .approval, .question:
            if case .goThere(let app, _) = form { return Self.waitingText(app) }
            return card.kind == .approval ? "\(session.tool.name) needs your approval\(project)" : "\(session.tool.name) needs you\(project)"
        case .done: return "\(session.tool.name) finished\(project)"
        case .failed: return "\(session.tool.name) stopped\(project)"
        case .result(let k): return Self.resultWords(AgentNotice(kind: k, title: nil, text: nil, pending: false), project: session.project, tool: session.tool.name, app: "", canOpen: true).headline
        }
    }

    private var approvalDetail: String {
        let detail = approval?.detail ?? session.line ?? ""
        let action = card.action ?? approval?.action ?? ""
        if action == "Bash" || detail.isEmpty { return detail.isEmpty ? action : "$ " + detail }
        return "\(action): \(detail)"
    }

    /// The clock text: "waiting 5 s" on a wait, "took 2 min" on a finished card.
    static func clockText(kind: AgentCard.Kind, since: Date, turnStarted: Date?, now: Date) -> String {
        switch kind {
        case .approval, .question: return "waiting \(agentDuration(now.timeIntervalSince(since)))"
        default:
            guard let start = turnStarted else { return "" }
            return "took \(agentDuration(since.timeIntervalSince(start)))"
        }
    }

    /// Everything the tick needs is read once here, so a tick only formats text: no ledger
    /// lookup, no reading of `self` inside the timeline.
    @ViewBuilder private var clock: some View {
        let s = session
        let kind = card.kind
        let since = s.since
        let turnStarted = s.turnStarted
        if kind == .approval || kind == .question {
            TimelineView(AgentElapsedSchedule(since: since)) { ctx in
                clockLabel(Self.clockText(kind: kind, since: since, turnStarted: turnStarted, now: ctx.date))
            }
        } else {
            clockLabel(Self.clockText(kind: kind, since: since, turnStarted: turnStarted, now: since))
        }
    }

    private func clockLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.primary.opacity(0.55))
            .lineLimit(1)
            .fixedSize()
    }

    private var symbol: String {
        switch card.kind {
        case .approval, .question: return "hand.raised.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .result(let k): return Self.resultSymbol(k)
        }
    }
    private var tint: Color {
        switch card.kind {
        case .approval, .question: return AgentStyle.waiting
        case .done: return AgentStyle.done
        case .failed: return AgentStyle.failed
        case .result(let k): return Self.resultTint(k)
        }
    }
}

/// Every agent, opened up: waiting first, then working, then what finished.
struct AgentsPanelView: View {
    @ObservedObject var agents = AgentCenter.shared
    @EnvironmentObject var state: IslandState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Agents", systemImage: "sparkles").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AgentStyle.working)
                Spacer(minLength: state.notchSize.width + 12)
                Text(summary).font(.system(size: 11, weight: .medium)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
            }
            .frame(height: max(state.notchSize.height, 32))

            if agents.ledger.sessions.isEmpty {
                Text("No agents running. Connect Claude Code or Codex in Settings › AI Agents.")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.6))
                    .frame(maxWidth: .infinity, minHeight: 50)
            } else {
                VStack(spacing: 6) {
                    ForEach(agents.ledger.ordered.prefix(4)) { s in row(s) }
                }
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 22)
        .foregroundStyle(.primary)
        .onDisappear { agents.markAllSeen() }
    }

    private var summary: String {
        AgentCompactView.spoken(working: agents.working, waiting: agents.waiting, done: 0).capitalizedFirst
    }

    private func row(_ s: AgentSession) -> some View {
        AgentRow(session: s) { withAnimation(.island) { state.mode = .collapsed } }
    }
}

/// One agent in a list: what state it's in and for how long, its last line (or the command it
/// wants to run), and its buttons.
struct AgentRow: View {
    let session: AgentSession
    /// After Open: the island closes.
    var opened: () -> Void = {}
    @ObservedObject var agents = AgentCenter.shared

    var body: some View {
        let s = session
        let approval = agents.approvals.first { $0.session == s.id }
        HStack(spacing: 10) {
            ZStack {
                if s.state == .working && s.notice?.pending != true { AgentSpinner(size: 16) } else {
                    Image(systemName: s.notice?.pending == true ? AgentStyle.symbol(.waiting) : AgentStyle.symbol(s.state)).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(s.notice?.pending == true ? AgentStyle.waiting : AgentStyle.color(s.state))
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    TimelineView(AgentElapsedSchedule(since: s.since)) { _ in
                        Text(Self.stateWords(s)).font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.5)).lineLimit(1)
                    }
                }
                Text(rowLine(s, approval: approval))
                    .font(.system(size: 11, weight: .medium, design: approval != nil ? .monospaced : .default))
                    .foregroundStyle(.primary.opacity(0.65)).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 6)
            if let approval, agents.canAnswer(approvalID: approval.id) {
                AgentPill(title: "Allow", symbol: nil, fill: AgentStyle.done, ink: .black) { agents.answer(approval.id, allow: true) }
                AgentPill(title: "Deny", symbol: nil) { agents.answer(approval.id, allow: false) }
            }
            AgentPill(title: nil, symbol: "arrow.up.forward") {
                agents.open(s.id)
                opened()
            }
            .accessibilityLabel("Open \(s.tool.name)")
        }
        .frame(height: 44)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(s.seen ? 0.05 : 0.09)))
        .contextMenu {
            Button("Open \(s.tool.name)") { agents.open(s.id); opened() }
            if s.state == .done || s.state == .failed { Button("Remove from List") { agents.remove(s.id) } }
        }
    }

    /// The command it wants to run while Perch can answer; "Waiting for your OK in <app>" when only
    /// the agent's own prompt can.
    private func rowLine(_ s: AgentSession, approval: AgentCenter.Approval?) -> String {
        if let approval, agents.canAnswer(approvalID: approval.id) {
            return approval.action == "Bash" ? "$ " + approval.detail : "\(approval.action): \(approval.detail)"
        }
        if s.notice?.pending == true {
            return "Needs your decision: " + (s.notice?.text ?? "a decision is needed")
        }
        if s.state == .waiting {
            let w = AgentCardView.waitWords(s.wait, tool: s.tool.name, app: agents.hostName(s), canOpen: agents.canOpen(s))
            return w.header.map { "\($0): \(w.title)" } ?? w.title
        }
        return s.line ?? (s.state == .working ? "Working…" : "")
    }

    static func stateWords(_ s: AgentSession) -> String {
        let t = agentDuration(Date().timeIntervalSince(s.since))
        switch s.state {
        case .working: return "working · \(agentDuration(Date().timeIntervalSince(s.turnStarted ?? s.since)))"
        case .waiting: return "waiting \(t)"
        case .done: return "done \(t) ago"
        case .failed: return "stopped \(t) ago"
        }
    }
}

/// The agents badge: sits beside music or anything else on the resting island, or anywhere
/// you place it. Waiting for you wins, then a finished result, then how many are working.
struct AgentsPart: View {
    @ObservedObject var agents = AgentCenter.shared

    var body: some View {
        HStack(spacing: 4) {
            if agents.waiting > 0 {
                Image(systemName: "hand.raised.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(AgentStyle.waiting)
                Text("\(agents.waiting)").font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundStyle(AgentStyle.waiting)
            } else if agents.unseenDone > 0 {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(AgentStyle.done)
                Text("\(agents.unseenDone)").font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundStyle(AgentStyle.done)
            } else if agents.working > 0 {
                AgentSpinner(size: 13)
                Text("\(agents.working)").font(.system(size: 12, weight: .bold).monospacedDigit())
            } else {
                Image(systemName: "sparkles").font(.system(size: 12, weight: .bold)).foregroundStyle(AgentStyle.working.opacity(0.6))
            }
        }
        .contentTransition(.numericText())
        .animation(.islandFast, value: agents.waiting)
        .animation(.islandFast, value: agents.working)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AgentCompactView.spoken(working: agents.working, waiting: agents.waiting, done: agents.unseenDone))
    }
}

/// The AI Agents page: every agent you run, as Vitals is for apps. Waiting for you first, then
/// working, then what finished, each with the one thing to do next.
struct AgentsTile: View {
    static let size = CGSize(width: 480, height: 226)

    @ObservedObject var agents = AgentCenter.shared
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var bus: ActionBus
    @State private var status: [AgentTool: AgentIntegrations.Status] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if agents.ledger.sessions.isEmpty {
                empty
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(agents.ledger.ordered) { s in
                            AgentRow(session: s) { withAnimation(.island) { state.mode = .collapsed } }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .foregroundStyle(.primary)
        .onAppear { for t in AgentTool.hooked { status[t] = AgentIntegrations.status(t) } }
        .onDisappear { agents.markAllSeen() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(hex: "D97757")))
            Text("AI Agents").font(.system(size: 15, weight: .semibold))
            Spacer(minLength: 6)
            if agents.waiting > 0 { chip("hand.raised.fill", "\(agents.waiting) waiting", AgentStyle.waiting) }
            if agents.working > 0 { chip(nil, "\(agents.working) working", AgentStyle.working) }
            let done = agents.ledger.sessions.filter { $0.state == .done }.count
            if done > 0 { chip("checkmark.circle.fill", "\(done) done", AgentStyle.done) }
        }
    }

    private func chip(_ symbol: String?, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .bold)) } else { AgentSpinner(color: color, size: 10) }
            Text(text).font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8).frame(height: 22)
        .background(Capsule().fill(color.opacity(0.16)))
    }

    /// Nothing running: which tools are connected, and the way to connect the rest.
    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No agents running right now. When one finishes or needs you, it shows here and on the island.")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.primary.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(AgentTool.hooked) { tool in
                HStack(spacing: 8) {
                    Image(systemName: tool.symbol).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: tool.tintHex)).frame(width: 18)
                    Text(tool.name).font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(words(status[tool])).font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(status[tool] == .on ? AgentStyle.done : Color.primary.opacity(0.5))
                }
                .padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
            }
            HStack {
                Spacer()
                AgentPill(title: "Agent Settings…", symbol: "gearshape.fill") { bus.openSettings(.agents) }
            }
        }
    }

    private func words(_ s: AgentIntegrations.Status?) -> String {
        switch s ?? .off {
        case .on: return "Working"
        case .needsReinstall: return "Update needed"
        case .off: return "Not connected"
        case .notFound: return "Not installed"
        case .unreadable: return "Settings unreadable"
        }
    }
}

/// The island's small capsule button.
struct AgentPill: View {
    let title: String?
    let symbol: String?
    var fill: Color? = nil
    var ink: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
                if let title { Text(title).font(.system(size: 11.5, weight: .semibold)) }
            }
            .foregroundStyle(ink ?? Color.primary)
            .padding(.horizontal, title == nil ? 9 : 12).frame(height: 26)
            .background(Capsule().fill(fill ?? Color.primary.opacity(0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - The right wing while agents work

/// A little bird on its perch, keeping the agent company: it pecks at each step and looks the
/// other way with each search. What the step is floats above it, or "…" while it thinks.
///
/// It moves only when a step arrives. A bob or head-turn on a timer was drawn by SwiftUI at
/// the display's full rate and cost about 2% CPU for as long as an agent worked.
struct AgentBird: View {
    let session: AgentSession

    /// No step for this long and the bird shows "thinking".
    static let thinkingAfter: TimeInterval = 12
    static func thinkingAt(_ s: AgentSession) -> Date { (s.stepAt ?? s.since).addingTimeInterval(thinkingAfter) }
    /// "Thinking" is judged on the timeline entry's own date, never the wall clock (an entry that fires a hair early must still flip).
    static func isThinking(at: Date, date: Date) -> Bool { date >= at }
    /// Redraw now and once more when "thinking" begins (nothing after it).
    static func thinkingEntries(at: Date, now: Date) -> [Date] { at > now ? [now, at] : [at] }

    var body: some View {
        let kind = AgentStep.describe(session.step)
        let searching = kind.symbol == "magnifyingglass" || kind.symbol == "globe"
        // Only to notice "thinking" (no step for a while): one entry, when it begins, instead of a tick every 3 s.
        let at = Self.thinkingAt(session)
        TimelineView(.explicit(Self.thinkingEntries(at: at, now: Date()))) { ctx in
            let thinking = Self.isThinking(at: at, date: ctx.date)
            ZStack(alignment: .bottom) {
                // The perch.
                Capsule().fill(Color.primary.opacity(0.35)).frame(width: 22, height: 2)
                Image(systemName: "bird.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AgentStyle.working)
                    // It faces the camera; each search step, it looks the other way.
                    .scaleEffect(x: searching && session.steps % 2 == 1 ? 1 : -1, y: 1)
                    .animation(.easeInOut(duration: 0.3), value: session.steps)
                    // Each step: a peck.
                    .keyframeAnimator(initialValue: 0.0, trigger: session.steps) { view, angle in
                        view.rotationEffect(.degrees(angle), anchor: .bottom)
                    } keyframes: { _ in
                        KeyframeTrack {
                            CubicKeyframe(24, duration: 0.12)
                            CubicKeyframe(-4, duration: 0.14)
                            SpringKeyframe(0, duration: 0.3)
                        }
                    }
                    .padding(.bottom, 2)
                // What it's doing, like a thought above its head.
                Image(systemName: thinking ? "ellipsis" : kind.symbol)
                    .font(.system(size: 7, weight: .heavy))
                    .foregroundStyle(.primary.opacity(0.75))
                    .contentTransition(.symbolEffect(.replace))
                    .offset(x: 11, y: -15)
            }
            .frame(width: 30, height: 26)
        }
        .help("\(AgentStep.describe(session.step).word)\(session.stepDetail.map { " · \($0)" } ?? "")")
    }
}

/// What it's doing right now, in a word or two; each new step slides in.
struct AgentStepWords: View {
    let session: AgentSession

    var body: some View {
        let kind = AgentStep.describe(session.step)
        HStack(spacing: 5) {
            Image(systemName: kind.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(AgentStyle.working)
                .frame(width: 13)
            Text(session.stepDetail ?? kind.word)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.85))
                .lineLimit(1).truncationMode(.middle)
        }
        .id(session.steps)
        .transition(.push(from: .bottom))
        .animation(.islandFast, value: session.steps)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 6)
        .clipped()
        .help(kind.word)
    }
}

/// What it's doing as a symbol, and how long the turn has run.
struct AgentTurnTimer: View {
    let session: AgentSession

    var body: some View {
        let step = AgentStep.describe(session.step)
        let start = session.turnStarted ?? session.since
        // Only the clock text is inside the tick; the icon is drawn once.
        HStack(spacing: 5) {
            Image(systemName: step.symbol)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(AgentStyle.working)
                .frame(width: 14)
                .contentTransition(.symbolEffect(.replace))
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(AgentCompactView.clock(ctx.date.timeIntervalSince(start)))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .help("\(step.word) · \(session.steps) step\(session.steps == 1 ? "" : "s") so far")
    }
}

/// Its last few steps as small marks, newest nearest the camera, older ones fading out,
/// so the rhythm of the work shows at a glance.
struct AgentStepTrail: View {
    let session: AgentSession

    var body: some View {
        let trail = Array(session.trail.reversed())
        HStack(spacing: 4) {
            if trail.isEmpty {
                Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold)).foregroundStyle(AgentStyle.working)
            }
            ForEach(Array(trail.enumerated()), id: \.offset) { i, tool in
                Image(systemName: AgentStep.describe(tool).symbol)
                    .font(.system(size: i == 0 ? 10.5 : 9, weight: .bold))
                    .foregroundStyle(i == 0 ? AgentStyle.working : Color.primary)
                    .opacity(i == 0 ? 1 : max(0.75 - Double(i) * 0.14, 0.15))
                    .frame(width: 11)
            }
        }
        .animation(.islandFast, value: session.steps)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 6)
        .help(trail.map { AgentStep.describe($0).word }.joined(separator: " ← "))
    }
}
