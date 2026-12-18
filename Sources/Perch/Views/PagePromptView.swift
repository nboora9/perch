import SwiftUI

/// Clicked through to a page you don't have: one line saying so, and one button that adds it
/// (or shows it, if it's only hidden) and takes you there.
struct PagePromptView: View {
    let prompt: PagePrompt
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var bus: ActionBus

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: max(state.notchSize.height, 32))
            HStack(spacing: 10) {
                Image(systemName: prompt.symbol)
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.18)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(prompt.hidden ? "The \(prompt.name) page is hidden" : "\(prompt.name) isn't one of your pages")
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(prompt.hidden ? "Show it to see everything here in full." : "Add it to see everything here in full.")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.primary.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 6)
                AgentPill(title: prompt.hidden ? "Show Page" : "Add Page", symbol: "plus", fill: AgentStyle.done, ink: .black) {
                    bus.addPromptedPage()
                }
                .keyboardShortcut(.return, modifiers: [])
                AgentPill(title: "Not Now", symbol: nil) { state.dismissPagePrompt() }
            }
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(prompt.hidden ? "The \(prompt.name) page is hidden. Show it?" : "\(prompt.name) isn't one of your pages. Add it?")
    }
}
