import SwiftUI

/// What a locked capability shows in Settings: one line saying what it does, and Buy.
/// Nothing else, ever: no modal, no countdown, no badge (RULES.md §8). Shows nothing at
/// all while the capability is allowed, so it can sit at the top of any section.
struct LockedLine: View {
    let capability: Capability
    @ObservedObject private var licence = LicenseStore.shared

    init(_ capability: Capability) { self.capability = capability }

    var body: some View {
        if !licence.allows(capability) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                Text(capability.lockedLine)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Buy \(Brand.name)") {
                    if let url = LicensePolicy.buyURL { NSWorkspace.shared.open(url) }
                }
                .disabled(LicensePolicy.buyURL == nil)
                .help(LicensePolicy.buyURL == nil ? "Purchasing opens with \(Brand.name) 1.0." : "Opens the \(Brand.name) store")
            }
            .accessibilityElement(children: .combine)
        }
    }
}
