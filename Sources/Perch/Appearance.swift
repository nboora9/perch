import SwiftUI
import AppKit

/// What the island is made of.
enum IslandBackground: String, CaseIterable, Identifiable {
    case solid, glass, clear, tinted
    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: return "Solid"
        case .glass: return "Glass"
        case .clear: return "Clear"
        case .tinted: return "Tinted"
        }
    }
    var symbol: String {
        switch self {
        case .solid: return "circle.fill"
        case .glass: return "drop.halffull"
        case .clear: return "circle.dashed"
        case .tinted: return "paintpalette.fill"
        }
    }
}

enum IslandTheme: String, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Motion presets, named after the springs Apple ships.
enum MotionStyle: String, CaseIterable, Identifiable {
    case smooth, snappy, bouncy
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// How close the pointer has to come for the island to count it as a hover. Near and Wide add
/// a margin around the island: resting there opens the Glance, but clicks in it still go to
/// whatever is underneath (the menu bar), so nothing beside the notch stops working.
enum HoverReach: String, CaseIterable, Identifiable {
    case island, near, wide
    var id: String { rawValue }
    var title: String {
        switch self {
        case .island: return "Island only"
        case .near: return "Near"
        case .wide: return "Wide"
        }
    }
    /// Points added beside and below the island.
    var margin: CGFloat {
        switch self {
        case .island: return 0
        case .near: return 18
        case .wide: return 40
        }
    }
}

/// How one page gives way to the next on the open island (Settings › Gestures › Page effect).
/// Pages move with your fingers: swipe right and the next page comes in from the left.
enum PageEffect: String, CaseIterable, Identifiable {
    case slide, push, flip, zoom, blur, fade
    var id: String { rawValue }
    var title: String {
        switch self {
        case .slide: return "Slide"
        case .push: return "Push"
        case .flip: return "Flip"
        case .zoom: return "Zoom"
        case .blur: return "Blur"
        case .fade: return "Fade"
        }
    }

    /// The transition for a page that comes in from `edge` (the old one leaves the other way).
    func transition(from edge: Edge) -> AnyTransition {
        if Preferences.shared.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .opacity }
        let away: Edge = edge == .leading ? .trailing : .leading
        let sign: Double = edge == .leading ? -1 : 1
        switch self {
        case .slide:
            return .asymmetric(insertion: .move(edge: edge).combined(with: .opacity),
                               removal: .move(edge: away).combined(with: .opacity))
        case .push:
            return .asymmetric(insertion: .move(edge: edge),
                               removal: .scale(scale: 0.88).combined(with: .opacity))
        case .flip:
            return .asymmetric(insertion: .modifier(active: PageTurn(angle: 75 * sign), identity: PageTurn(angle: 0)),
                               removal: .modifier(active: PageTurn(angle: -75 * sign), identity: PageTurn(angle: 0)))
        case .zoom:
            return .asymmetric(insertion: .scale(scale: 0.8).combined(with: .opacity),
                               removal: .scale(scale: 1.15).combined(with: .opacity))
        case .blur:
            return .modifier(active: PageBlur(amount: 1), identity: PageBlur(amount: 0))
        case .fade:
            return .opacity
        }
    }
}

/// A page turning on its vertical axis, as a cube face would.
struct PageTurn: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), anchor: angle > 0 ? .leading : .trailing, perspective: 0.5)
            .opacity(1 - min(abs(angle) / 90, 1))
    }
}

/// A page dissolving through a blur.
struct PageBlur: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content.blur(radius: 10 * amount).opacity(1 - amount).scaleEffect(1 - 0.04 * amount)
    }
}

/// How the Glance comes out of the notch when the pointer rests on it.
enum HoverStyle: String, CaseIterable, Identifiable {
    case swell, drop, bounce, cascade, fade, instant
    var id: String { rawValue }
    var title: String {
        switch self {
        case .swell: return "Swell"
        case .drop: return "Drop"
        case .bounce: return "Bounce"
        case .cascade: return "Cascade"
        case .fade: return "Fade"
        case .instant: return "Instant"
        }
    }
    var symbol: String {
        switch self {
        case .swell: return "circle.circle"
        case .drop: return "arrow.down.to.line"
        case .bounce: return "arrow.up.and.down.circle"
        case .cascade: return "square.stack.3d.down.right"
        case .fade: return "circle.lefthalf.filled"
        case .instant: return "bolt.fill"
        }
    }
    var blurb: String {
        switch self {
        case .swell: return "Grows out of the notch with a soft blur, like the Dynamic Island"
        case .drop: return "Slides down from the camera"
        case .bounce: return "Springs open with a playful overshoot"
        case .cascade: return "Each item arrives a beat after the last, left to right"
        case .fade: return "Cross-fades in place, no movement"
        case .instant: return "Appears at once"
        }
    }
}

extension Animation {
    /// The Glance's own motion, per Settings › Hover.
    static var hover: Animation { styled(Preferences.shared.hoverStyle, speed: Preferences.shared.hoverSpeed) }

    /// The motion for a style at a speed (a duration multiplier: 2 is twice as slow).
    static func styled(_ style: HoverStyle, speed: Double) -> Animation {
        let prefs = Preferences.shared
        let k = min(max(speed, 0.3), 3)
        if prefs.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return .easeInOut(duration: 0.18)
        }
        switch style {
        case .swell, .cascade: return .spring(response: 0.4 * k, dampingFraction: 0.84)
        case .drop: return .spring(response: 0.36 * k, dampingFraction: 0.92)
        case .bounce: return .spring(response: 0.48 * k, dampingFraction: 0.58)
        case .fade: return .easeInOut(duration: 0.28 * k)
        case .instant: return .linear(duration: 0.01)
        }
    }

    /// The one spring the whole app animates with, so every transition feels related.
    /// Follows Settings › Appearance › Motion and Reduce Motion.
    static var island: Animation {
        let prefs = Preferences.shared
        if prefs.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return .easeInOut(duration: 0.18)
        }
        switch prefs.motion {
        case .smooth: return .spring(response: 0.42, dampingFraction: 0.86)
        case .snappy: return .spring(response: 0.28, dampingFraction: 0.84)
        case .bouncy: return .spring(response: 0.46, dampingFraction: 0.66)
        }
    }

    static var islandFast: Animation {
        if Preferences.shared.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return .easeInOut(duration: 0.12)
        }
        return .spring(response: 0.24, dampingFraction: 0.86)
    }
}

extension AnyTransition {
    /// Content morphing in and out of the island: a blur, a slight scale and a fade, the
    /// way the Dynamic Island swaps what it is showing.
    static var islandMorph: AnyTransition {
        .modifier(active: MorphModifier(progress: 0), identity: MorphModifier(progress: 1))
    }
}

extension AnyTransition {
    /// How the Glance's content arrives, matched to the hover style.
    static var hover: AnyTransition { styled(Preferences.shared.hoverStyle) }

    /// How one item arrives in a style. Cascade's stagger comes from `CanvasView`.
    static func styled(_ style: HoverStyle) -> AnyTransition {
        if Preferences.shared.reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .opacity }
        switch style {
        case .swell: return .islandMorph
        case .cascade: return .scale(scale: 0.5).combined(with: .opacity).combined(with: .offset(y: -6))
        case .drop: return .move(edge: .top).combined(with: .opacity)
        case .bounce: return .scale(scale: 0.4, anchor: .top).combined(with: .opacity)
        case .fade: return .opacity
        case .instant: return .identity
        }
    }
}

private struct MorphModifier: ViewModifier {
    let progress: CGFloat
    func body(content: Content) -> some View {
        content
            .blur(radius: (1 - progress) * 8)
            .scaleEffect(0.92 + 0.08 * progress)
            .opacity(progress)
    }
}

extension Color {
    /// "#RRGGBB" for storage.
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

/// The island's body, in whichever material the user picked.
struct IslandBackgroundView<S: Shape>: View {
    let shape: S
    let raised: Bool
    @EnvironmentObject var prefs: Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// With Reduce Transparency on (System Settings › Accessibility › Display), see-through
    /// looks become solid, so text on the island always has a steady background.
    private var effective: IslandBackground {
        reduceTransparency && (prefs.background == .glass || prefs.background == .clear) ? .solid : prefs.background
    }

    /// The chosen skin, if any. It colours whichever material is picked; it never replaces it.
    private var skin: Skin? { Skin.find(prefs.skinID) }

    var body: some View {
        ZStack {
            if let skin {
                // A skin wears whichever material is chosen: its tone tints Liquid Glass, Solid and
                // Tinted take its body, Clear keeps only its rim and signature.
                switch effective {
                case .solid, .tinted: SkinSurface(skin: skin, shape: shape, raised: raised)
                case .glass: ZStack { glass; SkinSurface(skin: skin, shape: shape, drawBody: false, raised: raised) }
                case .clear: ZStack { shape.fill(Color.primary.opacity(0.001)); SkinSurface(skin: skin, shape: shape, drawBody: false, minimal: true, raised: raised) }
                }
            } else {
                switch effective {
                case .solid:
                    shape.fill(scheme == .dark ? Color.black : Color(white: 0.97))
                case .tinted:
                    shape.fill(Color(hex: prefs.tintHex))
                case .clear:
                    // Barely there: enough to catch the pointer and hint at the edge.
                    shape.fill(Color.primary.opacity(0.001))
                case .glass:
                    glass
                }
            }
        }
        .overlay {
            if skin == nil, prefs.showBorder {
                shape.stroke(
                    LinearGradient(colors: [Color.primary.opacity(raised ? 0.22 : 0.12), Color.primary.opacity(0.04)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.8
                )
            }
        }
        .shadow(color: .black.opacity(prefs.showShadow && raised && prefs.background != .clear ? 0.35 : 0),
                radius: 18, y: 8)
        // Open, a skin glows faintly in its rim colour.
        .shadow(color: (skin?.rim ?? .clear).opacity(prefs.showShadow && raised && skin != nil ? 0.28 : 0), radius: 14)
    }

    @ViewBuilder
    private var glass: some View {
        // A skin tints the glass in its own colour, strong enough to read as that skin.
        let tint = skin.map { $0.deep.opacity(max(prefs.glassTint, 0.6)) } ?? Color(hex: prefs.tintHex).opacity(prefs.glassTint)
        if #available(macOS 26.0, *) {
            // Liquid Glass.
            shape.fill(Color.clear)
                .glassEffect(.regular.tint(tint), in: shape)
        } else {
            VisualEffectBlur(material: scheme == .dark ? .hudWindow : .popover)
                .overlay(tint)
                .clipShape(shape)
        }
    }
}

/// Behind-window blur for macOS versions before Liquid Glass.
struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

extension View {
    /// Forces the island's light/dark look, or leaves it to the system.
    @ViewBuilder
    func islandTheme(_ theme: IslandTheme) -> some View {
        switch theme {
        case .dark: environment(\.colorScheme, .dark)
        case .light: environment(\.colorScheme, .light)
        case .system: self
        }
    }

    /// Keeps content legible when the island has no body of its own.
    @ViewBuilder
    func clearLegibility(_ on: Bool) -> some View {
        if on {
            shadow(color: .black.opacity(0.55), radius: 3, y: 1)
        } else {
            self
        }
    }
}
