import SwiftUI

/// Meeting mode widget: the call in progress, or "No call" and what is next. Personal content
/// is hidden while the screen is shared.
struct MeetingTile: View {
    @Environment(\.tileSize) private var tileSize
    @ObservedObject private var watch = CallWatch.shared
    @EnvironmentObject var calendar: CalendarService

    private var fit: TileFit { tileSize.map(TileFit.init) ?? .medium }

    /// Upcoming events that have a call link, soonest first.
    private var upcoming: [CalendarService.Item] {
        let now = Date()
        return calendar.events.filter { !$0.isAllDay && $0.meetingURL != nil && $0.end > now }.sorted { $0.start < $1.start }
    }

    var body: some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .personal()
    }

    @ViewBuilder private var content: some View {
        if let s = watch.session {
            callView(s)
        } else {
            idleView
        }
    }

    private func callView(_ s: CallWatch.Session) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "phone.fill").foregroundStyle(.green)
                Text(s.app.name).islandLabel(.semibold, size: 12).lineLimit(1)
                Spacer(minLength: 4)
                TimelineView(.periodic(from: s.since, by: 1)) { ctx in
                    Text(CallControls.elapsed(ctx.date.timeIntervalSince(s.since)))
                        .islandLabel(.semibold, size: 12).monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(s.app.name) call, \(watch.muted ? "muted" : "microphone on")")
            if fit == .small {
                actionButtons(only: "mute")
            } else {
                Text(watch.muted ? "Muted" : "Mic on").islandLabel(.medium, size: 11).foregroundStyle(.secondary)
                actionButtons(only: nil)
            }
            if fit != .small { meetingRows(limit: fit == .large ? 3 : 1) }
        }
    }

    private func actionButtons(only id: String?) -> some View {
        HStack(spacing: 6) {
            ForEach((CallWatch.shared.activity()?.actions ?? []).filter { id == nil || $0.id == id }) { a in
                Button(action: { a.perform() }) {
                    Label(a.title, systemImage: a.symbol).islandLabel(.semibold, size: 11).lineLimit(1)
                }
                .buttonStyle(.bordered)
                .tint(a.destructive ? .red : nil)
                .accessibilityLabel(a.title)
            }
        }
    }

    private var idleView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "phone").foregroundStyle(.secondary)
                Text("No call").islandLabel(.semibold, size: 12)
            }
            if fit != .small { meetingRows(limit: fit == .large ? 3 : 1) }
        }
    }

    @ViewBuilder private func meetingRows(limit: Int) -> some View {
        let rows = Array(upcoming.prefix(limit))
        ForEach(rows) { e in
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.title).islandLabel(.medium, size: 11).lineLimit(1)
                    Text(e.start.formatted(date: .omitted, time: .shortened)).islandLabel(.regular, size: 10).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let url = e.meetingURL {
                    Button("Join") { NSWorkspace.shared.open(url) }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Join \(e.title)")
                }
            }
        }
    }
}
