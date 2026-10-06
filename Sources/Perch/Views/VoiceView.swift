import SwiftUI

/// The island while Perch is listening, thinking or answering. A glowing orb on the
/// left of the camera breathes with your voice; the words appear underneath.
struct VoiceView: View {
    @EnvironmentObject var voice: VoiceService
    @EnvironmentObject var state: IslandState

    var body: some View {
        let bar = max(state.notchSize.height, 32)
        let gap = state.hasPhysicalNotch ? state.notchSize.width + 20 : 10
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    VoiceOrb(level: voice.level, active: voice.isListening, thinking: isThinking)
                        .frame(width: 22, height: 22)
                    Text(statusTitle)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.9))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: gap)
                HStack(spacing: 8) {
                    if voice.isListening {
                        Button { voice.finish() } label: {
                            Image(systemName: "stop.circle.fill").font(.system(size: 15))
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .help("Done talking")
                    }
                    Button { voice.cancel() } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.primary.opacity(0.5))
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .help("Cancel")
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: bar)
            .padding(.horizontal, 18)

            content
                .padding(.horizontal, 18)
                .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var isThinking: Bool { if case .thinking = voice.phase { return true }; return false }

    private var statusTitle: String {
        switch voice.phase {
        case .idle: return ""
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .reply(_, let ok): return ok ? "\(Brand.name)" : "Hmm"
        case .confirm: return "Allow this?"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch voice.phase {
        case .idle:
            EmptyView()
        case .listening(let text):
            line(text.isEmpty ? "Say something like “volume 40” or “turn on glass”" : text, dim: text.isEmpty)
        case .thinking(let text):
            line(text, dim: true)
        case .reply(let text, _):
            line(text, dim: false)
        case .confirm(let summary, let detail):
            VStack(spacing: 6) {
                Text(summary)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(detail)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.6))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Spacer()
                    Button("Don't Allow") { voice.answerConfirmation(false) }
                        .buttonStyle(PillButtonStyle(prominent: false))
                    Button("Allow") { voice.answerConfirmation(true) }
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        }
    }

    private func line(_ text: String, dim: Bool) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.primary.opacity(dim ? 0.5 : 0.92))
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity)
            .animation(.islandFast, value: text)
    }
}

/// Siri's orb, in miniature: layered gradients that swell with the voice and swirl
/// while thinking.
struct VoiceOrb: View {
    let level: Double
    let active: Bool
    let thinking: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !(active || thinking))) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = active ? 1 + level * 0.45 : (thinking ? 1 + 0.08 * sin(t * 4) : 1)
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(AngularGradient(colors: [.pink, .purple, .blue, .cyan, .pink],
                                              center: .center, angle: .degrees(t * (50 + Double(i) * 30) + Double(i) * 120)))
                        .scaleEffect(0.62 + Double(i) * 0.14)
                        .opacity(0.55)
                        .blur(radius: 1.5)
                }
                Circle().fill(Color.white.opacity(0.85)).scaleEffect(0.28)
                    .blur(radius: 1)
            }
            .scaleEffect(pulse)
            .animation(.easeOut(duration: 0.12), value: level)
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    let prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(prominent ? AnyShapeStyle(.background) : AnyShapeStyle(Color.primary))
            .padding(.horizontal, 12).frame(height: 22)
            .background(Capsule().fill(prominent ? Color.primary : Color.primary.opacity(0.14)))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.islandFast, value: configuration.isPressed)
    }
}
