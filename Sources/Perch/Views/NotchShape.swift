import SwiftUI

/// The island outline: square across the top where it meets the screen edge, rounded
/// underneath, with the small inverted flares that make it look like it grew out of
/// the menu bar rather than being pasted on top of it.
struct NotchShape: Shape {
    var flare: CGFloat = 10
    var bottomRadius: CGFloat = 14

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, bottomRadius) }
        set { flare = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let f = min(flare, rect.width / 4)
        let r = min(bottomRadius, rect.height / 2, (rect.width - 2 * f) / 2)

        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        // top-right inverted flare
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - f, y: rect.minY + f),
            control: CGPoint(x: rect.maxX - f, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - f, y: rect.maxY - r))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - f - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX - f, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + f + r, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + f, y: rect.maxY - r),
            control: CGPoint(x: rect.minX + f, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + f, y: rect.minY + f))
        // top-left inverted flare
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.minX + f, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}

/// Shared look for everything drawn inside the island.
extension View {
    func islandLabel(_ weight: Font.Weight = .medium, size: CGFloat = 12) -> some View {
        self.font(.system(size: size, weight: weight, design: .rounded))
    }
}

extension Double {
    var clockString: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let total = Int(self.rounded())
        let m = total / 60, s = total % 60
        if m >= 60 { return String(format: "%d:%02d:%02d", m / 60, m % 60, s) }
        return String(format: "%d:%02d", m, s)
    }
}
