import SwiftUI

/// Original emblem art for skins, in one style: geometric heraldry, bold faceted shapes like an
/// engraved crest. Every emblem is drawn here from scratch in a unit square (0…1), so it scales
/// to any size and inks in any colour. None is a copy of any franchise's logo or sigil.
enum Emblem: String, CaseIterable {
    case lion, wolf, searchlight
    case serpent, eagle, badger, dragon, stag, kraken, rose, sunSpear, trout, falcon
    /// Carriers for the skins' moments: an owl brings wizarding post, a raven the houses' news.
    case owl, raven
    /// Perch's own mark (the island pill in its squircle), and the new collections' crests.
    case perchMark, shuriken, blossom

    /// The emblem's silhouette in `rect`.
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height)
        let ox = rect.midX - s / 2, oy = rect.midY - s / 2
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        func poly(_ pts: [(CGFloat, CGFloat)]) {
            guard let f = pts.first else { return }
            p.move(to: pt(f.0, f.1)); pts.dropFirst().forEach { p.addLine(to: pt($0.0, $0.1)) }; p.closeSubpath()
        }

        switch self {
        case .lion:
            // A lion's head, front on: two layers of pointed mane tufts around a broad face.
            let c = pt(0.5, 0.50)
            for (count, outer, inner, turn) in [(14, 0.49, 0.30, 0.0), (14, 0.41, 0.26, Double.pi / 14)] {
                for i in 0..<count {
                    let a = Double.pi * 2 * Double(i) / Double(count) - .pi / 2 + turn
                    let w = Double.pi / Double(count) * 0.95
                    p.move(to: CGPoint(x: c.x + cos(a - w) * s * inner, y: c.y + sin(a - w) * s * inner))
                    p.addLine(to: CGPoint(x: c.x + cos(a + 0.12) * s * outer, y: c.y + sin(a + 0.12) * s * outer))
                    p.addLine(to: CGPoint(x: c.x + cos(a + w) * s * inner, y: c.y + sin(a + w) * s * inner))
                    p.closeSubpath()
                }
            }
            // Face: broad cheeks narrowing to a heavy muzzle.
            poly([(0.31, 0.30), (0.50, 0.26), (0.69, 0.30), (0.74, 0.48), (0.66, 0.66), (0.58, 0.78),
                  (0.50, 0.81), (0.42, 0.78), (0.34, 0.66), (0.26, 0.48)])
            // Ears, set into the mane.
            poly([(0.30, 0.31), (0.27, 0.20), (0.38, 0.27)])
            poly([(0.70, 0.31), (0.73, 0.20), (0.62, 0.27)])
        case .wolf:
            // A wolf's head, front on and faceted: tall pointed ears, fur flaring at the cheeks,
            // a long narrow muzzle.
            poly([(0.20, 0.04), (0.40, 0.27), (0.25, 0.35)])
            poly([(0.80, 0.04), (0.60, 0.27), (0.75, 0.35)])
            poly([(0.25, 0.32), (0.40, 0.25), (0.50, 0.27), (0.60, 0.25), (0.75, 0.32), (0.82, 0.48),
                  (0.92, 0.55), (0.80, 0.60), (0.86, 0.68), (0.70, 0.68), (0.60, 0.84), (0.55, 0.96),
                  (0.50, 0.98), (0.45, 0.96), (0.40, 0.84), (0.30, 0.68), (0.14, 0.68), (0.20, 0.60),
                  (0.08, 0.55), (0.18, 0.48)])
        case .searchlight:
            // A searchlight's beam rising into a bank of cloud, a bright oval where it lands.
            p.addEllipse(in: CGRect(x: ox + 0.26 * s, y: oy + 0.14 * s, width: 0.48 * s, height: 0.26 * s))
            poly([(0.44, 0.92), (0.56, 0.92), (0.70, 0.36), (0.30, 0.36)])
        case .serpent:
            // A coiled serpent rising: one thick S-curve, a diamond head, a forked tongue.
            var body = Path()
            body.move(to: pt(0.26, 0.90))
            body.addCurve(to: pt(0.60, 0.58), control1: pt(0.80, 0.94), control2: pt(0.86, 0.66))
            body.addCurve(to: pt(0.48, 0.30), control1: pt(0.30, 0.50), control2: pt(0.24, 0.36))
            p.addPath(body.strokedPath(StrokeStyle(lineWidth: s * 0.12, lineCap: .round)))
            poly([(0.44, 0.33), (0.58, 0.18), (0.74, 0.20), (0.70, 0.31), (0.54, 0.38)])
            poly([(0.73, 0.22), (0.86, 0.16), (0.80, 0.22), (0.88, 0.25), (0.74, 0.26)])
        case .eagle:
            // An eagle displayed: wings spread in three tiers of feathers, head turned, tail fanned.
            for side in [-1.0, 1.0] {
                for (tier, lift) in [(0, 0.0), (1, 0.09), (2, 0.18)] {
                    let x0 = 0.5 + side * 0.06, x1 = 0.5 + side * (0.46 - Double(tier) * 0.05)
                    poly([(x0, 0.36 + lift), (x1, 0.18 + lift * 1.6), (x1 - side * 0.05, 0.32 + lift * 1.4), (x0, 0.50 + lift)])
                }
            }
            poly([(0.42, 0.34), (0.50, 0.26), (0.58, 0.34), (0.56, 0.68), (0.50, 0.74), (0.44, 0.68)])   // body
            poly([(0.44, 0.30), (0.50, 0.16), (0.58, 0.20), (0.66, 0.24), (0.57, 0.27), (0.56, 0.32)])   // head, beak right
            poly([(0.42, 0.70), (0.50, 0.92), (0.58, 0.70)])                                             // tail
        case .badger:
            // A badger's head, front on: broad and low, small round ears.
            p.addEllipse(in: CGRect(x: ox + 0.18 * s, y: oy + 0.22 * s, width: 0.14 * s, height: 0.14 * s))
            p.addEllipse(in: CGRect(x: ox + 0.68 * s, y: oy + 0.22 * s, width: 0.14 * s, height: 0.14 * s))
            poly([(0.20, 0.34), (0.50, 0.26), (0.80, 0.34), (0.86, 0.52), (0.68, 0.74), (0.50, 0.86), (0.32, 0.74), (0.14, 0.52)])
        case .dragon:
            // A dragon's head in profile, facing right: horns swept back, jaw open, a spined neck.
            poly([(0.16, 0.92), (0.26, 0.60), (0.40, 0.40), (0.58, 0.30), (0.78, 0.32), (0.92, 0.40),
                  (0.80, 0.44), (0.90, 0.52), (0.70, 0.52), (0.56, 0.56), (0.44, 0.70), (0.38, 0.92)])
            poly([(0.48, 0.34), (0.34, 0.10), (0.56, 0.30)])                     // back horn
            poly([(0.60, 0.30), (0.56, 0.12), (0.66, 0.30)])                     // front horn
            for (x, y) in [(0.24, 0.66), (0.30, 0.54), (0.36, 0.44)] { poly([(x, y), (x - 0.10, y - 0.04), (x - 0.02, y + 0.06)]) }  // spines
        case .stag:
            // A stag's head, front on, crowned by wide antlers whose points sweep outward.
            poly([(0.38, 0.42), (0.62, 0.42), (0.59, 0.66), (0.50, 0.90), (0.41, 0.66)])
            poly([(0.38, 0.44), (0.24, 0.42), (0.36, 0.50)]); poly([(0.62, 0.44), (0.76, 0.42), (0.64, 0.50)])   // ears
            var antlers = Path()
            for side in [-1.0, 1.0] {
                let b = pt(0.5 + side * 0.07, 0.42)
                antlers.move(to: b)
                antlers.addCurve(to: pt(0.5 + side * 0.30, 0.06), control1: pt(0.5 + side * 0.30, 0.40), control2: pt(0.5 + side * 0.42, 0.22))
                for (from, to) in [((0.29, 0.32), (0.44, 0.26)), ((0.38, 0.22), (0.47, 0.10)), ((0.22, 0.36), (0.20, 0.20))] {
                    antlers.move(to: pt(0.5 + side * from.0, from.1)); antlers.addLine(to: pt(0.5 + side * to.0, to.1))
                }
            }
            p.addPath(antlers.strokedPath(StrokeStyle(lineWidth: s * 0.045, lineCap: .round, lineJoin: .round)))
        case .kraken:
            // A kraken: a domed mantle, and arms that spread wide and curl at their tips.
            p.addEllipse(in: CGRect(x: ox + 0.34 * s, y: oy + 0.06 * s, width: 0.32 * s, height: 0.40 * s))
            var arms = Path()
            for i in 0..<6 {
                let t = (Double(i) - 2.5) / 2.5                       // -1 … 1
                let start = pt(0.5 + t * 0.10, 0.42)
                let reach = pt(0.5 + t * 0.40, 0.62 + (1 - abs(t)) * 0.26)
                arms.move(to: start)
                arms.addQuadCurve(to: reach, control: pt(0.5 + t * 0.16, 0.80))
                // The curl at the tip, turning back toward the middle.
                let dir: Double = t < 0 ? 1 : -1
                arms.addQuadCurve(to: CGPoint(x: reach.x + dir * 0.07 * s, y: reach.y - 0.07 * s),
                                  control: CGPoint(x: reach.x - dir * 0.04 * s, y: reach.y - 0.09 * s))
            }
            p.addPath(arms.strokedPath(StrokeStyle(lineWidth: s * 0.055, lineCap: .round, lineJoin: .round)))
        case .rose:
            // A rose seen from the side: a cupped bloom of overlapping petals on a stem, two leaves.
            poly([(0.30, 0.20), (0.40, 0.30), (0.50, 0.16), (0.60, 0.30), (0.70, 0.20), (0.72, 0.40),
                  (0.64, 0.54), (0.50, 0.60), (0.36, 0.54), (0.28, 0.40)])
            var stem = Path(); stem.move(to: pt(0.50, 0.58)); stem.addQuadCurve(to: pt(0.48, 0.96), control: pt(0.54, 0.78))
            p.addPath(stem.strokedPath(StrokeStyle(lineWidth: s * 0.04, lineCap: .round)))
            var leafL = Path(); leafL.move(to: pt(0.50, 0.76)); leafL.addQuadCurve(to: pt(0.24, 0.70), control: pt(0.36, 0.62))
            leafL.addQuadCurve(to: pt(0.50, 0.76), control: pt(0.36, 0.82)); p.addPath(leafL)
            var leafR = Path(); leafR.move(to: pt(0.51, 0.70)); leafR.addQuadCurve(to: pt(0.76, 0.62), control: pt(0.66, 0.54))
            leafR.addQuadCurve(to: pt(0.51, 0.70), control: pt(0.64, 0.74)); p.addPath(leafR)
        case .sunSpear:
            // A sun pierced by a spear: a disc with sixteen rays, a spear crossing it on the diagonal.
            let c = pt(0.5, 0.5)
            p.addEllipse(in: CGRect(x: c.x - 0.18 * s, y: c.y - 0.18 * s, width: 0.36 * s, height: 0.36 * s))
            for i in 0..<16 {
                let a = Double.pi * 2 * Double(i) / 16, len = i % 2 == 0 ? 0.42 : 0.33
                p.move(to: CGPoint(x: c.x + cos(a - 0.09) * 0.22 * s, y: c.y + sin(a - 0.09) * 0.22 * s))
                p.addLine(to: CGPoint(x: c.x + cos(a) * len * s, y: c.y + sin(a) * len * s))
                p.addLine(to: CGPoint(x: c.x + cos(a + 0.09) * 0.22 * s, y: c.y + sin(a + 0.09) * 0.22 * s))
                p.closeSubpath()
            }
            var spear = Path(); spear.move(to: pt(0.12, 0.88)); spear.addLine(to: pt(0.80, 0.20))
            p.addPath(spear.strokedPath(StrokeStyle(lineWidth: s * 0.04, lineCap: .round)))
            poly([(0.76, 0.18), (0.94, 0.06), (0.82, 0.24)])
        case .trout:
            // A trout leaping, arched: body, forked tail, fins.
            var body = Path()
            body.move(to: pt(0.10, 0.62))
            body.addQuadCurve(to: pt(0.74, 0.40), control: pt(0.36, 0.20))
            body.addQuadCurve(to: pt(0.10, 0.62), control: pt(0.50, 0.70))
            p.addPath(body)
            poly([(0.70, 0.42), (0.92, 0.26), (0.86, 0.44), (0.94, 0.62)])     // tail
            poly([(0.40, 0.34), (0.50, 0.22), (0.56, 0.36)])                   // dorsal fin
            poly([(0.36, 0.60), (0.44, 0.72), (0.48, 0.58)])                   // belly fin
        case .falcon:
            // A falcon diving out of a crescent moon.
            var moon = Path()
            moon.addArc(center: pt(0.40, 0.46), radius: 0.36 * s, startAngle: .degrees(60), endAngle: .degrees(300), clockwise: false)
            moon.addArc(center: pt(0.54, 0.46), radius: 0.30 * s, startAngle: .degrees(290), endAngle: .degrees(70), clockwise: true)
            moon.closeSubpath()
            p.addPath(moon)
            // The falcon, wings displayed, flying out of the moon's open side.
            p.addPath(Emblem.eagle.path(in: CGRect(x: ox + 0.38 * s, y: oy + 0.20 * s, width: 0.56 * s, height: 0.56 * s)))
        case .owl:
            // An owl in flight seen from the front: round head with ear tufts, wings spread.
            p.addEllipse(in: CGRect(x: ox + 0.36 * s, y: oy + 0.22 * s, width: 0.28 * s, height: 0.26 * s))
            poly([(0.38, 0.26), (0.36, 0.14), (0.45, 0.24)]); poly([(0.62, 0.26), (0.64, 0.14), (0.55, 0.24)])
            poly([(0.40, 0.42), (0.60, 0.42), (0.58, 0.74), (0.50, 0.80), (0.42, 0.74)])
            for side in [-1.0, 1.0] {
                poly([(0.5 + side * 0.08, 0.44), (0.5 + side * 0.46, 0.30), (0.5 + side * 0.40, 0.42), (0.5 + side * 0.44, 0.48),
                      (0.5 + side * 0.30, 0.56), (0.5 + side * 0.10, 0.62)])
            }
        case .raven:
            // A raven in flight, side on: long beak, swept wings, wedge tail.
            poly([(0.10, 0.46), (0.26, 0.40), (0.34, 0.42), (0.62, 0.40), (0.92, 0.52), (0.62, 0.52), (0.40, 0.56), (0.26, 0.50)])
            poly([(0.36, 0.42), (0.60, 0.10), (0.56, 0.42)])
            poly([(0.44, 0.46), (0.74, 0.20), (0.62, 0.44)])
        case .perchMark:
            // The app icon's mark: a squircle ring with the island pill where the notch sits.
            p.addPath(Path(roundedRect: CGRect(x: ox + 0.10 * s, y: oy + 0.10 * s, width: 0.80 * s, height: 0.80 * s), cornerRadius: 0.18 * s, style: .continuous)
                .strokedPath(StrokeStyle(lineWidth: 0.08 * s)))
            p.addPath(Path(roundedRect: CGRect(x: ox + 0.29 * s, y: oy + 0.30 * s, width: 0.42 * s, height: 0.13 * s), cornerRadius: 0.065 * s))
        case .shuriken:
            // A four-point throwing star with a hollow hub.
            for k in 0..<4 {
                let a = Double.pi / 2 * Double(k) - .pi / 2
                let tip = (0.5 + cos(a) * 0.48, 0.5 + sin(a) * 0.48)
                let l = (0.5 + cos(a - 0.62) * 0.16, 0.5 + sin(a - 0.62) * 0.16)
                let r = (0.5 + cos(a + 0.9) * 0.13, 0.5 + sin(a + 0.9) * 0.13)
                poly([(CGFloat(l.0), CGFloat(l.1)), (CGFloat(tip.0), CGFloat(tip.1)), (CGFloat(r.0), CGFloat(r.1)), (0.5, 0.5)])
            }
            p.addEllipse(in: CGRect(x: ox + 0.43 * s, y: oy + 0.43 * s, width: 0.14 * s, height: 0.14 * s))
        case .blossom:
            // A five-petal blossom, each petal notched at its tip.
            for k in 0..<5 {
                let a = Double.pi * 2 * Double(k) / 5 - .pi / 2
                func at(_ r: Double, _ d: Double) -> (CGFloat, CGFloat) { (CGFloat(0.5 + cos(a + d) * r), CGFloat(0.5 + sin(a + d) * r)) }
                var petal = Path()
                petal.move(to: pt(0.5, 0.5))
                let l = at(0.40, -0.42), r = at(0.40, 0.42), notch = at(0.38, 0), lt = at(0.47, -0.12), rt = at(0.47, 0.12)
                petal.addQuadCurve(to: pt(lt.0, lt.1), control: pt(l.0, l.1))
                petal.addLine(to: pt(notch.0, notch.1)); petal.addLine(to: pt(rt.0, rt.1))
                petal.addQuadCurve(to: pt(0.5, 0.5), control: pt(r.0, r.1))
                p.addPath(petal)
            }
        }
        return p
    }

    /// Lines engraved over the silhouette (eyes, facets, cloud edges), drawn in the field colour.
    func detail(in rect: CGRect) -> Path {
        var p = Path()
        let s = min(rect.width, rect.height)
        let ox = rect.midX - s / 2, oy = rect.midY - s / 2
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) { p.move(to: pt(a.0, a.1)); p.addLine(to: pt(b.0, b.1)) }
        switch self {
        case .lion:
            line((0.37, 0.45), (0.45, 0.48)); line((0.63, 0.45), (0.55, 0.48))      // eyes
            line((0.50, 0.50), (0.44, 0.62)); line((0.50, 0.50), (0.56, 0.62))      // nose bridge
            line((0.44, 0.62), (0.56, 0.62))                                          // nose
            line((0.50, 0.62), (0.50, 0.68)); line((0.50, 0.68), (0.42, 0.72)); line((0.50, 0.68), (0.58, 0.72))  // mouth
        case .wolf:
            line((0.34, 0.47), (0.44, 0.52)); line((0.66, 0.47), (0.56, 0.52))      // eyes, slanted
            line((0.45, 0.88), (0.55, 0.88))                                          // nose
            line((0.40, 0.35), (0.50, 0.40)); line((0.60, 0.35), (0.50, 0.40))      // brow
        case .searchlight:
            line((0.30, 0.27), (0.70, 0.27))                                          // cloud base
        case .serpent:
            line((0.62, 0.24), (0.65, 0.25))                                          // eye
        case .eagle:
            line((0.56, 0.21), (0.58, 0.22))                                          // eye
        case .badger:
            line((0.40, 0.30), (0.42, 0.74)); line((0.60, 0.30), (0.58, 0.74))      // the stripes
            line((0.46, 0.80), (0.54, 0.80))                                          // nose
        case .dragon:
            line((0.70, 0.38), (0.74, 0.39)); line((0.70, 0.48), (0.84, 0.47))      // eye, mouth line
        case .stag:
            line((0.44, 0.52), (0.46, 0.53)); line((0.56, 0.52), (0.54, 0.53)); line((0.47, 0.82), (0.53, 0.82))
        case .kraken:
            line((0.43, 0.30), (0.46, 0.31)); line((0.57, 0.30), (0.54, 0.31))      // eyes
        case .rose:
            line((0.40, 0.30), (0.50, 0.42)); line((0.60, 0.30), (0.50, 0.42)); line((0.36, 0.46), (0.64, 0.46))   // petal folds
        case .sunSpear:
            break
        case .trout:
            line((0.62, 0.44), (0.63, 0.45))                                          // eye
            line((0.30, 0.50), (0.58, 0.46))                                          // lateral line
        case .falcon, .owl, .raven, .perchMark, .shuriken, .blossom:
            break
        }
        return p
    }
}

/// An emblem drawn as engraved metal: a foil-gradient fill, a soft drop shadow, fine
/// detail lines cut into it.
struct EmblemView: View {
    let emblem: Emblem
    let metal: [Color]
    let cut: Color

    var body: some View {
        GeometryReader { geo in
            let r = CGRect(origin: .zero, size: geo.size)
            ZStack {
                emblem.path(in: r)
                    .fill(LinearGradient(colors: metal, startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.45), radius: geo.size.width * 0.02, y: geo.size.width * 0.015)
                emblem.detail(in: r)
                    .stroke(cut.opacity(0.85), style: StrokeStyle(lineWidth: max(1, geo.size.width * 0.022), lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Icon compositions (style proof: one per world)

/// The squircle every skin icon lives in, with Perch's notch cut into its top edge.
struct IconFrame<Content: View>: View {
    let size: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let body = size * 824 / 1024
        let shape = RoundedRectangle(cornerRadius: body * 0.2237, style: .continuous)
        ZStack(alignment: .top) {
            content().frame(width: body, height: body)
            // The notch: Perch's signature on every icon.
            UnevenRoundedRectangle(bottomLeadingRadius: body * 0.05, bottomTrailingRadius: body * 0.05)
                .fill(Color.black)
                .frame(width: body * 0.34, height: body * 0.075)
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                               lineWidth: max(1, body * 0.006))
        }
        .frame(width: body, height: body)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.35), radius: size * 0.014, y: size * 0.012)
        .frame(width: size, height: size)
    }
}

/// Scarf stripes: the two-colour school scarf, a wide band of each with a thin contrasting line.
struct ScarfStripes: View {
    let a: Color, b: Color
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, unit = w * 0.11
            Canvas { ctx, size in
                var x = -size.height
                var i = 0
                while x < size.width + size.height {
                    let colour = i % 2 == 0 ? a : b
                    var band = Path()
                    band.move(to: CGPoint(x: x, y: size.height)); band.addLine(to: CGPoint(x: x + unit, y: size.height))
                    band.addLine(to: CGPoint(x: x + unit + size.height, y: 0)); band.addLine(to: CGPoint(x: x + size.height, y: 0))
                    band.closeSubpath()
                    ctx.fill(band, with: .color(colour))
                    // Thin line in the other colour inside each band, like knitted trim.
                    var trim = Path()
                    trim.move(to: CGPoint(x: x + unit * 0.5, y: size.height)); trim.addLine(to: CGPoint(x: x + unit * 0.5 + size.height, y: 0))
                    ctx.stroke(trim, with: .color(i % 2 == 0 ? b.opacity(0.9) : a.opacity(0.9)), lineWidth: unit * 0.12)
                    x += unit; i += 1
                }
            }
        }
    }
}

/// An escutcheon: the classic heraldic shield outline.
struct HeraldicShield: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.45))
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.maxX, y: r.minY + r.height * 0.85))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.45), control: CGPoint(x: r.minX, y: r.minY + r.height * 0.85))
        p.closeSubpath()
        return p
    }
}

/// A hanging banner with a swallowtail, as on a castle wall.
struct SwallowtailBanner: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY - r.height * 0.14))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

let gold = [Color(hex: "#FFE9A8"), Color(hex: "#E2B04A"), Color(hex: "#9A6A1C")]
let silver = [Color(hex: "#FFFFFF"), Color(hex: "#C9D1D9"), Color(hex: "#7D8894")]

/// Lion's Courage: scarlet velvet, gold scarf stripes, a foil shield bearing the lion.
struct LionsCourageArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                RadialGradient(colors: [Color(hex: "#B3141E"), Color(hex: "#5E0710"), Color(hex: "#2E0306")],
                               center: .init(x: 0.5, y: 0.35), startRadius: 0, endRadius: w * 0.8)
                ScarfStripes(a: Color(hex: "#7A0C14"), b: Color(hex: "#E2B04A"))
                    .frame(height: w * 0.2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(0.95)
                ZStack {
                    HeraldicShield().fill(LinearGradient(colors: gold, startPoint: .top, endPoint: .bottom))
                    HeraldicShield().fill(LinearGradient(colors: [Color(hex: "#9E1520"), Color(hex: "#5A0810")], startPoint: .top, endPoint: .bottom))
                        .padding(w * 0.022)
                    EmblemView(emblem: .lion, metal: gold, cut: Color(hex: "#5A0810"))
                        .padding(w * 0.045).offset(y: -w * 0.035)
                }
                .frame(width: w * 0.5, height: w * 0.58)
                .shadow(color: .black.opacity(0.5), radius: w * 0.03, y: w * 0.02)
                .offset(y: -w * 0.03)
            }
        }
    }
}

/// Frost Wolf: forged iron, frost in the corners, a grey wool banner bearing the wolf.
struct FrostWolfArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(hex: "#4C5864"), Color(hex: "#262E36"), Color(hex: "#141A20")], startPoint: .top, endPoint: .bottom)
                // Brushed iron: fine horizontal grain.
                Canvas { ctx, size in
                    for i in 0..<160 {
                        let y = SkinPatternView.noise(i, 21) * size.height
                        var l = Path(); l.move(to: CGPoint(x: 0, y: y)); l.addLine(to: CGPoint(x: size.width, y: y + 1))
                        ctx.stroke(l, with: .color(.white.opacity(0.03 + SkinPatternView.noise(i, 22) * 0.04)), lineWidth: 1)
                    }
                }
                SkinPatternView(pattern: .frost, ink: .white).opacity(0.9)
                ZStack {
                    SwallowtailBanner().fill(LinearGradient(colors: [Color(hex: "#F4F6F8"), Color(hex: "#C7CED6")], startPoint: .top, endPoint: .bottom))
                    // Soft vertical folds in the wool.
                    HStack(spacing: 0) {
                        ForEach(0..<4) { i in
                            LinearGradient(colors: [.black.opacity(0.0), .black.opacity(i % 2 == 0 ? 0.10 : 0.04), .black.opacity(0.0)], startPoint: .leading, endPoint: .trailing)
                        }
                    }
                    .clipShape(SwallowtailBanner())
                    EmblemView(emblem: .wolf, metal: [Color(hex: "#5E6975"), Color(hex: "#2F3740")], cut: Color(hex: "#E9EDF1"))
                        .padding(w * 0.035).offset(y: -w * 0.04)
                }
                .frame(width: w * 0.48, height: w * 0.66)
                .shadow(color: .black.opacity(0.5), radius: w * 0.03, y: w * 0.02)
                .padding(.top, w * 0.13)
                // The pole the banner hangs from.
                Capsule().fill(LinearGradient(colors: silver, startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.6, height: w * 0.035).padding(.top, w * 0.115)
            }
        }
    }
}

/// Night Guardian: noir rain over a gothic skyline, a searchlight hitting the clouds.
struct NightGuardianArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#2A2F3A"), Color(hex: "#0D0F14"), Color(hex: "#050608")], startPoint: .top, endPoint: .bottom)
                // Cloud bank lit from below.
                RadialGradient(colors: [Color(hex: "#F5C518").opacity(0.55), Color(hex: "#F5C518").opacity(0.0)],
                               center: .init(x: 0.5, y: 0.3), startRadius: 0, endRadius: w * 0.42)
                // The beam.
                Path { p in
                    p.move(to: CGPoint(x: w * 0.47, y: w)); p.addLine(to: CGPoint(x: w * 0.53, y: w))
                    p.addLine(to: CGPoint(x: w * 0.72, y: w * 0.3)); p.addLine(to: CGPoint(x: w * 0.28, y: w * 0.3)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(hex: "#FFE27A").opacity(0.55), Color(hex: "#FFE27A").opacity(0.05)], startPoint: .top, endPoint: .bottom))
                // A bank of cloud, soft-edged, lit gold from below where the beam lands.
                ZStack {
                    ForEach(0..<11) { i in
                        let x = [0.10, 0.22, 0.34, 0.46, 0.58, 0.70, 0.82, 0.94, 0.28, 0.52, 0.74][i]
                        let y = [0.30, 0.26, 0.24, 0.22, 0.22, 0.24, 0.26, 0.30, 0.34, 0.35, 0.34][i]
                        let r = [0.11, 0.12, 0.13, 0.13, 0.13, 0.13, 0.12, 0.11, 0.10, 0.11, 0.10][i]
                        Ellipse()
                            .fill(Color(hex: "#3A3B42"))
                            .frame(width: w * r * 2.4, height: w * r * 1.5)
                            .position(x: w * x, y: w * y)
                    }
                }
                .blur(radius: w * 0.025)
                .overlay(
                    Rectangle()
                        .fill(RadialGradient(colors: [Color(hex: "#F5C518").opacity(0.5), .clear], center: .init(x: 0.5, y: 0.34), startRadius: 0, endRadius: w * 0.3))
                        .blendMode(.screen)
                )
                // The searchlight itself, at street level.
                Circle().fill(Color(hex: "#FFF2B0")).frame(width: w * 0.035).position(x: w * 0.5, y: w * 0.96)
                    .shadow(color: Color(hex: "#F5C518"), radius: w * 0.02)
                // The bright oval where it lands, soft at its edge.
                Ellipse().fill(RadialGradient(colors: [Color(hex: "#FFF6C8"), Color(hex: "#F5C518").opacity(0.9), Color(hex: "#F5C518").opacity(0)],
                                              center: .center, startRadius: 0, endRadius: w * 0.17))
                    .frame(width: w * 0.40, height: w * 0.20).position(x: w * 0.5, y: w * 0.33)
                    .blendMode(.screen)
                // Rain.
                Canvas { ctx, size in
                    for i in 0..<70 {
                        let x = SkinPatternView.noise(i, 31) * size.width, y = SkinPatternView.noise(i, 32) * size.height
                        var l = Path(); l.move(to: CGPoint(x: x, y: y)); l.addLine(to: CGPoint(x: x - size.width * 0.03, y: y + size.height * 0.08))
                        ctx.stroke(l, with: .color(.white.opacity(0.10 + SkinPatternView.noise(i, 33) * 0.12)), lineWidth: 1)
                    }
                }
                // Gothic skyline.
                Path { p in
                    let base = w
                    let towers: [(CGFloat, CGFloat, CGFloat)] = [(0.0, 0.12, 0.70), (0.12, 0.08, 0.78), (0.20, 0.10, 0.66), (0.30, 0.07, 0.74),
                                                                (0.62, 0.08, 0.72), (0.70, 0.10, 0.62), (0.80, 0.08, 0.76), (0.88, 0.12, 0.68)]
                    for (x, tw, top) in towers {
                        p.move(to: CGPoint(x: x * w, y: base)); p.addLine(to: CGPoint(x: x * w, y: top * w))
                        p.addLine(to: CGPoint(x: (x + tw / 2) * w, y: (top - 0.06) * w)); p.addLine(to: CGPoint(x: (x + tw) * w, y: top * w))
                        p.addLine(to: CGPoint(x: (x + tw) * w, y: base)); p.closeSubpath()
                    }
                }
                .fill(Color(hex: "#030304"))
            }
        }
    }
}

/// The scarf hem along an icon's bottom edge, matching the island's.
struct ScarfHem: View {
    let a: Color, b: Color
    var body: some View {
        GeometryReader { g in
            let u = g.size.height / 13
            VStack(spacing: 0) {
                ForEach(Array([(2.0, b), (5.0, a), (2.0, b), (2.0, a), (2.0, b)].enumerated()), id: \.offset) { _, band in
                    band.1.frame(height: u * band.0)
                }
            }
        }
    }
}

/// Wizarding houses: velvet in the house colour, the scarf hem, a foil shield bearing the animal.
struct WizardingArt: View {
    let skin: Skin
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let scarf: (Color, Color) = { if case .scarf(let a, let b) = skin.motif { return (a, b) }; return (skin.deep, skin.rim) }()
            ZStack {
                RadialGradient(colors: [scarf.0.mixed(with: .white, 0.08), skin.deep, skin.deep.mixed(with: .black, 0.5)],
                               center: .init(x: 0.5, y: 0.32), startRadius: 0, endRadius: w * 0.8)
                ScarfHem(a: scarf.0, b: scarf.1).frame(height: w * 0.16).frame(maxHeight: .infinity, alignment: .bottom)
                ZStack {
                    HeraldicShield().fill(LinearGradient(colors: skin.metal, startPoint: .top, endPoint: .bottom))
                    HeraldicShield().fill(LinearGradient(colors: [scarf.0, scarf.0.mixed(with: .black, 0.4)], startPoint: .top, endPoint: .bottom))
                        .padding(w * 0.022)
                    if let e = skin.emblem {
                        EmblemView(emblem: e, metal: skin.metal, cut: scarf.0.mixed(with: .black, 0.4)).padding(w * 0.05).offset(y: -w * 0.035)
                    }
                }
                .frame(width: w * 0.5, height: w * 0.58)
                .shadow(color: .black.opacity(0.5), radius: w * 0.03, y: w * 0.02)
                .offset(y: -w * 0.04)
            }
        }
    }
}

/// Great Houses: forged iron in the house tone, a banner in the house colours bearing its creature,
/// and the island's engraved band at the foot.
struct HouseArt: View {
    let skin: Skin
    /// The banner's field and the emblem's colour, per house.
    var banner: (field: [Color], ink: [Color], cut: Color) {
        func c(_ h: String) -> Color { Color(hex: h) }
        switch skin.id {
        case "frost-wolf": return ([c("#F4F6F8"), c("#C7CED6")], [c("#5E6975"), c("#2F3740")], c("#E9EDF1"))
        case "golden-lion": return ([c("#A3121C"), c("#5E0810")], Skin.goldMetal, c("#5E0810"))
        case "dragonfire": return ([c("#1A1112"), c("#060404")], [c("#FF6A4A"), c("#C2311C"), c("#6A1006")], c("#060404"))
        case "storm-stag": return ([c("#F2C53D"), c("#C8961E")], [c("#2A2418"), c("#0E0C08")], c("#F2C53D"))
        case "kraken-tide": return ([c("#16191C"), c("#06080A")], [c("#F0D888"), c("#B8962E"), c("#5A4612")], c("#06080A"))
        case "rose-garden": return ([c("#2E6B3E"), c("#163A20")], Skin.goldMetal, c("#163A20"))
        case "desert-sun": return ([c("#E8722A"), c("#A8401A")], [c("#FFE7A0"), c("#E8B040"), c("#9A6A1C")], c("#A8401A"))
        case "river-trout": return ([c("#2D4F9A"), c("#7A1A26")], Skin.silverMetal, c("#2D4F9A"))
        case "sky-falcon": return ([c("#6FA4DE"), c("#3A6EAE")], [c("#FFFFFF"), c("#E4ECF4")], c("#3A6EAE"))
        default: return ([skin.deep, skin.deep], skin.metal, skin.deep)
        }
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .top) {
                LinearGradient(colors: [skin.deep.mixed(with: .white, 0.18), skin.deep, skin.deep.mixed(with: .black, 0.45)], startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in
                    for i in 0..<160 {
                        let y = SkinPatternView.noise(i, 21) * size.height
                        ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(0.02 + SkinPatternView.noise(i, 22) * 0.035)))
                    }
                }
                if skin.texture != .plain {
                    SkinPatternView(pattern: skin.texture, ink: skin.metal[0]).opacity(0.8)
                }
                // The island's engraved band, at the foot of the icon.
                VStack(spacing: w * 0.02) {
                    Rectangle().fill(skin.metal[1].opacity(0.6)).frame(height: max(1, w * 0.004))
                    Rectangle().fill(skin.metal[1].opacity(0.6)).frame(height: max(1, w * 0.004))
                }
                .padding(.bottom, w * 0.06).frame(maxHeight: .infinity, alignment: .bottom)
                let b = banner
                ZStack {
                    SwallowtailBanner().fill(LinearGradient(colors: b.field, startPoint: .top, endPoint: .bottom))
                    // A metal-trimmed edge, so even a black banner stands off the iron.
                    SwallowtailBanner().stroke(LinearGradient(colors: skin.metal, startPoint: .top, endPoint: .bottom), lineWidth: w * 0.012)
                    HStack(spacing: 0) {
                        ForEach(0..<4) { i in
                            LinearGradient(colors: [.black.opacity(0.0), .black.opacity(i % 2 == 0 ? 0.12 : 0.05), .black.opacity(0.0)], startPoint: .leading, endPoint: .trailing)
                        }
                    }
                    .clipShape(SwallowtailBanner())
                    if let e = skin.emblem {
                        EmblemView(emblem: e, metal: b.ink, cut: b.cut).padding(w * 0.04).offset(y: -w * 0.04)
                    }
                }
                .frame(width: w * 0.48, height: w * 0.66)
                .shadow(color: .black.opacity(0.5), radius: w * 0.03, y: w * 0.02)
                .padding(.top, w * 0.13)
                Capsule().fill(LinearGradient(colors: skin.metal, startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.6, height: w * 0.035).padding(.top, w * 0.115)
            }
        }
    }
}

/// Web Slinger: red over blue, a web thrown from one corner, comic halftone dots.
struct WebSlingerArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#D4202C"), Color(hex: "#8E0F1A"), Color(hex: "#1B2F8F")], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { ctx, size in
                    // Halftone dots, larger toward the bottom.
                    for row in 0..<22 {
                        for col in 0..<22 {
                            let x = Double(col) / 21 * size.width, y = Double(row) / 21 * size.height
                            let r = (Double(row) / 21) * size.width * 0.012
                            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.black.opacity(0.18)))
                        }
                    }
                    // The web, from the top-leading corner.
                    let o = CGPoint(x: -size.width * 0.05, y: -size.width * 0.05)
                    var web = Path()
                    for i in 0...10 {
                        let a = Double.pi / 2 * Double(i) / 10
                        web.move(to: o); web.addLine(to: CGPoint(x: o.x + cos(a) * size.width * 1.4, y: o.y + sin(a) * size.width * 1.4))
                    }
                    for r in stride(from: size.width * 0.14, through: size.width * 1.3, by: size.width * 0.13) {
                        for i in 0..<10 {
                            let a0 = Double.pi / 2 * Double(i) / 10, a1 = Double.pi / 2 * Double(i + 1) / 10
                            let p0 = CGPoint(x: o.x + cos(a0) * r, y: o.y + sin(a0) * r), p1 = CGPoint(x: o.x + cos(a1) * r, y: o.y + sin(a1) * r)
                            // The thread sags toward the web's centre.
                            let cx: CGFloat = (p0.x + p1.x) / 2, cy: CGFloat = (p0.y + p1.y) / 2
                            let mid = CGPoint(x: cx - (cx - o.x) * 0.08, y: cy - (cy - o.y) * 0.08)
                            web.move(to: p0); web.addQuadCurve(to: p1, control: mid)
                        }
                    }
                    ctx.stroke(web, with: .color(.black.opacity(0.75)), lineWidth: size.width * 0.007)
                }
            }
            .frame(width: w, height: w)
        }
    }
}

/// Sky Hero: a cobalt sky, a sunrise, a red cape sweeping across.
struct SkyHeroArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#2C63E8"), Color(hex: "#123A9E"), Color(hex: "#0A1F5C")], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color(hex: "#FFE27A"), Color(hex: "#FFB23B").opacity(0.6), .clear], center: .init(x: 0.3, y: 0.95), startRadius: 0, endRadius: w * 0.55)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.55, y: w * 0.12))
                    p.addCurve(to: CGPoint(x: w * 0.35, y: w), control1: CGPoint(x: w * 0.95, y: w * 0.35), control2: CGPoint(x: w * 0.30, y: w * 0.55))
                    p.addLine(to: CGPoint(x: w, y: w)); p.addLine(to: CGPoint(x: w, y: w * 0.05)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(hex: "#E8262E"), Color(hex: "#9E0F17")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.35), radius: w * 0.03, x: -w * 0.01)
                // Folds in the cape.
                Path { p in
                    p.move(to: CGPoint(x: w * 0.70, y: w * 0.25)); p.addQuadCurve(to: CGPoint(x: w * 0.62, y: w), control: CGPoint(x: w * 0.85, y: w * 0.6))
                    p.move(to: CGPoint(x: w * 0.86, y: w * 0.2)); p.addQuadCurve(to: CGPoint(x: w * 0.86, y: w), control: CGPoint(x: w * 0.98, y: w * 0.55))
                }
                .stroke(Color.black.opacity(0.22), lineWidth: w * 0.012)
            }
        }
    }
}

/// Iron Core: red armour plates with gold seams around a glowing reactor.
struct IronCoreArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#C21E24"), Color(hex: "#7A0C10"), Color(hex: "#3A0507")], startPoint: .top, endPoint: .bottom)
                Path { p in
                    for (a, b) in [((0.0, 0.32), (0.34, 0.24)), ((0.34, 0.24), (0.66, 0.24)), ((0.66, 0.24), (1.0, 0.32)),
                                   ((0.0, 0.72), (0.30, 0.80)), ((0.70, 0.80), (1.0, 0.72)), ((0.30, 0.80), (0.70, 0.80)),
                                   ((0.34, 0.24), (0.30, 0.0)), ((0.66, 0.24), (0.70, 0.0)), ((0.30, 0.80), (0.26, 1.0)), ((0.70, 0.80), (0.74, 1.0))] {
                        p.move(to: CGPoint(x: a.0 * w, y: a.1 * w)); p.addLine(to: CGPoint(x: b.0 * w, y: b.1 * w))
                    }
                }
                .stroke(LinearGradient(colors: Skin.goldMetal, startPoint: .top, endPoint: .bottom), lineWidth: w * 0.012)
                Circle().fill(RadialGradient(colors: [Color(hex: "#E8FDFF"), Color(hex: "#63E6FF"), Color(hex: "#63E6FF").opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.24))
                    .frame(width: w * 0.5)
                ForEach([0.22, 0.32], id: \.self) { r in
                    Circle().stroke(LinearGradient(colors: Skin.goldMetal, startPoint: .top, endPoint: .bottom), lineWidth: w * 0.018).frame(width: w * r)
                }
                Circle().fill(Color(hex: "#F4FEFF")).frame(width: w * 0.08)
            }
        }
    }
}

/// Thunder God: a storm, a lightning strike, a silver ring of runes.
struct ThunderGodArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#3E4C66"), Color(hex: "#1A2232"), Color(hex: "#0B0F17")], startPoint: .top, endPoint: .bottom)
                ZStack {
                    ForEach(0..<8) { i in
                        Ellipse().fill(Color(hex: "#5A6884"))
                            .frame(width: w * 0.42, height: w * 0.2)
                            .position(x: w * [0.1, 0.32, 0.55, 0.8, 0.2, 0.45, 0.7, 0.92][i], y: w * [0.18, 0.12, 0.14, 0.18, 0.28, 0.25, 0.27, 0.3][i])
                    }
                }
                .blur(radius: w * 0.03)
                Path { p in
                    let pts: [(CGFloat, CGFloat)] = [(0.58, 0.22), (0.42, 0.52), (0.54, 0.54), (0.36, 0.92), (0.66, 0.46), (0.53, 0.44), (0.66, 0.22)]
                    p.move(to: CGPoint(x: pts[0].0 * w, y: pts[0].1 * w)); pts.dropFirst().forEach { p.addLine(to: CGPoint(x: $0.0 * w, y: $0.1 * w)) }
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [.white, Color(hex: "#9FD3FF")], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color(hex: "#9FD3FF"), radius: w * 0.05)
                Circle().stroke(LinearGradient(colors: Skin.silverMetal, startPoint: .top, endPoint: .bottom),
                                style: StrokeStyle(lineWidth: w * 0.012, dash: [w * 0.05, w * 0.02]))
                    .frame(width: w * 0.78).opacity(0.5)
            }
        }
    }
}

/// Six Gems: a gold band across deep violet, six gems set in it, each with its own glow.
struct SixGemsArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                RadialGradient(colors: [Color(hex: "#4A1F78"), Color(hex: "#22103A"), Color(hex: "#0C0616")], center: .center, startRadius: 0, endRadius: w * 0.7)
                Canvas { ctx, size in
                    for i in 0..<60 {
                        let p = CGPoint(x: SkinPatternView.noise(i, 91) * size.width, y: SkinPatternView.noise(i, 92) * size.height)
                        let r = 0.6 + SkinPatternView.noise(i, 93) * 1.4
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.35)))
                    }
                }
                // The band: an arc of gold, like a gauntlet's knuckle plate.
                Path { p in
                    p.addArc(center: CGPoint(x: w / 2, y: w * 1.05), radius: w * 0.55, startAngle: .degrees(212), endAngle: .degrees(328), clockwise: false)
                }
                .stroke(LinearGradient(colors: Skin.goldMetal, startPoint: .top, endPoint: .bottom), style: StrokeStyle(lineWidth: w * 0.13, lineCap: .round))
                .shadow(color: .black.opacity(0.5), radius: w * 0.02, y: w * 0.015)
                ForEach(0..<6) { i in
                    let a = Angle.degrees(222 + Double(i) * 19).radians
                    let c = CGPoint(x: w / 2 + cos(a) * w * 0.55, y: w * 1.05 + sin(a) * w * 0.55)
                    let colour = SkinMomentView.gemColours[i]
                    Circle().fill(RadialGradient(colors: [colour.opacity(0.7), .clear], center: .center, startRadius: 0, endRadius: w * 0.07))
                        .frame(width: w * 0.14, height: w * 0.14).position(c)
                    Path { p in
                        let r = w * 0.04
                        p.move(to: CGPoint(x: c.x, y: c.y - r * 1.25)); p.addLine(to: CGPoint(x: c.x + r, y: c.y))
                        p.addLine(to: CGPoint(x: c.x, y: c.y + r * 1.25)); p.addLine(to: CGPoint(x: c.x - r, y: c.y)); p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [.white, colour, colour.mixed(with: .black, 0.4)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
    }
}

/// Shadow Runner: dusk orange into black, a spiral mark, a throwing star in flight.
struct ShadowRunnerArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#FF8A1F"), Color(hex: "#B8460C"), Color(hex: "#2A1206"), Color(hex: "#0B0604")], startPoint: .top, endPoint: .bottom)
                Path { p in
                    let c = CGPoint(x: w * 0.5, y: w * 0.56)
                    for k in 0...140 {
                        let a = Double(k) / 140 * .pi * 6, r = w * (0.02 + Double(k) / 140 * 0.36)
                        let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                        k == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: w * 0.03, lineCap: .round))
                Rectangle().fill(Color.black.opacity(0.8)).frame(height: w * 0.08).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, w * 0.1)
                EmblemView(emblem: .shuriken, metal: Skin.silverMetal, cut: .black)
                    .frame(width: w * 0.34, height: w * 0.34).rotationEffect(.degrees(18)).position(x: w * 0.72, y: w * 0.3)
                ForEach(0..<3) { i in
                    Capsule().fill(Color.white.opacity(0.35 - Double(i) * 0.1)).frame(width: w * 0.22, height: w * 0.008)
                        .position(x: w * (0.44 - Double(i) * 0.05), y: w * (0.27 + Double(i) * 0.04))
                }
            }
        }
    }
}

/// Sakura Blade: the checked weave in green and black, a blade's arc, a blossom.
struct SakuraBladeArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#123A30"), Color(hex: "#0B2620"), Color(hex: "#05110E")], startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in
                    let cell = size.width / 8
                    for row in 0..<3 { for col in 0..<8 where (row + col) % 2 == 0 {
                        ctx.fill(Path(CGRect(x: CGFloat(col) * cell, y: size.height - CGFloat(row + 1) * cell, width: cell, height: cell)), with: .color(Color(hex: "#1F7A55")))
                    } }
                    for row in 0..<3 { for col in 0..<8 where (row + col) % 2 == 1 {
                        ctx.fill(Path(CGRect(x: CGFloat(col) * cell, y: size.height - CGFloat(row + 1) * cell, width: cell, height: cell)), with: .color(.black))
                    } }
                }
                Path { p in
                    p.move(to: CGPoint(x: w * 0.12, y: w * 0.62)); p.addQuadCurve(to: CGPoint(x: w * 0.9, y: w * 0.2), control: CGPoint(x: w * 0.45, y: w * 0.2))
                }
                .stroke(Color(hex: "#7FE3C0").opacity(0.35), style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
                Path { p in
                    p.move(to: CGPoint(x: w * 0.12, y: w * 0.62)); p.addQuadCurve(to: CGPoint(x: w * 0.9, y: w * 0.2), control: CGPoint(x: w * 0.45, y: w * 0.2))
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: w * 0.012, lineCap: .round))
                EmblemView(emblem: .blossom, metal: [Color(hex: "#FFE1EA"), Color(hex: "#FFB3CB"), Color(hex: "#E58FAE")], cut: .white)
                    .frame(width: w * 0.36, height: w * 0.36).position(x: w * 0.36, y: w * 0.42)
            }
        }
    }
}

/// Ki Surge: night indigo, a golden aura flaring up from below.
struct KiSurgeArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#2A2466"), Color(hex: "#1A1640"), Color(hex: "#0A0820")], startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height * 0.62)
                    for layer in 0..<3 {
                        var flame = Path()
                        let n = 18
                        for k in 0...n {
                            let a = Double.pi + Double.pi * Double(k) / Double(n)
                            let spike = k % 2 == 0 ? 1.0 : 0.62
                            let r = size.width * (0.42 - Double(layer) * 0.1) * spike * (0.8 + 0.4 * sin(Double(k) * 1.3))
                            let pt = CGPoint(x: c.x + cos(a) * r * 0.8, y: c.y + sin(a) * r * 1.1)
                            k == 0 ? flame.move(to: pt) : flame.addLine(to: pt)
                        }
                        flame.addLine(to: CGPoint(x: c.x + size.width * 0.3, y: size.height)); flame.addLine(to: CGPoint(x: c.x - size.width * 0.3, y: size.height)); flame.closeSubpath()
                        let colour = [Color(hex: "#FF8A1F"), Color(hex: "#FFC93D"), Color(hex: "#FFF6C8")][layer]
                        ctx.fill(flame, with: .color(colour.opacity(0.85)))
                    }
                }
                .blur(radius: w * 0.012)
                Circle().fill(Color.white).frame(width: w * 0.12).position(x: w * 0.5, y: w * 0.6).blur(radius: w * 0.03)
            }
        }
    }
}

/// Mecha Pilot: violet armour plating, a green hex display, warning stripes.
struct MechaPilotArt: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack {
                LinearGradient(colors: [Color(hex: "#4A2A7A"), Color(hex: "#1F1036"), Color(hex: "#0C0616")], startPoint: .top, endPoint: .bottom)
                SkinPatternView(pattern: .hexes, ink: Color(hex: "#9CFF6E")).opacity(0.5)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: w * 0.62)); p.addLine(to: CGPoint(x: w * 0.3, y: w * 0.5)); p.addLine(to: CGPoint(x: w * 0.7, y: w * 0.5)); p.addLine(to: CGPoint(x: w, y: w * 0.62))
                    p.addLine(to: CGPoint(x: w, y: w)); p.addLine(to: CGPoint(x: 0, y: w)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(hex: "#6A3FA8"), Color(hex: "#2A1548")], startPoint: .top, endPoint: .bottom))
                // A visor slit glowing green.
                Capsule().fill(Color(hex: "#9CFF6E")).frame(width: w * 0.36, height: w * 0.05).position(x: w * 0.5, y: w * 0.38)
                    .shadow(color: Color(hex: "#9CFF6E"), radius: w * 0.04)
                Canvas { ctx, size in
                    var x = size.width * 0.2
                    while x < size.width * 0.8 {
                        var s = Path()
                        let y = size.height * 0.78
                        s.move(to: CGPoint(x: x, y: y + size.width * 0.06)); s.addLine(to: CGPoint(x: x + size.width * 0.04, y: y + size.width * 0.06))
                        s.addLine(to: CGPoint(x: x + size.width * 0.08, y: y)); s.addLine(to: CGPoint(x: x + size.width * 0.04, y: y)); s.closeSubpath()
                        ctx.fill(s, with: .color(Color(hex: "#FF9A3D")))
                        x += size.width * 0.08
                    }
                }
            }
        }
    }
}

/// Purple Stage: beams fanning up through haze over a sea of light-sticks.
struct PurpleStageArt: View {
    var body: some View {
        GeometryReader { _ in
            ZStack {
                LinearGradient(colors: [Color(hex: "#0C0616"), Color(hex: "#26103F"), Color(hex: "#5A2A8A")], startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in
                    for (i, x) in [0.15, 0.38, 0.62, 0.85].enumerated() {
                        let base = CGPoint(x: size.width * x, y: size.height * 0.78)
                        let lean = size.width * (i % 2 == 0 ? -0.12 : 0.12)
                        var beam = Path()
                        beam.move(to: CGPoint(x: base.x - 4, y: base.y)); beam.addLine(to: CGPoint(x: base.x + 4, y: base.y))
                        beam.addLine(to: CGPoint(x: base.x + lean + size.width * 0.1, y: 0)); beam.addLine(to: CGPoint(x: base.x + lean - size.width * 0.1, y: 0)); beam.closeSubpath()
                        ctx.fill(beam, with: .linearGradient(Gradient(colors: [Color(hex: "#E9D5FF").opacity(0.55), .clear]), startPoint: base, endPoint: CGPoint(x: base.x, y: 0)))
                    }
                    for row in 0..<3 {
                        var x = CGFloat(row) * 6
                        var i = row * 40
                        while x < size.width {
                            let y = size.height * (0.82 + CGFloat(row) * 0.06) - SkinPatternView.noise(i, 95) * 6
                            let r = size.width * 0.012
                            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 2, y: y - r * 2, width: r * 4, height: r * 4)), with: .color(Color(hex: "#B57BFF").opacity(0.35)))
                            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Color(hex: "#F0E0FF")))
                            x += size.width * 0.06; i += 1
                        }
                    }
                }
            }
        }
    }
}

/// Perch's official mark, the app icon itself: a black squircle with the island pill where the
/// notch sits, on Apple's 1024 grid (the same geometry as scripts/make-icon.swift).
struct PerchMarkIcon: View {
    var size: CGFloat = 512

    var body: some View {
        let body = size * 824 / 1024, k = body / 54
        let shape = RoundedRectangle(cornerRadius: body * 185 / 824, style: .continuous)
        ZStack(alignment: .top) {
            shape.fill(LinearGradient(colors: [Color(white: 0.16), .black], startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(Color.white.opacity(0.08), lineWidth: max(0.5, 3 * size / 1024))
            Capsule().fill(Color.white.opacity(0.92))
                .frame(width: 26 * k, height: 8 * k)
                .offset(y: body / 2 - 4 * k - 8 * k)
        }
        .frame(width: body, height: body)
        .shadow(color: .black.opacity(0.3), radius: 10 * size / 1024, y: 10 * size / 1024)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Every skin's icon, one family: its world's material and an original emblem, with Perch's notch.
struct SkinArtIcon: View {
    let skin: Skin
    var size: CGFloat = 512

    var body: some View {
        if skin.collection == .perch { PerchMarkIcon(size: size) } else { framed }
    }

    private var framed: some View {
        IconFrame(size: size) {
            switch skin.id {
            case "night-guardian": NightGuardianArt()
            case "web-slinger": WebSlingerArt()
            case "sky-hero": SkyHeroArt()
            case "iron-core": IronCoreArt()
            case "thunder-god": ThunderGodArt()
            case "six-gems": SixGemsArt()
            case "shadow-runner": ShadowRunnerArt()
            case "sakura-blade": SakuraBladeArt()
            case "ki-surge": KiSurgeArt()
            case "mecha-pilot": MechaPilotArt()
            case "purple-stage": PurpleStageArt()
            default:
                if skin.collection == .wizarding { WizardingArt(skin: skin) } else { HouseArt(skin: skin) }
            }
        }
        .accessibilityHidden(true)
    }

    @MainActor
    func image(pixels: CGFloat) -> NSImage? {
        let r = ImageRenderer(content: SkinArtIcon(skin: skin, size: pixels)); r.scale = 1
        return r.nsImage
    }
}
